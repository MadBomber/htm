# frozen_string_literal: true

require 'time'

class HTM
  module MCP
    # Private helpers shared by the MCP tool and resource classes: session
    # access, logging through the session logger, JSON responses, argument
    # conversion, and the node and robot shapes the tools return.
    module ToolSupport
      # Score columns of a recall row, by strategy: hybrid, vector, fulltext
      SCORE_KEYS = %w[rrf_score similarity rank].freeze

      # The value a caller passes as confirm: to allow a permanent delete
      CONFIRMATION = 'confirmed'

      # Errors a tool reports as a failure response instead of raising
      TOOL_ERRORS = [HTM::Error, ArgumentError, Sequel::Error, SystemCallError].freeze

      private

      def session_htm = Session.htm_instance

      def log_info(message) = Session.logger&.info(message)

      def log_warn(message) = Session.logger&.warn(message)

      def log_error(message) = Session.logger&.error(message)

      # JSON failure response carrying an error message
      def failure(message) = { success: false, error: message }.to_json

      # JSON success response
      def success(**fields) = { success: true, **fields }.to_json

      # Runs the block, turning an HTM, argument or database error into a
      # failure response
      def guarded
        yield
      rescue *TOOL_ERRORS => e
        log_error "#{self.class.name&.split("::")&.last} error: #{e.message}"
        failure(e.message)
      end

      # True when a destructive operation was confirmed with "confirmed"
      def confirmed?(confirm) = confirm.to_s == CONFIRMATION

      # The confirm: value HTM expects for a permanent delete
      def htm_confirmation(confirm) = confirmed?(confirm) ? :confirmed : nil

      # The robot_id/robot_name pair for an HTM instance
      def robot_identity(htm) = { robot_id: htm.robot_id, robot_name: htm.robot_name }

      # The Robot record behind an HTM instance
      def robot_record(htm) = HTM::Models::Robot[htm.robot_id]

      # Names of a node's tags
      def tag_names(node) = node.tags.map(&:name)

      # A node's metadata as a plain Hash
      def metadata_of(node) = node.metadata.to_h

      # A node as id/content/tags/created_at; content_limit truncates content
      def node_summary(node, content_limit: nil)
        content = node.content
        {
          id:         node.id,
          content:    content_limit ? content[0..content_limit] : content,
          tags:       node.tags.map(&:name),
          created_at: node.created_at.iso8601
        }
      end

      # Everything about a node except its embedding vector
      def node_detail(node)
        {
          **node_summary(node),
          metadata:            metadata_of(node),
          token_count:         node.token_count,
          access_count:        node.access_count,
          updated_at:          node.updated_at&.iso8601,
          last_accessed:       node.last_accessed&.iso8601,
          deleted_at:          node.deleted_at&.iso8601,
          **embedding_state(node.embedding_dimension),
          proposition:         node.proposition?,
          source_id:           node.source_id,
          chunk_position:      node.chunk_position
        }
      end

      def embedding_state(dimension) = { embedding_dimension: dimension, has_embedding: !dimension.nil? }

      # The Node (tags loaded) with the given id, or nil
      def node_with_tags(id) = HTM::Models::Node.eager(:tags).first(id:)

      # The Node with the given id, soft-deleted or not
      #
      # @raise [HTM::NotFoundError] when there is no such node
      def find_node!(id)
        HTM::Models::Node.with_deleted.eager(:tags).first(id:) or raise HTM::NotFoundError, "Node #{id} not found"
      end

      # Converts the timeframe argument to what HTM#recall accepts:
      # "auto" extracts it from the query, "start..end" is an ISO8601 range,
      # an ISO8601 date or time means since then, anything else is natural
      # language ("today", "last week", "few days ago", ...)
      #
      # @raise [ArgumentError] for an unparseable ISO8601 value
      def timeframe_input(text)
        text = text.to_s.strip
        return if text.empty?
        return :auto if text.casecmp?('auto')
        return iso_range(text) if text.include?('..')
        return Time.parse(text)..Time.now if text.match?(/\A\d{4}-\d{2}-\d{2}/)

        text
      end

      def iso_range(text)
        first, last = text.split('..', 2)
        Time.parse(first)..Time.parse(last)
      end

      # Keyword options for HTM#recall (raw rows) from MCP arguments; +filters+
      # are the optional timeframe:, metadata:, query_tags: and with_relevance:
      def recall_options(limit:, strategy:, **filters)
        {
          limit:, strategy: strategy.to_s.to_sym, raw: true,
          timeframe: timeframe_input(filters[:timeframe]), metadata: filters.fetch(:metadata, nil) || {},
          query_tags: filters.fetch(:query_tags, nil) || [], with_relevance: filters[:with_relevance] == true
        }
      end

      # Recall +query+ from +memory+ (an HTM or HTM::RobotGroup) as result
      # entries, logging the count under +label+; keywords go to recall_options
      def recall_results(memory, query, label, **)
        results = recall_entries(memory.recall(query, **recall_options(**)))
        log_info "#{label} complete: found #{results.length} memories"
        results
      end

      # Raw recall rows as result entries with tags and metadata; rows whose
      # node is gone are dropped
      def recall_entries(rows)
        nodes = HTM::Models::Node.where(id: rows.map { it['id'] }).eager(:tags).all.to_h { [it.id, it] }
        rows.filter_map do |row|
          node = nodes[row['id']] or next
          {
            id:         node.id,
            content:    row['content'],
            tags:       tag_names(node),
            metadata:   metadata_of(node),
            created_at: node.created_at.iso8601,
            score:      recall_score(row),
            relevance:  row['relevance']&.to_f&.round(4)
          }.compact
        end
      end

      def recall_score(row) = row.values_at(*SCORE_KEYS).compact.first&.to_f&.round(4)

      # The named robot group, or nil
      def find_group(name) = GroupSession.get_group(name)

      # JSON failure response for a group missing from this session
      def group_not_found(name) = failure("Group '#{name}' not found in this session")

      # Yields the named group and returns the block's value, or returns the
      # not-found response when the session has no such group
      def with_group(name)
        group = find_group(name)
        group ? yield(group) : group_not_found(name)
      end

      # Runs the block with $stdout pointed at $stderr: MCP speaks JSON-RPC on
      # STDOUT, so anything a library prints there would corrupt the protocol
      def quietly
        original = $stdout
        $stdout  = $stderr
        yield
      ensure
        $stdout = original
      end
    end
  end
end
