# frozen_string_literal: true

require_relative '../namespace'

class HTM
  module Models
    # A model whose rows belong to a namespace
    #
    # Every dataset of the model, `with_deleted`, `deleted` and `unfiltered`
    # included, is limited to the current namespace. The condition is
    # evaluated when the SQL is made, so one dataset can serve every
    # namespace. {DatasetMethods#in_namespace} fixes it to one.
    #
    # A loaded object keeps to the namespace it came from, whatever the
    # current one is: its own methods read and write there.
    module Namespaced
      module DatasetMethods
        # Sequel's unfiltered, still limited to the namespace
        def unfiltered = super.where(model.namespace_condition)

        # @param name [String]
        # @return [Sequel::Dataset] the dataset, fixed to one namespace
        def in_namespace(name) = in_scope(HTM::Namespace::Scope.new(home: name))

        # @param scope [HTM::Namespace::Scope]
        # @return [Sequel::Dataset] the dataset, fixed to what the scope reads
        def in_scope(scope) = clone(htm_namespace: scope)

        # @return [Sequel::Dataset] the dataset without the boundary, for upkeep of the whole table
        def across_namespaces = in_scope(HTM::Namespace::Scope.new(home: '', reads: HTM::Namespace::ALL))
      end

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
          dataset_module DatasetMethods
          set_dataset(dataset.where(@namespace_condition))
        end

        # Run methods of a loaded object in the object's namespace. A dataset
        # they return stays fixed to it.
        #
        # @param names [Array<Symbol>]
        # @return [void]
        def in_own_namespace(*names)
          prepend(Module.new do
            names.each do |name|
              define_method(name) { |*args, **options, &block| own_namespace { super(*args, **options, &block) } }
            end
          end)
        end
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
      def own_namespace
        name = values[:namespace] or return yield

        result = HTM::Namespace.with(name) { yield }
        result.respond_to?(:in_namespace) ? result.in_namespace(name) : result
      end

      private

      # Sequel's hooks for association datasets and association loading
      def _dataset(...) = own_namespace { super }

      def load_associated_objects(...) = own_namespace { super }
    end
  end
end
