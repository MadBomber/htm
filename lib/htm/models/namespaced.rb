# frozen_string_literal: true

require_relative '../namespace'

class HTM
  module Models
    # A model whose rows belong to a namespace
    #
    # Every dataset of the model, `with_deleted`, `deleted` and `unfiltered`
    # included, is limited to the current namespace. The condition is
    # evaluated when the SQL is made, so one dataset can serve every
    # namespace. {HTM::Namespace::ScopedDataset#in_namespace} fixes it to one.
    #
    # A loaded object keeps to the namespace it came from, whatever the
    # current one is: its own methods read and write there.
    module Namespaced
      # What a model that includes Namespaced gains
      module ClassMethods
        attr_reader :namespace_condition

        # Limit the model to the current namespace
        #
        # @yieldparam scope [HTM::Namespace::Scope]
        # @yieldreturn [Object] a Sequel condition; without a block, on the model's namespace column
        # @return [void]
        def keep_to_namespace(&condition)
          column = Sequel[table_name][:namespace]
          condition ||= ->(scope) { scope.condition(column) }
          @namespace_condition = Sequel.delay { |dataset| condition.call(dataset.opts[:htm_namespace] || HTM::Namespace.current) }
          dataset_module HTM::Namespace::ScopedDataset
          set_dataset(dataset.where(@namespace_condition))
        end

        # Run methods of a loaded object in the object's namespace. A dataset
        # they return stays fixed to it.
        #
        # @param names [Array<Symbol>]
        # @return [void]
        def in_own_namespace(*names) = HTM::Namespace::Bound.wrap(self, names, entry: :own)
      end

      def self.included(model) = model.extend(ClassMethods)

      def before_validation
        self.namespace ||= HTM::Namespace.home
        super
      end

      # For a save that skips validation
      def before_create
        self.namespace ||= HTM::Namespace.home
        super
      end

      # The dataset of this row, in its own namespace
      def this
        name = values[:namespace]
        name ? super.in_namespace(name) : super
      end

      # @return [Object] what the block returns, a dataset fixed to the namespace
      def own_namespace(&) = HTM::Namespace.own(values[:namespace]) { HTM::Namespace::Bound.fixed(yield) }

      private

      # Sequel's hooks for association datasets and association loading
      def _dataset(...) = own_namespace { super }

      def load_associated_objects(...) = own_namespace { super }
    end
  end
end
