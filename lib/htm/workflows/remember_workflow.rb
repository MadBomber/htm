# frozen_string_literal: true

require 'simple_flow'
require_relative '../namespace'

class HTM
  module Workflows
    # RememberWorkflow orchestrates the parallel processing of node enrichment
    #
    # Uses simple_flow to manage the dependency graph and parallel execution
    # of embedding generation, tag extraction, and proposition extraction.
    #
    # The workflow structure:
    #   save_node (no deps) -> embedding, tags, propositions (parallel)
    #
    # @example Basic usage with fiber concurrency
    #   workflow = HTM::Workflows::RememberWorkflow.new(htm_instance)
    #   node_id = workflow.call(content: "PostgreSQL is great", tags: ["database"])
    #
    # @example With inline execution (for testing)
    #   workflow = HTM::Workflows::RememberWorkflow.new(htm_instance, concurrency: :threads)
    #   node_id = workflow.call(content: "Test content")
    #
    class RememberWorkflow
      # What the steps after save_node know about the node being remembered
      NodeState = Data.define(:htm, :node_id, :is_new, :token_count, :robot_node,
                              :content, :tags, :metadata, :status, :robot_id)

      # A remembered node and the enrichment steps it goes through
      class NodeState
        CONTEXT_KEYS = %i[node_id is_new token_count robot_node].freeze

        # @param result [SimpleFlow::Result] a result past the save_node step
        # @return [NodeState]
        def self.from(result)
          value = result.value
          node_id, is_new, token_count, robot_node = result.context.values_at(*CONTEXT_KEYS)
          new(htm: value[:htm], node_id:, is_new:, token_count:, robot_node:,
              content: value[:content], tags: value[:tags] || [], metadata: value[:metadata] || {},
              status: value[:status] || 'asserted', robot_id: value[:robot_id])
        end

        # Generate the embedding of a new node
        def generate_embedding
          perform(HTM::Jobs::GenerateEmbeddingJob, 'Embedding generation', node_id:) if is_new
        end

        # Link the manual tags, then extract tags for a new node; an existing
        # node only gets the manual tags
        def generate_tags
          return add_tags_to_existing_node unless is_new

          HTM::Models::NodeTag.link_names(node_id:, names: tags)
          perform(HTM::Jobs::GenerateTagsJob, 'Tag generation', node_id:)
        end

        # Extract propositions from a new node (a file chunk included), when enabled
        def generate_propositions
          return unless is_new && HTM.config.extract_propositions

          perform(HTM::Jobs::GeneratePropositionsJob, 'Proposition extraction', node_id:, robot_id:)
        end

        # Find the entities a new node (a file chunk included) mentions, when enabled
        def generate_entities
          return unless is_new && HTM.config.extract_entities

          perform(HTM::Jobs::GenerateEntitiesJob, 'Entity extraction', node_id:)
        end

        # Put the node in working memory (evicting if needed) and record activity
        def finalize
          working_memory = htm.working_memory
          evict_to_fit(working_memory)
          working_memory.add(node_id, content, token_count:, access_count: 0)
          robot_node.update(working_memory: true)
          htm.long_term_memory.update_robot_activity(robot_id)
          HTM.logger.info "RememberWorkflow: Node #{node_id} finalized"
        end

        private

        def add_tags_to_existing_node
          HTM::Models::Node[node_id].add_tags(tags) if tags.any?
        end

        def evict_to_fit(working_memory)
          return if working_memory.has_space?(token_count)

          evicted_keys = working_memory.evict_to_make_space(token_count).map { it[:key] }
          htm.long_term_memory.mark_evicted(robot_id:, node_ids: evicted_keys) if evicted_keys.any?
        end

        # Run a job now, logging (not raising) its failure
        def perform(job_class, label, **params)
          job_class.perform(**params)
        rescue StandardError => e
          HTM.logger.error "RememberWorkflow: #{label} failed: #{e.message}"
        ensure
          HTM::QueryCache.expire_searches
        end
      end

      attr_reader :htm, :pipeline

      # A step that runs +action+ on the node's state and passes the value on unchanged
      #
      # @yieldparam state [NodeState]
      # @return [Proc]
      def self.passthrough(&action)
        lambda do |result|
          action.call(NodeState.from(result))
          result.continue(result.value)
        end
      end

      # A step that saves the node, recording what +store+ returns in the context
      #
      # @param store [#call] takes the workflow input as keywords and returns
      #   a Hash of context key => value
      # @return [Proc]
      def self.saving_step(store)
        lambda do |result|
          data = result.value
          with_context(result, store.call(**data)).continue(data)
        end
      end

      # @param result [SimpleFlow::Result]
      # @param values [Hash] context key => value
      # @return [SimpleFlow::Result] result with every value added to its context
      def self.with_context(result, values)
        values.reduce(result) { |acc, (key, value)| acc.with_context(key, value) }
      end

      # The workflow's steps
      #
      # @param store [#call] saves the node (see saving_step)
      # @return [Hash{Symbol => Array}] step name => [callable, dependencies]
      def self.pipeline_steps(store)
        {
          save_node: [saving_step(store), :none],
          generate_embedding: [passthrough(&:generate_embedding), [:save_node]],
          generate_tags: [passthrough(&:generate_tags), [:save_node]],
          generate_propositions: [passthrough(&:generate_propositions), [:save_node]],
          generate_entities: [passthrough(&:generate_entities), [:save_node]],
          finalize: [passthrough(&:finalize), %i[generate_embedding generate_tags generate_propositions generate_entities]]
        }
      end

      # Initialize the remember workflow
      #
      # @param htm [HTM] HTM instance for the robot
      # @param concurrency [Symbol] Concurrency model (:auto, :threads, :async)
      #
      def initialize(htm, concurrency: :auto)
        @htm = htm
        @concurrency = concurrency
        @pipeline = build_pipeline
      end

      # Execute the remember workflow
      #
      # @param content [String] Content to remember
      # @param tags [Array<String>] Manual tags to assign
      # @param metadata [Hash] Metadata for the node
      # @param status [String, Symbol] epistemic status of a new node (HTM::Epistemics::STATUSES)
      # @return [Integer] Node ID of the created memory
      # @raise [HTM::RejectedError] in write_gate.mode strict, before any step runs
      #
      def call(content:, tags: [], metadata: {}, status: 'asserted')
        metadata = HTM::WriteGate.stamped(metadata, HTM::WriteGate.screen(content))
        initial_data = { content:, tags:, metadata:, status: HTM::Epistemics.status!(status), robot_id: @htm.robot_id,
                         htm: @htm }

        result = @pipeline.call_parallel(SimpleFlow::Result.new(initial_data))
        return result.context[:node_id] if result.continue?

        errors = result.errors
        HTM.logger.error "RememberWorkflow failed: #{errors.inspect}"
        raise HTM::Error, "Remember workflow failed: #{errors.values.flatten.join(', ')}"
      end

      # Get visualization of the workflow as Mermaid diagram
      #
      # @return [String] Mermaid diagram source
      #
      def to_mermaid
        @pipeline.visualize_mermaid
      end

      # Get execution plan
      #
      # @return [String] Execution plan description
      #
      def execution_plan
        @pipeline.execution_plan
      end

      # Every step runs in the namespace of the HTM instance
      HTM::Namespace::Bound.wrap(self, %i[call])

      # @return [String]
      def namespace = @htm.namespace

      private

      def build_pipeline
        pipeline = SimpleFlow::Pipeline.new(concurrency: @concurrency)
        self.class.pipeline_steps(method(:store)).each do |name, (callable, depends_on)|
          pipeline.step(name, callable, depends_on:)
        end
        pipeline
      end

      # Save the content as a node
      #
      # @return [Hash] context for later steps: :node_id, :is_new, :token_count, :robot_node
      #
      def store(content:, robot_id:, metadata:, status:, **)
        token_count = HTM.count_tokens(content)
        saved = @htm.long_term_memory.add(content:, token_count:, robot_id:, embedding: nil, metadata:,
                                          epistemic_status: status, session_id: @htm.session)
        node_id, is_new, robot_node = saved.values_at(:node_id, :is_new, :robot_node)
        HTM.logger.info "RememberWorkflow: Node #{node_id} saved (new: #{is_new})"
        { node_id:, is_new:, token_count:, robot_node: }
      end
    end
  end
end
