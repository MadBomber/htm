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

      # The entry point of a queue (HTM::Jobs::Runner::ENTRY_POINTS), by the same rule
      def perform_once(**params)
        each_scope(params) { super(**it) }
      end

      # GenerateEntitiesJob.rebuild, by the same rule
      def rebuild(**params)
        each_scope(params) { super(**it) }
      end

      private

      def each_scope(params, &)
        case params
        in { node_ids: } then each_namespace(NodeScope.of(node_ids), params, &)
        in { node_id: } then HTM::Namespace.with(NodeScope.of([node_id]).keys.first) { yield params }
        end
      end

      # Every namespace has its turn before a failure is raised, as every
      # node has in HTM::Jobs::NodeBatch
      def each_namespace(ids_by_name, params)
        result = failure = nil
        ids_by_name.each do |name, own|
          result = HTM::Namespace.with(name) { yield params.merge(node_ids: own) }
        rescue StandardError => e
          failure ||= e
        end
        raise failure if failure

        result
      end
    end
  end
end
