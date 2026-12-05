# frozen_string_literal: true

class HTM
  module Admin
    module MemoryCommands
      # Commands that search by tag: list and fuzzy-search tags, the most
      # used tags and tags used together, and the memories carrying tags
      #
      # @example
      #   HTM::Admin::MemoryCommands::TagSearch.new.tagged(%w[database:postgresql], match: "all")
      #
      class TagSearch < Base
        MATCHES = %w[any all].freeze

        # Every tag (or those under +prefix+) with how many memories carry it
        #
        # @return [Hash] { prefix:, count:, tags: }
        #
        def list(prefix = nil)
          Admin.connect!
          tags = TagCommands.scope(prefix).order(:name).all
          counts = HTM::Models::NodeTag.where(tag_id: tags.map(&:id)).group_and_count(:tag_id).to_hash(:tag_id, :count)
          entries = tags.map { { name: it.name, node_count: counts.fetch(it.id, 0) } }
          report({ prefix:, count: entries.length, tags: entries }) { print_counted(entries, :node_count) }
        end

        # Tags whose names resemble +query+ (typo-tolerant trigram match)
        #
        # @return [Hash] { query:, count:, tags: }
        #
        def search(query, limit: 20, min_similarity: 0.3)
          rows = long_term_memory.search_tags(query, limit:, min_similarity:)
          tags = rows.map { { name: it[:name], similarity: it[:similarity].to_f.round(3) } }
          report({ query:, count: tags.length, tags: }) { print_counted(tags, :similarity) }
        end

        # The most used tags, optionally counting only memories from +timeframe+
        #
        # @return [Hash] { timeframe:, count:, tags: }
        #
        def popular(limit: 20, timeframe: nil)
          tags = long_term_memory.popular_tags(limit:, timeframe: NodeView.timeframe_span(timeframe))
          report({ timeframe:, count: tags.length, tags: }) { print_counted(tags, :usage_count) }
        end

        # Pairs of tags used together on the same memories, most shared first
        #
        # @return [Hash] { count:, relationships: }
        #
        def pairs(min_shared_nodes: 2, limit: 50)
          rows  = long_term_memory.topic_relationships(min_shared_nodes:, limit:)
          pairs = rows.map { { topic1: it['topic1'], topic2: it['topic2'], shared_nodes: it['shared_nodes'].to_i } }
          report({ count: pairs.length, relationships: pairs }) do
            out.puts 'No tags share enough memories.' if pairs.empty?
            pairs.each { out.puts format('%<shared>6d  %<topic1>s + %<topic2>s', shared: it[:shared_nodes], **it) }
          end
        end

        # Memories carrying any (or all) of +tags+, ranked by relevance
        #
        # @return [Hash] { tags:, match:, count:, results: }
        # @raise [ArgumentError] for an unknown match
        #
        def tagged(tags, match: 'any', limit: 20, timeframe: nil)
          raise ArgumentError, "match must be one of: #{MATCHES.join(', ')}" unless MATCHES.include?(match)

          rows = long_term_memory.search_by_tags(tags:, match: match.to_sym, limit:,
                                                 filters: SearchFilters.build(timeframe: NodeView.normalized_timeframe(timeframe)))
          results = NodeView.recall_entries(rows)
          report({ tags:, match:, count: results.length, results: }) { print_entries(results, 'No memories carry those tags.') }
        end

        # Memories under a topic: tags starting with +topic+, exactly +topic+,
        # or (fuzzy) tags resembling it
        #
        # @param mode [Hash] exact: or fuzzy:
        # @return [Hash] { topic:, count:, results: }
        #
        def topic(topic, limit: 20, min_similarity: 0.3, **mode)
          rows    = long_term_memory.nodes_by_topic(topic, **mode, min_similarity:, limit:)
          ids     = rows.map { it[:id] || it['id'] }
          nodes   = HTM::Models::Node.where(id: ids).eager(:tags).all.to_h { [it.id, it] }
          results = ids.filter_map { nodes[it] }.map { NodeView.node_summary(it) }
          report({ topic:, count: results.length, results: }) { print_entries(results, "No memories under #{topic}.") }
        end

        private

        # One "value  name" line per entry
        def print_counted(entries, key)
          return out.puts('No tags.') if entries.empty?

          entries.each { out.puts format('%<value>8s  %<name>s', value: it[key], name: it[:name]) }
        end
      end
    end
  end
end
