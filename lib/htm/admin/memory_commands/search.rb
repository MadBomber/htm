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

        # One line of the robots table
        ROBOT_ROW = '%<id>6s  %<nodes>7s  %<active>-16s  %<name>s'

        # Search memory. Found memories join the robot's working memory.
        #
        # @param query [String]
        # @param strategy [String] vector, fulltext or hybrid
        # @param filters [Hash] limit:, timeframe:, metadata:, query_tags:, with_relevance:,
        #   time_axis: (event or recorded), as_of: (a moment the memories were true at)
        # @return [Hash] { query:, strategy:, robot_name:, count:, results: }
        # @raise [ArgumentError] for an unknown strategy or a bad timeframe
        #
        def recall(query, strategy: 'hybrid', limit: 10, **filters)
          raise ArgumentError, "strategy must be one of: #{STRATEGIES.join(', ')}" unless STRATEGIES.include?(strategy)

          rows    = memory.recall(query, **NodeView.recall_options(limit:, strategy:, **filters))
          results = NodeView.recall_entries(rows)
          count   = results.length
          report({ query:, strategy:, robot_name: memory.robot_name, count:, results: }) do
            out.puts "#{count} #{count == 1 ? 'memory' : 'memories'} for #{query.inspect} (#{strategy})"
            print_entries(results, '')
          end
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
          report(detail) { print_detail(detail) }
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
          report_propositions(found, found.map { memory.remember(it, metadata: { is_proposition: true }) })
        end

        # Counts across all of memory (NodeView.memory_statistics)
        #
        # @return [Hash]
        #
        def stats
          Admin.connect!
          statistics = NodeView.memory_statistics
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

        def report_propositions(found, node_ids)
          report({ count: found.length, propositions: found, node_ids: }) do
            found.each_with_index { |proposition, idx| out.puts "#{bullet(node_ids[idx])}#{proposition}" }
          end
        end

        def bullet(node_id) = node_id ? "[#{node_id}] " : '- '

        # Statistic names as labels: "with_tags" => "with tags"
        def labelled(counts) = counts.to_h { |key, value| [key.to_s.tr('_', ' '), value] }

        def robot_line(robot)
          Kernel.format(ROBOT_ROW, id: robot[:id], nodes: robot[:node_count],
                            active: MemoryCommands.short_time(robot[:last_active]), name: robot[:name])
        end

        def print_detail(detail)
          print_pairs("Node #{detail[:id]}", detail_pairs(detail))
          out.puts '', detail[:content]
        end

        def detail_pairs(detail)
          dimension, file = detail.values_at(:embedding_dimension, :source_file)
          {
            'Occurred' => span(detail[:occurred_at], detail[:occurred_until]),
            'Valid' => validity(detail), 'Time source' => detail[:time_source],
            'Created' => detail[:created_at], 'Updated' => detail[:updated_at],
            'Last accessed' => detail[:last_accessed], 'Access count' => detail[:access_count],
            'Tokens' => detail[:token_count], 'Embedding' => dimension ? "#{dimension} dimensions" : 'none',
            'Proposition' => detail[:proposition] ? 'yes' : 'no',
            'Source' => file && "#{file} (chunk #{detail[:chunk_position]})",
            'Deleted' => detail[:deleted_at], 'Tags' => detail[:tags].join(', '),
            'Metadata' => detail[:metadata].to_json
          }.compact
        end

        def span(from, to) = to ? "#{from} .. #{to}" : from

        # "from .. until" when the node states a validity window, else nil
        def validity(detail)
          from, to = detail.values_at(:valid_from, :valid_until)
          "#{from || 'occurred_at'} .. #{to || 'now'}" if from || to
        end
      end
    end
  end
end
