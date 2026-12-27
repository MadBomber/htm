# frozen_string_literal: true

require_relative '../namespace'
require_relative '../domain'

class HTM
  module Jobs
    # Runs a job in the namespace of the node it is given
    #
    # A job may run in another process (Sidekiq, ActiveJob) or be started
    # from anywhere, so the namespace is read from the node and is not part
    # of the job's arguments. Every method that starts a job calls
    # .in_scope_of or .in_scopes_of itself. A module prepended to the job
    # would do it unseen, but a test that stubs such a method (Minitest's
    # stub) leaves it calling itself without end.
    #
    # @example
    #   class GenerateTagsJob
    #     extend NodeScope
    #
    #     def self.perform(node_id:) = in_scope_of(node_id) { ... }
    #   end
    #
    module NodeScope
      # @param ids [Array<Integer>]
      # @return [Hash{String => Array<Integer>}] the ids of each namespace, in the order given
      def self.of(ids)
        names = HTM.db[:nodes].where(id: ids).select_hash(:id, :namespace)
        (ids & names.keys).group_by { names[it] }
      end

      # Runs the block in a namespace, with one domain from start to end
      #
      # @param name [String, nil] nil keeps to the current one
      # @return [Object] what the block returns
      def self.enter(name, &) = HTM::Namespace.with(name) { HTM::Domain::Assignments.hold(&) }

      # @param kept [StandardError, nil] the failure to be raised so far
      # @param found [StandardError] a later one
      # @return [StandardError] the one to raise: the first, but any before a
      #   PermanentFailure, which the queue would not retry. It takes over the
      #   other's HTM::Jobs::NodeFailures.
      def self.graver(kept, found)
        chosen, other = kept.nil? || kept.is_a?(PermanentFailure) ? [found, kept] : [kept, found]
        other.is_a?(NodeFailures) ? NodeFailures.attach(chosen, other.node_failures) : chosen
      end

      private

      # Runs the block in the namespace of a node, or in the current one when
      # there is no such node
      #
      # @param node_id [Integer]
      # @return [Object] what the block returns
      def in_scope_of(node_id, &) = NodeScope.enter(NodeScope.of([node_id]).keys.first, &)

      # Runs the block once for each namespace the nodes are in. Every
      # namespace has its turn before a failure is raised, as every node has
      # in HTM::Jobs::NodeBatch.
      #
      # @param node_ids [Array<Integer>]
      # @yieldparam own_ids [Array<Integer>] those of one namespace
      # @return [void]
      # @raise [StandardError] the first failure, a temporary one before a PermanentFailure
      def in_scopes_of(node_ids)
        failure = nil
        NodeScope.of(node_ids).each do |name, own_ids|
          NodeScope.enter(name) { yield own_ids }
        rescue StandardError => e
          failure = NodeScope.graver(failure, e)
        end
        raise failure if failure
      end
    end
  end
end
