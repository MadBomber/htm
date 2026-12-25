# frozen_string_literal: true

require_relative 'failure_logging'

class HTM
  module Jobs
    # What the jobs that handle several nodes with one model call share
    module NodeBatch
      include FailureLogging

      private

      # @param node_ids [Array<Integer>]
      # @return [Array<HTM::Models::Node>] the active ones, in the order given
      #
      def active_nodes(node_ids)
        HTM::Models::Node.where(id: node_ids).all.sort_by { node_ids.index(it.id) }
      end

      # Yields the nodes in groups of at most +size+. A group that fails is
      # handled again one node at a time by the job +single+, which skips or
      # repeats harmlessly what the group had already stored. With the
      # circuit breaker open nothing is retried: the provider is down.
      #
      # @param nodes [Array<HTM::Models::Node>]
      # @param size [Integer]
      # @param single [Class] a job with perform(node_id:)
      # @yieldparam group [Array<HTM::Models::Node>]
      # @return [void]
      #
      def in_batches(nodes, size:, single:)
        nodes.each_slice(size) do |group|
          ids = group.map(&:id).join(', ')
          yield group
        rescue HTM::CircuitBreakerOpenError
          log_circuit_open(ids)
        rescue StandardError => e
          HTM.logger.warn "#{job_name}: No usable result for nodes #{ids}, doing them one at a time: #{e.message}"
          group.each { single.perform(node_id: it.id) }
        end
      end
    end
  end
end
