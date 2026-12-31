# frozen_string_literal: true

require_relative 'soft_deletion'
require_relative 'namespaced'

class HTM
  module Models
    # Entity: one real-world thing memory knows by name (a person, an
    # organization, a place, ...), linked to the nodes that mention it
    # through node_entities.
    #
    # Merging is reversible: a merged entity keeps its row, its aliases and
    # its mentions and only gains merged_into_id. The entity that stands for
    # it is #canonical (the end of the merged_into_id chain), and the entity
    # with everything merged into it is its family (#family_ids). Every
    # lookup of nodes, counts and dates covers the family and reads active
    # nodes only, so a soft-deleted node drops out and returns on restore.
    #
    # @example
    #   alice = HTM::Models::Entity.lookup('Alice Chen', type: :person)
    #   alice.nodes.all          # active nodes mentioning her under any name
    #   alice.mention_count      # how many
    #   HTM::Models::Entity.lookup('A. Chen').merge_into!(alice)
    #
    class Entity < Sequel::Model(:entities)
      # entities.id, qualified so it stays unambiguous in joins
      ID = Sequel[:entities][:id]
      # entities.name, likewise qualified
      NAME = Sequel[:entities][:name]

      # Every entity in the families of the ids bound to it (the ids
      # themselves and everything merged into them, transitively)
      FAMILY_SQL = <<~SQL
        WITH RECURSIVE family(id) AS (
          SELECT id FROM entities WHERE id IN ? AND deleted_at IS NULL AND IN_NAMESPACE(entities)
          UNION
          SELECT e.id FROM entities e JOIN family f ON e.merged_into_id = f.id WHERE e.deleted_at IS NULL
        )
        SELECT id FROM family ORDER BY id
      SQL

      # What a mention count is, wherever one is computed in SQL: for each
      # root_id, the distinct active nodes mentioning any of its ids.
      # %<members>s is a FROM item named r with the columns id (an entity)
      # and root_id (the entity it counts for); %<columns>s adds columns
      # (each with its leading comma) after mention_count.
      MENTIONS_SQL = <<~SQL.chomp
        SELECT r.root_id, COUNT(DISTINCT n.id) AS mention_count%<columns>s
        FROM %<members>s
        JOIN node_entities ne ON ne.entity_id = r.id
        JOIN nodes n ON n.id = ne.node_id AND n.deleted_at IS NULL AND IN_NAMESPACE(n)
        GROUP BY r.root_id
      SQL

      # Each canonical entity with how often and when active nodes mention
      # its family; %<filter>s narrows the canonical entities
      STATS_SQL = <<~SQL.freeze
        WITH RECURSIVE roots(id, root_id) AS (
          SELECT id, id FROM entities WHERE merged_into_id IS NULL AND deleted_at IS NULL AND IN_NAMESPACE(entities) %<filter>s
          UNION ALL
          SELECT e.id, r.root_id FROM entities e JOIN roots r ON e.merged_into_id = r.id WHERE e.deleted_at IS NULL
        )
        SELECT e.*, s.mention_count, s.first_seen_at, s.last_seen_at
        FROM entities e
        JOIN (
          #{format(MENTIONS_SQL, members: 'roots r',
                                 columns: ', MIN(n.occurred_at) AS first_seen_at, MAX(n.occurred_at) AS last_seen_at')}
        ) s ON s.root_id = e.id
        ORDER BY s.mention_count DESC, s.last_seen_at DESC, e.id
        LIMIT ?
      SQL

      # Entities of one type whose name or alias is similar to a name
      SIMILAR_SQL = <<~SQL
        SELECT e.id FROM entities e
        WHERE e.entity_type = :type AND e.deleted_at IS NULL AND IN_NAMESPACE(e)
          AND (similarity(e.name, :name) >= :threshold
               OR EXISTS (SELECT 1 FROM entity_aliases a
                          WHERE a.entity_id = e.id AND similarity(a.alias, :name) >= :threshold))
      SQL

      # Dataset methods (scopes), also available as Entity class methods
      module Scopes
        # Ids of the canonical entities whose family an active node mentions
        MENTIONED_SQL = <<~SQL
          WITH RECURSIVE roots(id, root_id) AS (
            SELECT id, id FROM entities WHERE merged_into_id IS NULL AND deleted_at IS NULL AND IN_NAMESPACE(entities)
            UNION ALL
            SELECT e.id, r.root_id FROM entities e JOIN roots r ON e.merged_into_id = r.id WHERE e.deleted_at IS NULL
          )
          SELECT r.root_id FROM roots r
          JOIN node_entities ne ON ne.entity_id = r.id
          JOIN nodes n ON n.id = ne.node_id AND n.deleted_at IS NULL AND IN_NAMESPACE(n)
        SQL

        def active = where(Sequel[:entities][:deleted_at] => nil)

        # Entities of the given type(s)
        def of_type(*types) = where(entity_type: types.flatten.map { HTM::EntityText.normalize_type(it) })

        # Entities that stand for themselves (not merged into another)
        def canonical = where(merged_into_id: nil)

        # Entities merged into another
        def merged = exclude(merged_into_id: nil)

        # Canonical entities that no active node mentions, under their own
        # name or that of anything merged into them
        def unmentioned = canonical.exclude(ID => HTM::Namespace.fetch(MENTIONED_SQL))

        # Entities with any of the given ids
        def with_ids(ids) = where(ID => ids)

        # Entities named +name+, whatever the case. PostgreSQL lower-cases
        # both sides, as the unique index does: Ruby's downcase differs from
        # it for some letters ("İ", "ǅ").
        def named(name) = where(Sequel.function(:lower, NAME) => Sequel.function(:lower, HTM::EntityText.normalize_name(name)))

        # Entities with +name+ as an alias, whatever the case
        def with_alias(name) = where(ID => HTM::Models::EntityAlias.spelled(name).select(:entity_id))

        # Entities with an identifier in a published authority ("HGNC:4984")
        def with_identifier(external_id) = where(ID => HTM::Models::EntityIdentifier.where(external_id:).select(:entity_id))

        # Entities whose name or an alias resembles +text+ (pg_trgm), most
        # similar name first. Merged entities are included; call #canonical
        # on a result for the entity that stands for it.
        #
        # @param text [String]
        # @param min_similarity [Float] 0.0-1.0 trigram similarity to reach
        # @return [Sequel::Dataset]
        def search(text, min_similarity: 0.3)
          text      = HTM::EntityText.normalize_name(text)
          threshold = min_similarity.to_f
          likeness  = Sequel.function(:similarity, NAME, text)
          aliased   = HTM::Models::EntityAlias.where { similarity(:alias, text) >= threshold }.select(:entity_id)
          where(Sequel.|(likeness >= threshold, { ID => aliased })).order(Sequel.desc(likeness), ID)
        end

        # Canonical entities that an active node mentions, under their own
        # name or that of anything merged into them
        def mentioned = where(ID => HTM::Namespace.fetch(MENTIONED_SQL))

        def deleted = unfiltered.exclude(Sequel[:entities][:deleted_at] => nil)

        def with_deleted = unfiltered
      end

      # Following and changing merged_into_id
      module Merging
        # Longest merged_into_id chain #canonical follows
        MAX_CHAIN = 50

        # @return [Array] what lists of entities are ordered by: the name without case, then the id
        def name_order = [name.downcase, id]

        # The entity that stands for this one: the end of its merged_into_id
        # chain (itself when it is not merged)
        #
        # @return [Entity]
        def canonical
          entity = self
          MAX_CHAIN.times do
            target = entity.merged_into_id or break
            entity = self.class.with_deleted.first(id: target) or break
          end
          entity
        end

        # @return [Boolean] whether this entity was merged into another
        def merged? = !merged_into_id.nil?

        # Ids of this entity and of everything merged into it, transitively
        #
        # @return [Array<Integer>]
        def family_ids = self.class.family_ids_for([id])

        # Merge this entity into +other+ (into other's canonical entity when
        # other is itself merged). Nothing is rewritten: this entity keeps its
        # aliases and mentions, and its name from now on resolves to the
        # target, as an alias would. #unmerge! undoes it.
        #
        # Runs in a transaction that locks this entity, +other+ and the
        # target, and reads the target afresh under the lock, so two merges
        # at once cannot make two entities stand for each other.
        #
        # @param other [Entity]
        # @return [Entity] the entity now standing for this one
        # @raise [HTM::EntityError] when other is this entity or already belongs
        #   to its family, when the two are of different types, or when
        #   other was merged elsewhere meanwhile
        def merge_into!(other)
          model = self.class
          other_id = other.id
          model.db.transaction do
            aimed = other.canonical.id
            model.lock_for_merge([id, other_id, aimed].uniq)
            locked = model.with_deleted.first(id: other_id) or raise HTM::EntityError, "Entity #{other_id} is in another namespace"
            target = locked.canonical
            refuse_merge!(target, aimed)
            update(merged_into_id: target.id)
            target
          end
        end

        # @param target [Entity] the entity a merge would end at
        # @param aimed [Integer] the id that entity had before the rows were locked
        # @raise [HTM::EntityError] when this entity may not be merged into +target+
        def refuse_merge!(target, aimed)
          target_id = target.id
          target_type = target.entity_type
          raise HTM::EntityError, "Entity #{id} cannot be merged into itself" if target_id == id
          raise HTM::EntityError, "Entity #{aimed} was merged into another entity meanwhile; try again" if target_id != aimed
          return if target_type == entity_type

          raise HTM::EntityError, "Entity #{id} (#{entity_type}) cannot be merged into entity #{target_id} (#{target_type}): " \
                                  'entities of different types are different things'
        end

        # Undo #merge_into!: the entity stands for itself again, with the
        # aliases and mentions it always kept
        #
        # @return [Entity] self
        # @raise [HTM::EntityError] when another entity took its name and type meanwhile
        def unmerge!
          return self unless merged?

          clash = self.class.canonical.of_type(entity_type).named(name).exclude(ID => id).get(ID)
          raise HTM::EntityError, "Entity #{clash} already holds the name #{name.inspect} (#{entity_type})" if clash

          update(merged_into_id: nil)
        end
      end

      # The nodes that mention an entity, and when
      module Mentions
        # Active nodes mentioning this entity or anything merged into it
        #
        # @return [Sequel::Dataset] of HTM::Models::Node
        def nodes = HTM::Models::Node.mentioning(self)

        # How many active nodes mention this entity or anything merged into it
        #
        # @return [Integer]
        def mention_count = values.fetch(:mention_count) { nodes.count }

        # Event time (occurred_at) of the earliest active node mentioning it
        #
        # @return [Time, nil]
        def first_seen_at = values.fetch(:first_seen_at) { nodes.min(:occurred_at) }

        # Event time (occurred_at) of the latest active node mentioning it
        #
        # @return [Time, nil]
        def last_seen_at = values.fetch(:last_seen_at) { nodes.max(:occurred_at) }

        # The node_entities rows of this entity's family on active nodes
        #
        # @return [Sequel::Dataset] of HTM::Models::NodeEntity
        def mentions = HTM::Models::NodeEntity.for_entities(self).on_active_nodes
      end

      # Class methods about merged families: the row a name matches, a
      # family's ids and names, and locking rows for a merge
      module Families
        # The entity row a name matches, by the tiers of .lookup: the entity
        # itself, which may be a merged one (its #canonical is what .lookup
        # returns). A mention written against this row goes back to its
        # entity when a merge is undone.
        #
        # @param name [String]
        # @param type [String, Symbol, nil] restrict to one entity type
        # @return [Entity, nil] nil when .lookup gives nil
        def matched(name, type: nil)
          return nil if HTM::EntityText.normalize_name(name).empty?

          scope = type ? of_type(type) : dataset
          lookup_tiers(scope, name).each do |tier|
            rows = tier.all
            found, *others = standing_for(rows)
            return (owner(rows, found) if others.empty?) if found
          end
          nil
        end

        # The entities standing for the rows with +ids+
        #
        # @param ids [Array<Integer>, Sequel::Dataset]
        # @return [Array<Entity>] canonical, distinct
        def standing_with_ids(ids) = standing_for(with_ids(ids).all)

        # The entities +text+ names: those of the first lookup tier with any,
        # else those with that identifier ("HGNC:4984")
        #
        # @param text [String]
        # @param type [String, Symbol, nil] restrict to one entity type
        # @return [Array<Entity>, nil] canonical, distinct; nil when it names none
        def standing_named(text, type: nil)
          scope = type ? of_type(type) : dataset
          tiers = lookup_tiers(scope, text)
          tiers << scope.with_identifier(text) if text.include?(':')
          tiers.lazy.map { standing_for(it.all) }.find(&:any?)
        end

        # Which of the +rows+ a name matched owns it, given the one entity
        # they stand for: that entity when it is among them, else the oldest
        # row merged into it
        #
        # @param rows [Array<Entity>]
        # @param standing [Entity]
        # @return [Entity]
        def owner(rows, standing)
          standing_id = standing.id
          rows.find { it.id == standing_id } || rows.select { it.canonical.id == standing_id }.min_by(&:id)
        end
        private :owner

        # Lock entity rows for a merge (FOR UPDATE, in id order, so two
        # merges never wait on each other in a circle)
        #
        # @param ids [Array<Integer>]
        # @return [Array<Integer>] the ids locked
        def lock_for_merge(ids) = with_deleted.where(id: ids).order(:id).for_update.select_map(:id)

        # Ids of the given entities and of everything merged into them, transitively
        #
        # @param ids [Array<Integer>]
        # @return [Array<Integer>] sorted; empty for no ids
        def family_ids_for(ids)
          ids = Array(ids).map(&:to_i).uniq
          return [] if ids.empty?

          HTM::Namespace.fetch(FAMILY_SQL, ids).select_map(:id)
        end

        # Every name the given entities answer to: their names and aliases,
        # and those of everything merged into them
        #
        # @param ids [Integer, Array<Integer>]
        # @return [Array<String>] distinct
        def family_names(ids)
          family = family_ids_for(ids)
          (with_ids(family).select_map(:name) + HTM::Models::EntityAlias.where(entity_id: family).select_map(:alias)).uniq
        end
      end

      include Namespaced
      include Merging
      include SoftDeletion
      include Mentions

      one_to_many :entity_aliases, class: 'HTM::Models::EntityAlias', key: :entity_id
      one_to_many :entity_identifiers, class: 'HTM::Models::EntityIdentifier', key: :entity_id
      one_to_many :node_entities, class: 'HTM::Models::NodeEntity', key: :entity_id
      many_to_one :merged_into, class: 'HTM::Models::Entity', key: :merged_into_id

      plugin :validation_helpers
      plugin :timestamps, update_on_create: true

      def validate
        super
        validates_presence %i[name entity_type]
        errors.add(:merged_into_id, 'cannot be the entity itself') if id && merged_into_id == id
      end

      dataset_module Scopes
      keep_to_namespace
      extend Families

      # Default scope: entities that are not soft-deleted
      set_dataset(dataset.where(Sequel[:entities][:deleted_at] => nil))

      def before_validation
        self.name = HTM::EntityText.normalize_name(name) if name
        self.entity_type = HTM::EntityText.normalize_type(entity_type) if entity_type
        super
      end

      class << self
        # The entity a name stands for. Tried in order, stopping at the first
        # that matches anything: an unmerged entity with that name, a merged
        # entity with that name (resolved to its canonical entity), an alias
        # (likewise resolved). Case is ignored.
        #
        # @param name [String]
        # @param type [String, Symbol, nil] restrict to one entity type
        # @return [Entity, nil] nil when nothing matches, or when the name
        #   stands for more than one entity (e.g. across types, with no type given)
        def lookup(name, type: nil) = matched(name, type:)&.canonical

        # The distinct active entities standing for the given ones
        #
        # @param entities [Array<Entity>]
        # @return [Array<Entity>]
        def standing_for(entities) = entities.map(&:canonical).reject(&:deleted?).uniq(&:id)

        # The datasets .lookup tries, in order
        #
        # @param scope [Sequel::Dataset] entities to look in
        # @param name [String]
        # @return [Array<Sequel::Dataset>]
        def lookup_tiers(scope, name)
          [scope.canonical.named(name), scope.merged.named(name), scope.with_alias(name)]
        end

        # Canonical entities of one type whose name, or an alias, resembles
        # +name+ (pg_trgm similarity); merged matches give the entity
        # standing for them
        #
        # @param name [String]
        # @param type [String, Symbol]
        # @param min_similarity [Float] 0.0-1.0
        # @return [Array<Entity>] distinct, ordered by id
        def similar_to(name, type:, min_similarity:)
          ids = HTM::Namespace.fetch(SIMILAR_SQL, name: HTM::EntityText.normalize_name(name), type: HTM::EntityText.normalize_type(type),
                                      threshold: min_similarity.to_f).select_map(:id)
          standing_with_ids(ids).sort_by(&:id)
        end

        # Entity ids for anything that names entities
        #
        # @param entities [Entity, Integer, Array<Entity, Integer>]
        # @return [Array<Integer>]
        def ids_of(entities) = Array(entities).map { it.is_a?(Entity) ? it.id : it.to_i }.uniq

        # Canonical entities that active nodes mention, most mentioned first.
        # Each carries mention_count, first_seen_at and last_seen_at, so
        # reading those costs no further query.
        #
        # @param type [String, Symbol, Array, nil] restrict to these entity types
        #   (a String may list several, comma-separated)
        # @param limit [Integer]
        # @return [Array<Entity>]
        # @raise [HTM::ValidationError] for a type that is not letters, digits and underscores
        def most_mentioned(type: nil, limit: 20)
          types  = HTM::EntityScope.types!(type)
          filter = types.empty? ? '' : "AND entity_type IN (#{types.map { db.literal(it) }.join(', ')})"
          with_sql(HTM::Namespace.expand(format(STATS_SQL, filter:)), limit.to_i).all
        end

        # Names of the canonical entities active nodes mention, by type,
        # newest first: what an extractor is shown so it reuses known
        # names. An entity nothing active mentions (never linked, or
        # forgotten) is not shown.
        #
        # @param types [Array<String, Symbol>]
        # @param limit [Integer] names per type
        # @return [Hash{String => Array<String>}] types with no entities are left out
        def names_by_type(types, limit: 20)
          types.to_h { [HTM::EntityText.normalize_type(it), newest_names(it, limit)] }.reject { |_type, names| names.empty? }
        end

        # Names of the newest canonical entities of one type that active nodes mention
        #
        # @param type [String, Symbol]
        # @param limit [Integer]
        # @return [Array<String>]
        def newest_names(type, limit)
          canonical.of_type(type).mentioned.order(Sequel.desc(:created_at), Sequel.desc(ID)).limit(limit.to_i).select_map(:name)
        end
      end

      # Record another spelling of this entity. Its own name, a blank and an
      # alias it already has (whatever the case) are ignored.
      #
      # @param text [String]
      # @return [HTM::Models::EntityAlias, nil] the alias; nil when ignored as blank or as the name
      def add_alias(text)
        text = HTM::EntityText.normalize_name(text)
        return nil if text.empty? || text.casecmp?(name)

        HTM::Models::EntityAlias.record(entity_id: id, text:)
      end

      # Record +text+ as an alias (see #add_alias), unless another entity of
      # the type is named so: the text would resolve to that entity, not
      # this one, and undoing a merge could not give it back
      #
      # @param text [String]
      # @return [HTM::Models::EntityAlias, nil]
      def learn_alias(text)
        add_alias(text) if self.class.of_type(entity_type).named(text).exclude(ID => id).empty?
      end

      # This entity's aliases
      #
      # @return [Array<String>] sorted
      def aliases = entity_aliases_dataset.order(:alias).select_map(:alias)

      # Every name this entity goes by: its name, then its aliases
      #
      # @return [Array<String>]
      def names = [name, *aliases]

      in_own_namespace :canonical, :family_ids, :merge_into!, :unmerge!, :nodes, :mention_count, :first_seen_at, :last_seen_at,
                       :mentions, :learn_alias, :restore!
    end
  end
end
