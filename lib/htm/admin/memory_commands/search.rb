# frozen_string_literal: true

class HTM
  module Admin
    module MemoryCommands
      # Commands that read memory: recall (search), show, related,
      # propositions, stats and the robots sharing memory
      #
      # @example
      #   HTM::Admin::MemoryCommands::Search.new(json: true).recall("pgvector", strategy: "hybrid")
      #
      class Search < Base
        STRATEGIES = %w[vector fulltext hybrid].freeze

        # @return [Symbol] +strategy+ as a Symbol
        # @raise [ArgumentError] unless it is one of STRATEGIES
        def self.strategy!(strategy)
          raise ArgumentError, "strategy must be one of: #{STRATEGIES.join(', ')}" unless STRATEGIES.include?(strategy.to_s)

          strategy.to_sym
        end

        # One line of the robots table
        ROBOT_ROW = '%<id>6s  %<nodes>7s  %<active>-16s  %<name>s'

        # Search memory. Found memories join the robot's working memory.
        #
        # @param query [String]
        # @param strategy [String] vector, fulltext or hybrid
        # @param filters [Hash] limit:, timeframe:, metadata:, query_tags:, with_relevance:,
        #   time_axis: (event or recorded), as_of: (a moment the memories were true at),
        #   include_history: (follow each result with the states it replaced),
        #   status: (epistemic statuses to keep), min_confidence:, and the entity filters
        #   entities: (names, aliases or ids), entity_match: (any or all), entity_type:
        # @return [Hash] { query:, strategy:, robot_name:, count:, results: }
        # @raise [ArgumentError] for an unknown strategy or a bad timeframe
        # @raise [HTM::Admin::Error] for an entity_type no entity has
        #
        def recall(query, strategy: 'hybrid', limit: 10, **filters)
          Search.strategy!(strategy)
          # memory connects before the filters' entity type is looked up
          rows    = memory.recall(query, **EntityCommands.typed(NodeView.recall_options(limit:, strategy:, **filters)))
          results = NodeView.recall_entries(rows)
          count   = results.length
          report({ query:, strategy:, robot_name: memory.robot_name, count:, results: }) do
            out.puts "#{count} #{count == 1 ? 'memory' : 'memories'} for #{query.inspect} (#{strategy})"
            print_entries(results, '')
          end
        end

        # The history of a memory: its states and the changes between them
        #
        # @param subject [String] a node id, or a query whose top matches seed the histories
        # @param strategy [String] vector, fulltext or hybrid (for a query)
        # @param limit [Integer] matches to seed from
        # @param depth [Integer] links to follow at most
        # @return [Hash] { subject:, count:, histories: } (see HTM#timeline)
        # @raise [ArgumentError] for an unknown strategy
        # @raise [HTM::NotFoundError] for an unknown node id
        #
        def timeline(subject, strategy: 'fulltext', limit: 5, depth: HTM::Timeline::MAX_DEPTH)
          histories = memory.timeline(subject, strategy: Search.strategy!(strategy), limit:, max_depth: depth)
          report_histories({ subject: }, histories, "No memories for #{subject.inspect}")
        end

        # The history of an entity: its latest memories and the states they replaced, in time order
        #
        # @param name [String] the entity's name, alias or id
        # @param type [String, nil] its type, for a name several types share
        # @param depth [Integer] links to follow at most
        # @return [Hash] { entity: { id:, name:, type: }, count:, histories: } (see HTM#timeline)
        # @raise [HTM::NotFoundError, HTM::Admin::Error] for an unknown or shared name
        #
        def entity_timeline(name, type: nil, depth: HTM::Timeline::MAX_DEPTH)
          entity = entity_named(name, type, option: '--entity-type')
          about  = brief(entity)
          report_histories({ entity: about }, memory.timeline(entity:, max_depth: depth),
                           "No active memory mentions #{EntityLines.label(about)}")
        end

        # When was +query+ first mentioned, and can memory establish it?
        #
        # @param query [String]
        # @param strategy [String] vector, fulltext or hybrid
        # @param limit [Integer] matches to judge
        # @param timeframe [String, nil] as for recall
        # @return [Hash] see HTM#first_mention, times as ISO8601
        # @raise [ArgumentError] for an unknown strategy
        #
        def first_mention(query, strategy: 'fulltext', limit: 50, timeframe: nil)
          answer = NodeView.first_mention_view(
            memory.first_mention(query, strategy: Search.strategy!(strategy), limit:, timeframe: NodeView.timeframe_input(timeframe))
          )
          report(answer) { out.puts Text.first_mention_lines(answer) }
        end

        # Print one node in full, soft-deleted or not
        #
        # @return [Hash] the node's details (NodeView.node_detail) and source_file
        # @raise [HTM::NotFoundError] when there is no such node
        #
        def show(node_id)
          Admin.connect!
          node      = NodeView.find_node!(node_id)
          source_id = node.source_id
          source    = source_id && HTM::Models::FileSource[source_id]
          detail    = { **NodeView.node_detail(node), source_file: source&.file_path }
          report(detail) do
            print_pairs("Node #{detail[:id]}", Text.detail_pairs(detail))
            out.puts '', detail[:content]
          end
        end

        # Nodes linked to +node_id+ in the relationship graph, strongest first
        #
        # @return [Hash] { node_id:, count:, related: }
        #
        def related(node_id, limit: 10, min_weight: 0.0)
          Admin.connect!
          NodeView.find_node!(node_id)
          entries = NodeView.related_entries(node_id, limit:, min_weight:)
          report({ node_id:, count: entries.length, related: entries }) do
            out.puts "Memories related to node #{node_id}:"
            print_entries(entries, 'None.')
          end
        end

        # Break +text+ into atomic propositions with the configured LLM
        #
        # @return [Hash] { count:, propositions:, node_ids: [] }
        #
        def propositions(text) = report_propositions(HTM.extract_propositions(text), [])

        # Break +text+ into atomic propositions and store each one as its own memory
        #
        # @return [Hash] { count:, propositions:, node_ids: }
        #
        def remember_propositions(text)
          found = HTM.extract_propositions(text)
          report_propositions(found, found.map { memory.remember(it, status: :extracted) })
        end

        # Counts across all of memory (NodeView.memory_statistics), with the
        # entity counts (EntityCommands.counts) as entities:
        #
        # @return [Hash]
        #
        def stats
          Admin.connect!
          statistics = { **NodeView.memory_statistics, entities: EntityCommands.counts }
          report(statistics) do
            statistics.each { |section, counts| print_pairs(section.to_s.capitalize, labelled(counts)) }
          end
        end

        # The robots sharing memory, most recently active first
        #
        # @return [Hash] { count:, robots: }
        #
        def robots(limit: 50)
          Admin.connect!
          robots = NodeView.robot_entries(limit:)
          report({ count: robots.length, robots: }) do
            out.puts format(ROBOT_ROW, id: 'ID', nodes: 'Nodes', active: 'Last active', name: 'Name')
            robots.each { out.puts robot_line(it) }
          end
        end

        private

        # Report HTM#timeline's histories under +subject+ ({ subject: } or { entity: }), or +none+ without any
        def report_histories(subject, histories, none)
          histories = NodeView.timeline_view(histories)
          count     = histories.length
          report({ **subject, count:, histories: }) do
            out.puts none if count.zero?
            histories.each_with_index { |history, idx| print_history(history, idx + 1) }
          end
        end

        def report_propositions(found, node_ids)
          report({ count: found.length, propositions: found, node_ids: }) do
            found.each_with_index { |proposition, idx| out.puts Text.proposition_line(proposition, node_ids[idx]) }
          end
        end

        # Statistic names as labels: "with_tags" => "with tags"; a breakdown as "person 3, organization 2"
        def labelled(counts)
          counts.to_h { |key, value| [key.to_s.tr('_', ' '), value.is_a?(Hash) ? EntityCommands.type_list(value) : value] }
        end

        def robot_line(robot)
          Kernel.format(ROBOT_ROW, id: robot[:id], nodes: robot[:node_count],
                            active: MemoryCommands.short_time(robot[:last_active]), name: robot[:name])
        end

        def print_history(history, number)
          out.puts '' if number > 1
          out.puts "History #{number} (#{MemoryCommands.plural(history[:node_ids].size, 'state')})"
          history[:entries].each { out.puts "  #{Text.timeline_line(it)}" }
        end
      end
    end
  end
end
