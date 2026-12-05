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
        #   time_axis: (event or recorded), as_of: (a moment the memories were true at),
        #   include_history: (follow each result with the states it replaced),
        #   status: (epistemic statuses to keep), min_confidence:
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
          raise ArgumentError, "strategy must be one of: #{STRATEGIES.join(', ')}" unless STRATEGIES.include?(strategy)

          histories = NodeView.timeline_view(memory.timeline(subject, strategy: strategy.to_sym, limit:, max_depth: depth))
          count     = histories.length
          report({ subject:, count:, histories: }) do
            out.puts "No memories for #{subject.inspect}" if count.zero?
            histories.each_with_index { |history, idx| print_history(history, idx + 1) }
          end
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
          raise ArgumentError, "strategy must be one of: #{STRATEGIES.join(', ')}" unless STRATEGIES.include?(strategy)

          answer = NodeView.first_mention_view(
            memory.first_mention(query, strategy: strategy.to_sym, limit:, timeframe: NodeView.timeframe_input(timeframe))
          )
          report(answer) { print_first_mention(answer) }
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
          report_propositions(found, found.map { memory.remember(it, status: :extracted) })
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

        def print_first_mention(answer)
          direct, earlier = answer.values_at(:earliest_direct, :earlier_indirect)
          out.puts "#{answer[:matches]} #{answer[:matches] == 1 ? 'memory' : 'memories'} for #{answer[:topic].inspect}"
          return out.puts('Nothing in memory mentions it.') if answer[:matches].zero?

          out.puts(answer[:established] ? 'First mention established:' : 'First mention NOT established.')
          out.puts direct ? "  earliest direct:  #{mention_line(direct)}" : '  no direct evidence'
          earlier.each { out.puts "  earlier indirect: #{mention_line(it)}" }
          out.puts "  earliest known:   #{MemoryCommands.short_time(answer[:earliest_known])}" unless answer[:established]
        end

        # "2026-03-01 09:00  [12] stated  content"
        def mention_line(entry)
          at = MemoryCommands.short_time(entry[:at])
          at = "~#{at}" if entry[:time_source] == 'inferred'
          from = entry[:evidence].any? ? " (from #{MemoryCommands.id_list(entry[:evidence])})" : ''
          "#{at}  [#{entry[:node_id]}] #{MemoryCommands.knowledge(entry[:epistemic_status], entry[:confidence])}" \
            "#{from}  #{MemoryCommands.preview(entry[:content])}"
        end

        def print_history(history, number)
          out.puts '' if number > 1
          out.puts "History #{number} (#{MemoryCommands.plural(history[:node_ids].size, 'state')})"
          history[:entries].each { out.puts "  #{timeline_line(it)}" }
        end

        # "2026-03-01 09:00  [10] superseded  content" or
        # "2026-06-01 09:00  -> #12 supersedes #10 (changed): reason"
        def timeline_line(entry)
          at = MemoryCommands.short_time(entry[:at])
          if entry[:type] == 'state'
            known = MemoryCommands.knowledge(entry[:epistemic_status], entry[:confidence])
            return "#{at}  [#{entry[:node_id]}] #{entry[:status].ljust(10)}  #{known}  #{MemoryCommands.preview(entry[:content])}"
          end

          change = entry[:transition] ? " (#{entry[:transition]})" : ''
          reason = entry[:reason] ? ": #{entry[:reason]}" : ''
          "#{at}  -> #{link_phrase(entry)}#{change}#{reason}"
        end

        def link_phrase(entry)
          newer, older = entry.values_at(:node_id, :replaces)
          case entry[:kind]
          when 'supersedes' then "##{newer} supersedes ##{older}"
          when 'merged_into' then "##{older} merged into ##{newer}"
          else "##{older} archived into digest ##{newer}"
          end
        end

        def link_lines(links)
          links.map do |link|
            extra = [link[:transition], link[:reason]].compact.join(': ')
            "##{link[:from]} #{link[:kind]} ##{link[:to]}#{" (#{extra})" unless extra.empty?}"
          end.join('; ')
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
            'Deleted' => detail[:deleted_at], 'Status' => detail[:status],
            'Known' => MemoryCommands.knowledge(detail[:epistemic_status], detail[:confidence]),
            'Evidence' => (MemoryCommands.id_list(detail[:evidence]) if detail[:evidence]&.any?),
            'Conflicts' => (MemoryCommands.id_list(detail[:conflicts]) if detail[:conflicts]&.any?),
            'Links' => (link_lines(detail[:links]) if detail[:links]&.any?), 'Tags' => detail[:tags].join(', '),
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
