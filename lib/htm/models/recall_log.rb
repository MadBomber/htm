# frozen_string_literal: true

require_relative 'namespaced'

class HTM
  module Models
    # RecallLog: one recall and the nodes it returned.
    #
    # Written by HTM::RecallLog.record while recall_log.enabled is set; read
    # through HTM::RecallLog.recent and HTM::RecallLog.for_node. A row holds
    # the query, the options that narrowed it (filters), the robot, and the
    # returned node ids with their scores (results, and node_ids for lookups).
    # It never holds memory content.
    class RecallLog < Sequel::Model(:recall_logs)
      many_to_one :robot, class: 'HTM::Models::Robot', key: :robot_id

      include Namespaced

      plugin :validation_helpers

      def validate
        super
        validates_not_null :query # empty for a recall by its filters alone
        validates_presence :strategy
      end

      dataset_module do
        # Newest first
        def newest_first = order(Sequel.desc(:id))

        # The recalls of one robot
        def by_robot(robot_id) = where(robot_id:)

        # The recalls that returned node +node_id+ (answered from the GIN index on node_ids)
        def with_node(node_id) = where(Sequel.lit('node_ids @> ARRAY[?]::bigint[]', node_id.to_i))

        # The rows beyond the newest +keep+, found through the primary key
        def beyond_newest(keep) = where(Sequel[:id] <= unordered.select(:id).order(Sequel.desc(:id)).offset(keep).limit(1))

        # The rows written before +time+
        def older_than(time) = where(Sequel[:created_at] < time)
      end

      keep_to_namespace
    end
  end
end
