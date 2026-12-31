# frozen_string_literal: true

require_relative 'namespaced'
require_relative 'soft_deletion'

class HTM
  module Models
    # RobotNode Join Model - Links robots to nodes (many-to-many)
    #
    # This model represents the relationship between a robot and a node,
    # tracking when and how many times a robot has "remembered" a piece of content.
    #
    class RobotNode < Sequel::Model(:robot_nodes)
      extend Namespaced::ClassMethods
      include SoftDeletion

      # Associations
      many_to_one :robot, class: 'HTM::Models::Robot', key: :robot_id
      many_to_one :node, class: 'HTM::Models::Node', key: :node_id

      # Plugins
      plugin :validation_helpers
      plugin :timestamps, update_on_create: true

      # Validations
      def validate
        super
        validates_presence %i[robot_id node_id]
        validates_unique %i[robot_id node_id], message: 'already linked to this node'
      end

      # @param columns [Array<Symbol>] columns of this row
      # @return [Hash] the node, and the row's values in those columns
      def with_node(columns) = { node:, **values.slice(*columns) }

      # Dataset methods (scopes)
      dataset_module do
        def active
          where(deleted_at: nil)
        end

        def recent
          order(Sequel.desc(:last_remembered_at))
        end

        def by_robot(robot_id)
          where(robot_id: robot_id)
        end

        def by_node(node_id)
          where(node_id: node_id)
        end

        def frequently_remembered
          where { remember_count > 1 }.order(Sequel.desc(:remember_count))
        end

        def in_working_memory
          where(working_memory: true)
        end

        def deleted
          # unfiltered drops the default deleted_at IS NULL scope
          unfiltered.exclude(deleted_at: nil)
        end

        def with_deleted
          unfiltered
        end
      end

      # A row is in the namespace of its node
      keep_to_namespace_of :nodes, :node_id

      # Apply default scope for active records
      set_dataset(dataset.where(Sequel[:robot_nodes][:deleted_at] => nil))

      # Check if this node is in working memory
      #
      # @return [Boolean] true if working_memory is set
      #
      def working_memory?
        !!working_memory
      end

      # Record that a robot remembered this content again
      #
      # @return [RobotNode] Updated record
      #
      def record_remember!
        self.remember_count += 1
        self.last_remembered_at = Time.now
        save
        self
      end
    end
  end
end
