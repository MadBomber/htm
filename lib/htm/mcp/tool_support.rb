# frozen_string_literal: true

class HTM
  module MCP
    # Private helpers shared by the MCP tool and resource classes: session
    # access, logging through the session logger, JSON responses, and the
    # node and robot shapes the tools return.
    module ToolSupport
      private

      def session_htm = Session.htm_instance

      def log_info(message) = Session.logger&.info(message)

      def log_warn(message) = Session.logger&.warn(message)

      def log_error(message) = Session.logger&.error(message)

      # JSON failure response carrying an error message
      def failure(message) = { success: false, error: message }.to_json

      # The robot_id/robot_name pair for an HTM instance
      def robot_identity(htm) = { robot_id: htm.robot_id, robot_name: htm.robot_name }

      # The Robot record behind an HTM instance
      def robot_record(htm) = HTM::Models::Robot[htm.robot_id]

      # Names of a node's tags
      def tag_names(node) = node.tags.map(&:name)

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

      # The Node (tags loaded) with the given id, or nil
      def node_with_tags(id) = HTM::Models::Node.eager(:tags).first(id:)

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
    end
  end
end
