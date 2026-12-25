# frozen_string_literal: true

require_relative 'failure'

class HTM
  module Jobs
    # What the jobs that handle several nodes with one model call share
    module NodeBatch
      private

      # @param node_ids [Array<Integer>]
      # @return [Array<HTM::Models::Node>] the active ones, in the order given
      #
      def active_nodes(node_ids)
        HTM::Models::Node.where(id: node_ids).all.sort_by { node_ids.index(it.id) }
      end

      # Yields the nodes in groups of at most +size+. A group that fails is
      # handled again one node at a time by the job +single+, which skips or
      # repeats harmlessly what the group had already stored. In an outage
      # (HTM::Jobs::Failure.outage?) nothing more is tried.
      #
      # A node that fails for good is logged. A temporary failure is raised,
      # but only after every other node had its turn, so a queue that runs the
      # job again finds just the unfinished nodes left to do.
      #
      # @param nodes [Array<HTM::Models::Node>] those not done yet
      # @param size [Integer]
      # @param single [Class] a job with perform(node_id:)
      # @yieldparam group [Array<HTM::Models::Node>]
      # @return [void]
      # @raise [StandardError] the first temporary failure
      #
      def in_batches(nodes, size:, single:, &)
        failure = failures_until_outage(nodes.each_slice(size)) { |group| group_failures(group, single, &) }.first
        raise failure if failure
      end

      # Handles one group, node by node when it fails as a whole or has one node only
      #
      # @return [Array<StandardError>] the temporary failures left
      #
      def group_failures(group, single)
        if group.size > 1
          error = failure_of { yield group } or return []
          return [error] if Failure.outage?(error)

          HTM.logger.warn "#{name.split('::').last}: No usable result for nodes #{group.map(&:id).join(', ')}, " \
                          "doing them one at a time: #{error.message}"
        end
        failures_until_outage(group) { |node| [single_failure(node, single)].compact }
      end

      # Collects the temporary failures the block returns for each item, up to
      # and including an outage
      #
      # @param items [Enumerable]
      # @yieldreturn [Array<StandardError>]
      # @return [Array<StandardError>]
      #
      def failures_until_outage(items)
        items.each_with_object([]) do |item, failures|
          found = yield item
          failures.concat(found)
          break failures if found.any? { Failure.outage?(it) }
        end
      end

      # Runs +single+ for one node. A permanent failure is logged.
      #
      # @return [StandardError, nil] a temporary failure
      #
      def single_failure(node, single)
        params = { node_id: node.id }
        error = failure_of { single.perform(**params) } or return
        return error if Failure.temporary?(error)

        Failure.log(single, params, error, note: 'not retried')
        nil
      end

      # The error the block raises. It is returned, not handled in a rescue,
      # because Ruby would make it the cause of whatever fails next.
      #
      # @return [StandardError, nil]
      #
      def failure_of
        yield
        nil
      rescue StandardError => e
        e
      end
    end
  end
end
