# frozen_string_literal: true

require_relative '../node_view'

class HTM
  module MCP
    # Private helpers shared by the MCP tool and resource classes: session
    # access, logging through the session logger and JSON responses; the
    # node, recall and statistics shapes come from HTM::NodeView.
    module ToolSupport
      include HTM::NodeView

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

      # The entity an entity argument names
      #
      # @param reference [String] its name, one of its aliases, or its id
      # @param type [String, nil] the entity's type, for a name several types share
      # @param argument [String] the tool's argument that takes the type, for the error message
      # @return [HTM::Models::Entity] the canonical entity
      # @raise [HTM::NotFoundError] when memory knows no such entity
      # @raise [HTM::EntityError] when no entity has the type, or the name stands for several entities
      def entity_named(reference, type = nil, argument: 'type')
        entity_type!(type)
        one_entity(reference, type, argument)
      end

      # HTM::EntityLookup.find!, its error for a shared name naming the argument that settles it
      def one_entity(reference, type, argument)
        HTM::EntityLookup.find!(reference, type:)
      rescue HTM::EntityError => e
        raise HTM::EntityError, "#{e.message}#{", or pass #{argument}" unless type}"
      end

      # The robot_id/robot_name pair for an HTM instance
      def robot_identity(htm) = { robot_id: htm.robot_id, robot_name: htm.robot_name }

      # The Robot record behind an HTM instance
      def robot_record(htm) = HTM::Models::Robot[htm.robot_id]

      # Recall +query+ from +memory+ (an HTM or HTM::RobotGroup) as result
      # entries, logging the count under +label+; keywords go to recall_options
      def recall_results(memory, query, label, **)
        results = recall_entries(memory.recall(query, **recall_options(**)))
        log_info "#{label} complete: found #{results.length} memories"
        results
      end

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
