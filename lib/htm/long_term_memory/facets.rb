# frozen_string_literal: true

require 'json'

class HTM
  class LongTermMemory
    # What the matches of a search can be counted by
    #
    # Each kind of facet is a value object that knows its name, the SQL that
    # counts it over a table of matches (see MatchSql) and how to read a
    # value of that SQL. A value's count is the number of matches that remain
    # when the search is narrowed to it, so a node may count under several.
    # With filters.distinct documents are counted, by the column unit that the
    # table of matches then has (see MatchSql#ctes).
    #
    # The SQL selects value (text) and count, at most limit rows.
    #
    module Facets
      # Most values counted per facet
      MAX_LIMIT = 1000

      # Order of a facet whose values are ranked by their counts
      MOST_FIRST = 'ORDER BY count DESC, value'

      # What every facet can be asked
      module Countable
        # @param filters [HTM::SearchFilters] what the facet is counted with
        # @return [HTM::SearchFilters] what the table of matches it reads has to be narrowed by
        def counted_over(filters) = filters

        # @param filters [HTM::SearchFilters] what the facet is counted with
        # @param nodes [String] SQL aggregate counting the nodes of a value
        # @return [String] SQL aggregate counting what the total counts: those nodes, or their documents
        def count_sql(filters, nodes) = filters.distinct ? 'count(DISTINCT m.unit)' : nodes

        # @return [Array] what tells this facet from another in a cache key
        def cache_key = [self.class.name, to_h]

        # @param rows [Array<Hash>] the facet's rows of a statement, each a value: as text and its count:
        # @return [Hash{Object => Integer}] the counts by value, in the facet's order
        def counted(rows) = arrange(rows.to_h { [read(it[:value]), it[:count]] })

        # Puts the facet's counts into an answer, under its name
        #
        # @param answer [Hash] see HTM#facets
        # @param values [Hash{Object => Integer}] see #counted
        def put(answer, values) = answer[name] = values
      end

      # The order of the values in the answer
      module Ranked
        # @param counts [Hash{Object => Integer}]
        # @return [Hash{Object => Integer}] the highest count first, equal ones by value
        def arrange(counts) = counts.sort_by { |value, count| [-count, value.to_s] }.to_h
      end

      # Matches under each tag
      #
      # A node counts under a tag when it carries that tag or one below it, as
      # the tags: filter reads it. Without depth the values are the stored
      # tags under +under+; with it, the paths exactly that many levels below,
      # which no node may carry itself.
      Tags = Data.define(:under, :depth, :limit) do
        include Countable
        include Ranked

        def name = :tags

        # @param filters [HTM::SearchFilters]
        # @return [HTM::SearchFilters] them, without the one on what is counted here
        def relax(filters) = filters.without(:tags)

        # @param matches [String] name of the table of matches
        # @param filters [HTM::SearchFilters] what the facet is counted with
        # @return [String]
        def sql(matches, filters)
          <<~SQL
            WITH named AS (
              #{named_sql}
            ),
            paths AS MATERIALIZED (
              SELECT tag_id, path, dense_rank() OVER (ORDER BY path COLLATE "C") AS path_id FROM named #{stored_only}
            ),
            counted AS (
              #{counted_sql(matches, filters)}
            )
            SELECT p.path AS value, c.count FROM counted c JOIN (SELECT DISTINCT path_id, path FROM paths) p USING (path_id)
          SQL
        end

        # @return [String] every counted path with the tag that stands under it
        def named_sql
          <<~SQL.strip
            SELECT DISTINCT t.id AS tag_id, array_to_string(levels[1:depth], ':') AS path
            FROM tags t
            CROSS JOIN LATERAL unnest(#{HTM::TagVocabulary.positions_sql('t')}) AS position(name)
            CROSS JOIN LATERAL string_to_array(position.name, ':') AS levels
            CROSS JOIN LATERAL generate_series(#{depths}) AS depth
            WHERE t.deleted_at IS NULL AND #{HTM::Namespace.sql('t')} AND starts_with(position.name, #{HTM.db.literal(prefix)})
          SQL
        end

        # @return [String] the most frequent paths among the matches, with their counts
        def counted_sql(matches, filters)
          <<~SQL.strip
            SELECT p.path_id, #{count_sql(filters, 'count(DISTINCT nt.node_id)')} AS count
            FROM #{matches} m
            JOIN node_tags nt ON nt.node_id = m.id AND nt.deleted_at IS NULL
            JOIN paths p ON p.tag_id = nt.tag_id
            GROUP BY p.path_id ORDER BY count DESC, p.path_id LIMIT #{limit}
          SQL
        end

        # @param value [String]
        # @return [String]
        def read(value) = value

        # @return [String] what a counted tag's name starts with
        def prefix = under ? "#{under}:" : ''

        # @return [String] bounds of the number of levels a counted path has
        def depths
          first = prefix.count(':') + (depth || 1)
          last  = 'cardinality(levels)'
          "#{first}, #{depth ? "LEAST(#{first}, #{last})" : last}"
        end

        # @return [String] the condition that leaves only stored tags; none with depth
        def stored_only
          return '' if depth

          "WHERE path IN (SELECT t.name FROM tags t WHERE t.deleted_at IS NULL AND #{HTM::Namespace.sql('t')})"
        end
      end

      # The JSON types that are a value of a metadata facet
      COUNTED_TYPES = "'string', 'number', 'boolean'"

      # Matches with each value of one metadata key. A list counts under each
      # of its values, as the metadata: filter reads it; a Hash and null are
      # no values.
      Metadata = Data.define(:key, :limit) do
        include Countable
        include Ranked

        def name = :metadata

        # (see Tags#relax)
        def relax(filters) = filters.without_metadata(key)

        # (see Countable#put) Every key's counts are under :metadata, by key.
        def put(answer, values) = (answer[name] ||= {})[key] = values

        # Equal values are counted before a list is taken apart: the memories
        # of one document share their metadata, and comparing whole lists once
        # is much cheaper than sorting every item of every memory. Documents
        # are told apart as well, since one can hold a value in several lists.
        #
        # (see Tags#sql)
        def sql(matches, filters)
          name = HTM.db.literal(key)
          unit = 'unit, ' if filters.distinct
          <<~SQL
            WITH kept AS MATERIALIZED (
              SELECT #{unit}n.metadata -> #{name} AS held, count(*) AS nodes
              FROM #{matches} m JOIN nodes n ON n.id = m.id
              WHERE n.metadata ? #{name} GROUP BY #{unit}held
            )
            SELECT item::text AS value, #{unit ? 'count(DISTINCT unit)' : 'sum(nodes)::bigint'} AS count
            FROM (
              SELECT #{unit}held AS item, nodes FROM kept WHERE jsonb_typeof(held) IN (#{COUNTED_TYPES})
              UNION ALL
              SELECT #{unit}listed.item, nodes FROM kept
              CROSS JOIN LATERAL (
                SELECT DISTINCT item FROM jsonb_array_elements(CASE jsonb_typeof(held) WHEN 'array' THEN held ELSE '[]' END) AS item
                WHERE jsonb_typeof(item) IN (#{COUNTED_TYPES})
              ) listed
            ) items
            GROUP BY item #{MOST_FIRST} LIMIT #{limit}
          SQL
        end

        # @param value [String] JSON
        # @return [String, Numeric, Boolean] the value as it is stored, so it can be given back to metadata:
        def read(value) = JSON.parse(value)
      end

      # The entities a mention stands for: every active entity as a member of
      # the one it was merged into. Merged entities have the same type.
      MEMBERS_SQL = <<~SQL
        WITH RECURSIVE members(id, name, type) AS (
          SELECT e.id, e.name, e.entity_type FROM entities e
          WHERE e.merged_into_id IS NULL AND e.deleted_at IS NULL AND %<conditions>s
          UNION
          SELECT e.id, m.name, m.type FROM entities e JOIN members m ON e.merged_into_id = m.id WHERE e.deleted_at IS NULL
        )
      SQL

      # SQL shared by the facets that count entities
      module Members
        # @param types [Array<String>] the only types counted; empty for all
        # @return [String] the members CTE
        def members_sql(types)
          typed = "e.entity_type IN (#{literals(types)})" if types.any?
          format(MEMBERS_SQL, conditions: [HTM::Namespace.sql('e'), typed].compact.join(' AND '))
        end

        # @param values [Array<String>]
        # @return [String]
        def literals(values) = values.map { HTM.db.literal(it) }.join(', ')
      end

      # Matches mentioning an entity of each type.
      #
      # Another type takes the place of the one filtered by, so with a filter
      # only its own types are counted. An entity filtered by name is another
      # one for each type, and is looked up again for each of them.
      EntityType = Data.define(:limit) do
        include Countable
        include Members
        include Ranked

        def name = :entity_type

        # (see Tags#relax)
        def relax(filters) = filters.without(:entity_type)

        # (see Countable#counted_over)
        def counted_over(filters) = filters.entity_scope.named? ? filters.without(:entities) : filters

        # (see Tags#sql)
        def sql(matches, filters)
          scope = filters.entity_scope
          <<~SQL
            #{members_sql(scope.types)}
            SELECT e.type AS value, #{count_sql(filters, 'count(DISTINCT ne.node_id)')} AS count
            FROM #{matches} m JOIN node_entities ne ON ne.node_id = m.id JOIN members e ON e.id = ne.entity_id
            #{"WHERE #{found_as(scope)}" if scope.named?}
            GROUP BY e.type #{MOST_FIRST} LIMIT #{limit}
          SQL
        end

        # @param scope [HTM::EntityScope] with entities asked for by name
        # @return [String] SQL condition: the node mentions what the names stand for among the entities of type e.type
        def found_as(scope)
          types    = scope.types
          types    = HTM::Models::Entity.canonical.distinct.select_map(:entity_type) if types.empty?
          families = types.group_by { scope.of_types([it]).groups }.reject { |groups, _| groups.any?(&:empty?) }
          return 'FALSE' if families.empty?

          families.map { |groups, found| "(e.type IN (#{literals(found)}) AND #{mentions(groups)})" }.join(' OR ')
        end

        # @param groups [Array<Array<Integer>>] entity ids, of each of which one must be mentioned
        # @return [String] SQL condition on m.id
        def mentions(groups)
          groups.map { "m.id IN (SELECT node_id FROM node_entities WHERE entity_id IN (#{it.join(', ')}))" }.join(' AND ')
        end

        # (see Tags#read)
        def read(value) = value
      end

      # Matches mentioning each entity, by its name. Entities that share a
      # name (of different types) count together, as the entity: filter finds
      # them together, unless an entity_type: filter tells them apart. types
      # chooses the names listed: those that an entity of these types has. The
      # names are numbered first, as sorting every mention by a number is
      # several times faster than by a text.
      Entities = Data.define(:types, :limit) do
        include Countable
        include Members
        include Ranked

        def name = :entities

        # (see Tags#relax)
        def relax(filters) = filters.without(:entities)

        # (see Tags#sql)
        def sql(matches, filters)
          <<~SQL
            #{members_sql(filters.entity_scope.types)}
            SELECT min(e.name) AS value, #{count_sql(filters, 'count(DISTINCT ne.node_id)')} AS count
            FROM #{matches} m JOIN node_entities ne ON ne.node_id = m.id
            JOIN (SELECT *, dense_rank() OVER (ORDER BY lower(name)) AS name_id FROM members) e ON e.id = ne.entity_id
            GROUP BY e.name_id #{"HAVING bool_or(e.type IN (#{literals(types)}))" if types.any?} #{MOST_FIRST} LIMIT #{limit}
          SQL
        end

        # (see Tags#read)
        def read(value) = value
      end

      # Matches in each year, month or day, the earliest first. A memory of a
      # span counts in every period it touches, as the timeframe: filter
      # reads it. With such a filter only the periods it reaches are counted.
      Period = Data.define(:unit, :zone, :limit) do
        include Countable

        def name = :time

        # (see Tags#relax)
        def relax(filters) = filters.without(:time)

        # Newest periods are kept when there are more than limit
        #
        # (see Tags#sql)
        def sql(matches, filters)
          <<~SQL
            SELECT to_char(period, '#{PERIODS.fetch(unit)}') AS value, #{count_sql(filters, 'count(*)')} AS count
            FROM #{matches} m
            CROSS JOIN LATERAL generate_series(date_trunc('#{unit}', #{local('m.starts_at')}), #{local('m.ends_at')}, '1 #{unit}') AS period
            WHERE #{reached(filters.timeframe)}
            GROUP BY period ORDER BY period DESC LIMIT #{limit}
          SQL
        end

        # @param value [String]
        # @return [Integer, String] a year as an Integer; "2026-03" and "2026-03-01" as they are
        def read(value) = unit == :year ? value.to_i : value

        # @param counts [Hash{Object => Integer}]
        # @return [Hash{Object => Integer}] the earliest first
        def arrange(counts) = counts.sort.to_h

        # @param column [String]
        # @return [String] its time on the clock of the zone
        def local(column) = "(#{column} AT TIME ZONE #{HTM.db.literal(zone)})"

        # @param timeframe [Range<Time>, Array<Range<Time>>, nil]
        # @return [String] SQL condition: part of the period is in the timeframe
        def reached(timeframe)
          return 'TRUE' unless timeframe

          first = local('period')
          past  = local("(period + interval '1 #{unit}')")
          [timeframe].flatten.map do |range|
            from, to = [range.begin, range.end].map { HTM.db.literal(it.iso8601) }
            "(#{first} <= #{to} AND #{past} > #{from})"
          end.join(' OR ')
        end
      end

      # Units of time counted by, and how a period is written
      PERIODS = { year: 'YYYY', month: 'YYYY-MM', day: 'YYYY-MM-DD' }.freeze

      # Reads the by: option of HTM#facets
      module Reader
        # Values counted per facet when the caller sets no limit
        DEFAULT_LIMIT = 20

        # The options each facet takes
        OPTIONS = { tags: %i[under depth limit], entity_type: %i[limit], entities: %i[type limit], time: %i[by zone limit] }.freeze

        # Every facet name
        NAMES = [*OPTIONS.keys, :metadata].freeze

        module_function

        # @param by [Hash] { tags:, metadata:, entity_type:, entities:, time: }, see HTM#facets
        # @return [Array<Tags, Metadata, EntityType, Entities, Period>]
        # @raise [HTM::ValidationError] for a facet or an option that does not exist, or a bad value
        def facets(by)
          raise HTM::ValidationError, 'by must be a Hash' unless by.is_a?(Hash)

          names!(by.keys, 'by')
          by.select { |_name, options| options }.flat_map { |name, options| facet(name.to_sym, options) }
        end

        # @param names [Object] facet name(s)
        # @param argument [String] for the error message
        # @return [Array<Symbol>]
        # @raise [HTM::ValidationError]
        def names!(names, argument)
          given = Array(names).map { it.to_s.to_sym }
          unknown = given - NAMES
          return given if unknown.empty?

          raise HTM::ValidationError, "#{argument} knows #{NAMES.join(', ')} (got #{unknown.join(', ')})"
        end

        # @param name [Symbol]
        # @param options [Hash, true, Object]
        # @return [Object, Array<Metadata>] the facet; for metadata one per key
        def facet(name, options)
          case name
          when :metadata then return metadata(options)
          when :time then options = { limit: MAX_LIMIT, **(options.is_a?(Hash) ? options : { by: options }) }
          end
          send(name, **checked(name, options, OPTIONS.fetch(name)))
        end

        # @param name [Symbol, String] for the error message
        # @param options [Hash, true]
        # @param allowed [Array<Symbol>]
        # @return [Hash] the options, with a limit
        def checked(name, options, allowed)
          options = {} if options == true
          unless options.is_a?(Hash) && (options.keys - allowed).empty?
            raise HTM::ValidationError, "#{name} takes true or a Hash of #{allowed.join(', ')} (got #{options.inspect})"
          end

          limit = positive!(options.fetch(:limit, DEFAULT_LIMIT), "#{name} limit")
          options.merge(limit: [limit, MAX_LIMIT].min)
        end

        # @param value [Object]
        # @param name [String]
        # @return [Integer]
        # @raise [HTM::ValidationError] unless value is a positive Integer
        def positive!(value, name)
          return value if value.is_a?(Integer) && value.positive?

          raise HTM::ValidationError, "#{name} must be a positive Integer (got #{value.inspect})"
        end

        # @return [Tags]
        def tags(limit:, under: nil, depth: nil)
          positive!(depth, 'tags depth') if depth
          path = under.to_s.delete_suffix(':')
          Tags.new(under: (path unless path.empty?), depth:, limit:)
        end

        # @param keys [String, Symbol, Array, Hash{String => Hash, true}]
        # @return [Array<Metadata>]
        def metadata(keys)
          options = keys.is_a?(Hash) ? keys : Array(keys).to_h { [it, true] }
          options.map { |key, given| Metadata.new(key: key.to_s, **checked("metadata #{key}", given, %i[limit])) }
        end

        # @return [EntityType]
        def entity_type(limit:) = EntityType.new(limit:)

        # @return [Entities]
        def entities(limit:, type: nil) = Entities.new(types: HTM::EntityScope.types!(type), limit:)

        # @return [Period]
        def time(limit:, by: :year, zone: nil)
          unit = by == true ? :year : by.to_s.to_sym
          return Period.new(unit:, zone: zone.nil? ? HTM::ClockZone.local : HTM::ClockZone.name!(zone), limit:) if PERIODS.key?(unit)

          raise HTM::ValidationError, "time counts by #{PERIODS.keys.join(', ')} (got #{by.inspect})"
        end
      end
    end
  end
end
