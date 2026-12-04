# frozen_string_literal: true

require_relative 'tool'

class HTM
  module MCP
    # Helpers for tools that take a timeframe but no query to extract it from
    module TimeframeArgument
      private

      # The timeframe argument normalized to nil, a Range or an Array of Ranges
      #
      # @raise [ArgumentError] for 'auto', which needs a query
      def normalized_timeframe(text)
        input = timeframe_input(text)
        raise ArgumentError, "timeframe 'auto' needs a query; use recall" if input == :auto

        HTM::Timeframe.normalize(input)
      end

      # The timeframe argument as a single Range spanning every window, or nil
      def timeframe_span(text)
        timeframe = normalized_timeframe(text)
        return timeframe unless timeframe.is_a?(Array)

        timeframe.map(&:begin).min..timeframe.map(&:end).max
      end
    end

    # Tool: Most used tags
    class PopularTagsTool < Tool
      include TimeframeArgument

      read_only!
      description "List the most used tags, optionally only counting memories from a timeframe"

      arguments do
        optional(:limit).filled(:integer).description("Maximum number of tags (default: 20)")
        optional(:timeframe).filled(:string).description(
          "Only count memories from this time: natural language ('last week') or ISO8601 'start..end'"
        )
      end

      def call(limit: 20, timeframe: nil)
        log_info "PopularTagsTool called: limit=#{limit}, timeframe=#{timeframe.inspect}"

        guarded do
          tags = session_htm.long_term_memory.popular_tags(limit:, timeframe: timeframe_span(timeframe))

          success(timeframe:, count: tags.length, tags:)
        end
      end
    end

    # Tool: Tags that appear together
    class TopicRelationshipsTool < Tool
      read_only!
      description "Find pairs of tags that are used together on the same memories, most shared first"

      arguments do
        optional(:min_shared_nodes).filled(:integer).description("Minimum number of memories a pair shares (default: 2)")
        optional(:limit).filled(:integer).description("Maximum number of pairs (default: 50)")
      end

      def call(min_shared_nodes: 2, limit: 50)
        log_info "TopicRelationshipsTool called: min_shared_nodes=#{min_shared_nodes}, limit=#{limit}"

        guarded do
          pairs = session_htm.long_term_memory.topic_relationships(min_shared_nodes:, limit:).map do |row|
            { topic1: row['topic1'], topic2: row['topic2'], shared_nodes: row['shared_nodes'].to_i }
          end

          success(count: pairs.length, relationships: pairs)
        end
      end
    end

    # Tool: Memories carrying given tags
    class SearchByTagsTool < Tool
      include TimeframeArgument

      read_only!
      description "Find memories carrying any or all of the given tags, ranked by relevance"

      MATCHES = %w[any all].freeze

      arguments do
        required(:tags).array(:string).description("Exact tag names (e.g., ['database:postgresql', 'performance'])")
        optional(:match).filled(:string).description("'any' (at least one tag, default) or 'all' (every tag)")
        optional(:limit).filled(:integer).description("Maximum number of memories (default: 20)")
        optional(:timeframe).filled(:string).description(
          "Only memories from this time: natural language ('last week') or ISO8601 'start..end'"
        )
      end

      def call(tags:, match: 'any', limit: 20, timeframe: nil)
        log_info "SearchByTagsTool called: tags=#{tags.inspect}, match=#{match}, limit=#{limit}"

        guarded do
          raise ArgumentError, "match must be 'any' or 'all'" unless MATCHES.include?(match)

          rows    = session_htm.long_term_memory.search_by_tags(tags:, match: match.to_sym, limit:,
                                                                timeframe: normalized_timeframe(timeframe))
          results = recall_entries(rows)

          success(tags:, match:, count: results.length, results:)
        end
      end
    end

    # Tool: The tag hierarchy as text, Mermaid or SVG
    class TagTreeTool < Tool
      read_only!
      description "Render the tag hierarchy (or the branch under a prefix) as a text tree, a Mermaid flowchart, or SVG"

      # How each format draws a tag tree
      RENDERERS = {
        'text'    => ->(dataset, _direction) { HTM::Models::Tag.tree_string(dataset) },
        'mermaid' => ->(dataset, direction) { HTM::Models::Tag.tree_mermaid(direction:, dataset:) },
        'svg'     => ->(dataset, _direction) { HTM::Models::Tag.tree_svg(dataset:) }
      }.freeze
      FORMATS    = RENDERERS.keys.freeze
      DIRECTIONS = %w[TD LR BT RL].freeze

      arguments do
        optional(:prefix).filled(:string).description("Only the tags under this prefix (e.g., 'database')")
        optional(:format).filled(:string).description("'text' (default), 'mermaid' or 'svg'")
        optional(:direction).filled(:string).description("Mermaid direction: 'TD' (default), 'LR', 'BT' or 'RL'")
      end

      def call(prefix: nil, format: 'text', direction: 'TD')
        log_info "TagTreeTool called: prefix=#{prefix.inspect}, format=#{format}"

        guarded do
          raise ArgumentError, "format must be one of: #{FORMATS.join(', ')}" unless FORMATS.include?(format)
          raise ArgumentError, "direction must be one of: #{DIRECTIONS.join(', ')}" unless DIRECTIONS.include?(direction)

          dataset = prefix ? HTM::Models::Tag.with_prefix(prefix) : HTM::Models::Tag.dataset

          success(prefix:, format:, tree: render(format, dataset, direction))
        end
      end

      private

      def render(format, dataset, direction) = RENDERERS.fetch(format).call(dataset, direction)
    end

    # Tag analysis tools for registration
    TAG_TOOLS = [
      PopularTagsTool,
      TopicRelationshipsTool,
      SearchByTagsTool,
      TagTreeTool
    ].freeze
  end
end
