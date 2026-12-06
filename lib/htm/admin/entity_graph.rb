# frozen_string_literal: true

class HTM
  module Admin
    # `htm entities graph`: write an interactive force-directed graph of
    # entities as one self-contained, dark-themed HTML file. It draws the
    # page `htm tags graph` draws (TagGraph.page_data, publish and the
    # template behind them) with other nodes and wording.
    #
    # With an entity: that entity, the memories that mention it and the
    # entities those memories also mention, each mention a link. Without:
    # the most mentioned entities, two of them linked when one memory
    # mentions both.
    #
    # Reading the database (Focus#rows, Overview#rows) is kept apart from
    # shaping the data (EntityGraph::Shape), so each can be tested on its own.
    #
    # @example
    #   HTM::Admin::EntityGraph.for("Globex").write(path: "globex.html")
    #   HTM::Admin::EntityGraph.for(type: "person", limit: 100).write
    #
    class EntityGraph
      DEFAULT_PATH = 'entities_graph.html'

      # The graph of one entity, or the overview without a name
      #
      # @param name [String, nil] an entity's name, alias or id
      # @param scope [Hash] type: (of +name+ when several types share it, else the only type shown)
      #   and limit: (memories of an entity, or entities, at most)
      # @return [EntityGraph]
      #
      def self.for(name = nil, **scope) = name ? Focus.new(name, **scope) : Overview.new(**scope)

      # Write the graph page
      #
      # @param path [String] Output file
      # @param title [String, nil] Page title; defaults to one naming the entity
      # @param d3_js [String, nil, Symbol] as for TagGraph.write
      # @param out [IO]
      # @return [String, nil] the path written, nil when there is nothing to draw
      # @raise [HTM::NotFoundError, HTM::Admin::Error] for an unknown or shared name
      #
      def write(path: DEFAULT_PATH, title: nil, d3_js: :fetch, out: $stdout)
        Admin.connect!
        drawn = data
        return Admin.say(out, nothing_to_draw) if drawn[:nodes].empty?

        title ||= default_title
        TagGraph.publish(drawn, path:, out:, d3_js:, title:)
        out.puts Shape.written_summary(path, drawn)
        path
      end

      # One entity with the memories that mention it and the entities those memories also mention
      class Focus < EntityGraph
        # Memories shown unless a limit is given
        LIMIT = 200

        # @param name [String] the entity's name, alias or id
        # @param type [String, nil] its type, when several types share the name
        # @param limit [Integer, nil] memories at most, latest event first
        #
        def initialize(name, type: nil, limit: nil)
          super()
          limit ||= LIMIT
          @name = name
          @type = type
          @limit = limit
        end

        # @return [Hash] the page's data: { meta:, branches:, sources:, nodes:, edges: }
        def data = Shape.focus(rows)

        # @return [String] "HTM entity graph: Globex"
        def default_title = "HTM entity graph: #{@name}"

        # @return [String] why there is no page to write
        def nothing_to_draw = "No active memory mentions #{@name}."

        # Read the entity's latest memories, the entities they mention and the files they came from
        #
        # @return [Hash] { entity: { id:, name:, type: }, nodes:, mentions:, parents:, sources: } as
        #   plain rows, mentions being node id => [{ id:, name:, type:, aliases: }]
        #
        def rows
          entity = EntityCommands.find(@name, @type)
          nodes = entity.nodes.reverse(:occurred_at, HTM::Models::Node::ID).limit(@limit)
                        .select(:id, :content, :epistemic_status, :source_id, :occurred_at).naked.all
          {
            entity: HTM::EntityMemory::Facts.brief(entity), nodes:, mentions: mentions_on(nodes.map { it[:id] }),
            parents: TagGraph.parent_rows(nodes), sources: HTM.db[:file_sources].select(:id, :file_path, :frontmatter).all
          }
        end

        private

        # @return [Hash{Integer => Array<Hash>}] node id => the entities it mentions, each with its other names
        def mentions_on(node_ids)
          mentions = HTM::EntityLookup.by_node(node_ids)
          named = HTM::Models::Entity.with_ids(mentions.values.flatten.map { it[:id] }.uniq).all
          Shape.with_aliases(mentions, HTM::EntityMemory::Facts.other_names(named))
        end
      end

      # The most mentioned entities, two of them linked when one memory mentions both
      class Overview < EntityGraph
        # Entities shown unless a limit is given
        LIMIT = 60

        # Pairs of the given entities (each with everything merged into it)
        # that active nodes mention together, with the number of such nodes
        PAIRS_SQL = <<~SQL
          WITH RECURSIVE roots(id, root_id) AS (
            SELECT id, id FROM entities WHERE id IN :ids
            UNION ALL
            SELECT e.id, r.root_id FROM entities e JOIN roots r ON e.merged_into_id = r.id WHERE e.deleted_at IS NULL
          ),
          mentions AS (
            SELECT DISTINCT r.root_id AS entity_id, ne.node_id
            FROM roots r
            JOIN node_entities ne ON ne.entity_id = r.id
            JOIN nodes n ON n.id = ne.node_id AND n.deleted_at IS NULL
          )
          SELECT a.entity_id AS source, b.entity_id AS target, COUNT(*) AS shared
          FROM mentions a
          JOIN mentions b ON b.node_id = a.node_id AND a.entity_id < b.entity_id
          GROUP BY a.entity_id, b.entity_id
          ORDER BY a.entity_id, b.entity_id
        SQL

        # @param type [String, nil] only entities of this type
        # @param limit [Integer, nil] entities at most, most mentioned first
        #
        def initialize(type: nil, limit: nil)
          super()
          limit ||= LIMIT
          @type = type
          @limit = limit
        end

        # @return [Hash] the page's data: { meta:, branches:, sources:, nodes:, edges: }
        def data = Shape.overview(rows)

        # @return [String] the page's title
        def default_title = 'HTM entity graph'

        # @return [String] why there is no page to write
        def nothing_to_draw = @type ? "No memory mentions an entity of type '#{@type}'." : 'No memory mentions an entity yet.'

        # Read the most mentioned entities and how often each two are mentioned together
        #
        # @return [Hash] { entities:, pairs: } with entity summaries (HTM::EntityMemory::Facts.summary)
        #   and [entity id, entity id, nodes mentioning both] pairs
        #
        def rows
          entities = HTM::Models::Entity.most_mentioned(type: EntityCommands.known_type!(@type), limit: @limit)
          ids = entities.map(&:id)
          pairs = ids.empty? ? [] : HTM.db.fetch(PAIRS_SQL, ids:).map { it.values_at(:source, :target, :shared) }
          { entities: HTM::EntityMemory::Facts.summaries(entities), pairs: }
        end
      end

      # The page's data from plain rows: no database, so each function can
      # be tested with rows written by hand
      module Shape
        # The branch (legend group) of the memories in an entity's graph
        MEMORY_BRANCH = 'memory'

        # Radius of the least and of the most mentioned entity
        RADIUS = [6.0, 14.0].freeze

        # What every entity graph tells the page in place of the tag graph's look and wording
        PAGE = {
          theme: 'dark',
          labels: { group: 'Entity type', others: 'other types', find: 'Find a name or text', links: 'Linked to' }
        }.freeze

        # Closes the footer of an entity's graph and of the overview
        NOTES = {
          focus: 'Each link is one memory mentioning one entity.',
          overview: 'Two entities are linked when one memory mentions both; the weight is the share of the ' \
                    'memories mentioning either that mention both (Jaccard).'
        }.transform_values do |links|
          "#{links} An entity counts with everything merged into it, and only active memories count. Drag to pan, " \
            'scroll or pinch to zoom, click a node for its details. Regenerate with htm entities graph.'
        end.freeze

        module_function

        # @return [Array<String>] the lines reported once +data+ is written to +path+
        def written_summary(path, data)
          entities, memories = data[:nodes].partition { it[:id].is_a?(String) }.map(&:size)
          ["Entity graph written to: #{path}",
           "Entities: #{entities}, memories: #{memories}, links: #{data[:edges].size}, sources: #{data[:sources].size}"]
        end

        # @param mentions [Hash{Integer => Array<Hash>}] node id => [{ id:, name:, type: }]
        # @param other_names [Hash{Integer => Array<String>}] entity id => its other names
        # @return [Hash{Integer => Array<Hash>}] +mentions+, each entity with aliases:
        def with_aliases(mentions, other_names) = mentions.transform_values { aliased(it, other_names) }

        # @return [Array<Hash>] the entities, each with aliases: from +other_names+
        def aliased(entities, other_names) = entities.map { it.merge(aliases: other_names.fetch(it[:id], [])) }

        # One entity's graph: the entity, its memories and the entities
        # named with it, a link per mention
        #
        # @param rows [Hash] see EntityGraph::Focus#rows
        # @return [Hash] { meta:, branches:, sources:, nodes:, edges: } (see TagGraph.page_data)
        #
        def focus(rows)
          mentions = rows[:mentions]
          sources  = rows[:sources].to_h { [it[:id], it] }
          entities = entity_vertices(mentions.values.flatten.tally)
          memories = rows[:nodes].map { memory_vertex(it, rows, sources) }
          edges    = mentions.flat_map { |node_id, named| mention_edges(node_id, named) }
          TagGraph.page_data(entities + memories, edges, sources, **PAGE, note: NOTES[:focus], slider: false,
                                                                  figs: figures(entities, memories, edges),
                                                                  lede: focus_lede(rows[:entity], memories.size, entities.size - 1))
        end

        # @return [Array<Array>] a [node id, entity key, 1.0] link from the node to each entity it mentions
        def mention_edges(node_id, entities) = entities.map { [node_id, key(it[:id]), 1.0] }

        # The overview: the entities, two of them linked by the Jaccard
        # overlap of the memories mentioning them
        #
        # @param rows [Hash] see EntityGraph::Overview#rows
        # @return [Hash] { meta:, branches:, sources:, nodes:, edges: } (see TagGraph.page_data)
        #
        def overview(rows)
          counted = rows[:entities].to_h { [it, it[:mention_count]] }
          nodes   = entity_vertices(counted)
          edges   = overlaps(rows[:pairs], counted.transform_keys { it[:id] })
          TagGraph.page_data(nodes, edges, {}, **PAGE, note: NOTES[:overview], slider: { min: 0, value: 0 },
                                               figs: figures(nodes, [], edges),
                                               lede: "The #{nodes.size} most mentioned entities, linked when one memory mentions both.")
        end

        # @param pairs [Array<Array>] [entity id, entity id, nodes mentioning both]
        # @param counts [Hash{Integer => Integer}] nodes mentioning each entity
        # @return [Array<Array>] [entity key, entity key, Jaccard overlap]: shared nodes over nodes mentioning either
        def overlaps(pairs, counts)
          pairs.map { |from, to, shared| [key(from), key(to), shared.fdiv(counts[from] + counts[to] - shared)] }
        end

        # @return [String] how the page keys entity +id+, apart from the node ids
        def key(id) = "e#{id}"

        # @return [Array<Array>] the page's headline figures, [value, label] pairs, zeros left out
        def figures(entities, memories, edges)
          [[entities.size, 'entities'], [memories.size, 'memories'], [edges.size, 'links']].reject { |value, _label| value.zero? }
        end

        # @return [String] the page's opening sentence for one entity's graph
        def focus_lede(entity, memories, others)
          "#{entity[:name]} (#{entity[:type]}): the #{memories} latest #{memories == 1 ? 'memory' : 'memories'} mentioning it " \
            "and the #{others} other #{others == 1 ? 'entity' : 'entities'} they mention."
        end

        # The entities as the page draws them, sized by how many memories mention each
        #
        # @param counted [Hash{Hash => Integer}] entity ({ id:, name:, type:, aliases: }, maybe
        #   description:) => memories mentioning it
        # @return [Array<Hash>]
        #
        def entity_vertices(counted)
          most = counted.values.max
          counted.map { |entity, count| entity_vertex(entity, count, radius(count, most)) }
        end

        # One entity as the page draws it
        #
        # @param entity [Hash] { id:, name:, type:, aliases: }, maybe description:
        # @param count [Integer] memories mentioning it
        # @param radius [Float]
        # @return [Hash] { id:, h: heading, k: kind line, c: content, p: false, s: nil, b: type, t: names, tl:, r: }
        #
        def entity_vertex(entity, count, radius)
          name, type = entity.values_at(:name, :type)
          mentioned = "in #{count} #{count == 1 ? 'memory' : 'memories'}"
          {
            id: key(entity[:id]), h: name, k: "#{type} · #{mentioned}", c: entity[:description] || "#{name} is mentioned #{mentioned}.",
            p: false, s: nil, b: type, t: entity[:aliases], tl: 'Also known as', r: radius
          }
        end

        # @return [Float] an entity's radius: its share of the most mentions, by area
        def radius(count, most)
          least, widest = RADIUS
          (least + ((widest - least) * Math.sqrt(count.fdiv(most)))).round(1)
        end

        # One memory as the page draws it
        #
        # @param row [Hash] nodes row with :id, :content, :epistemic_status, :source_id, :occurred_at
        # @param rows [Hash] EntityGraph::Focus#rows' rows (for :mentions and :parents)
        # @param sources [Hash{Integer => Hash}] file_sources rows by id
        # @return [Hash] { id:, k: kind line, c: content, p: proposition?, s: source id, b: "memory", t: entity names, tl: }
        #
        def memory_vertex(row, rows, sources)
          id = row[:id]
          proposition = TagGraph.proposition?(row)
          {
            id:, k: [proposition ? 'Proposition' : 'Memory', row[:occurred_at]&.strftime('%Y-%m-%d')].compact.join(' · '),
            c: row[:content].to_s[0, TagGraph::CONTENT_CHARS], p: proposition, s: TagGraph.source_key(id, rows[:parents], sources),
            b: MEMORY_BRANCH, t: rows[:mentions].fetch(id, []).map { it[:name] }, tl: 'Mentions'
          }
        end
      end
    end
  end
end
