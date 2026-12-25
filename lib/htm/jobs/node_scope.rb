# frozen_string_literal: true

require_relative '../namespace'

class HTM
  module Jobs
    # Runs a job in the namespace of the node it is given
    #
    # A job may run in another process (Sidekiq, ActiveJob) or be started
    # from anywhere, so the namespace is read from the node and is not part
    # of the job's arguments. Prepend it to the job's singleton class.
    #
    # @example
    #   class GenerateTagsJob
    #     singleton_class.prepend NodeScope
    #   end
    #
    module NodeScope
      # @param ids [Array<Integer>]
      # @return [Hash{String => Array<Integer>}] the ids of each namespace, in the order given
      def self.of(ids)
        names = HTM.db[:nodes].where(id: ids).select_hash(:id, :namespace)
        (ids & names.keys).group_by { names[it] }
      end

      # @param params [Hash] the job's arguments, with node_id: or node_ids:
      # @return [Object] what the job returns; for node_ids: in several namespaces, of the last run
      def perform(**params)
        each_scope(params) { super(**it) }
      end

      # GenerateEntitiesJob.rebuild, by the same rule
      def rebuild(**params)
        each_scope(params) { super(**it) }
      end

      private

      def each_scope(params)
        ids = params[:node_ids] or
          return HTM::Namespace.with(NodeScope.of([params[:node_id]]).keys.first) { yield params }

        NodeScope.of(ids).map { |name, own| HTM::Namespace.with(name) { yield params.merge(node_ids: own) } }.last
      end
    end
  end
end
