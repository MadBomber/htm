# frozen_string_literal: true

class HTM
  module Jobs
    # Node lookup shared by the background jobs
    #
    # @example
    #   class GenerateTagsJob
    #     extend HTM::Jobs::NodeLookup
    #   end
    #
    module NodeLookup
      private

      # Fetch an active node, logging a warning under the job's name when it is gone
      #
      # @param node_id [Integer]
      # @return [HTM::Models::Node, nil]
      #
      def find_node(node_id)
        node = HTM::Models::Node.first(id: node_id)
        HTM.logger.warn "#{name.split('::').last}: Node #{node_id} not found" unless node
        node
      end
    end
  end
end
