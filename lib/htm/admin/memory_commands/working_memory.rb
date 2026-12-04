# frozen_string_literal: true

class HTM
  module Admin
    module MemoryCommands
      # Commands on a robot's working memory: list it, assemble it into an
      # LLM context, clear it. The memory is reloaded from the database, so
      # it is the context the robot built up in earlier runs.
      #
      # @example
      #   HTM::Admin::MemoryCommands::WorkingMemory.new(robot: "coder").context(strategy: "recent")
      #
      class WorkingMemory < Base
        STRATEGIES = %w[recent frequent balanced].freeze

        # The robot's working memory entries, most recently remembered first
        #
        # @return [Hash] { robot_name:, count:, working_memory: }
        #
        def list
          robot_id = memory.robot_id
          entries  = NodeView.working_memory_entries(HTM::Models::Robot[robot_id])
          count   = entries.length
          name    = memory.robot_name
          report({ robot_name: name, count:, working_memory: entries }) do
            out.puts "Working memory of #{name}: #{MemoryCommands.plural(count, 'node')}"
            print_entries(entries, '')
          end
        end

        # The working memory as one context string for an LLM prompt; text
        # output is the context alone, ready to pipe
        #
        # @param strategy [String] recent, frequent or balanced
        # @param max_tokens [Integer, nil] token budget (the working memory size when nil)
        # @return [Hash] { robot_name:, strategy:, node_count:, token_count:, context: }
        # @raise [ArgumentError] for an unknown strategy
        #
        def context(strategy: 'balanced', max_tokens: nil)
          raise ArgumentError, "strategy must be one of: #{STRATEGIES.join(', ')}" unless STRATEGIES.include?(strategy)

          working_memory = restored
          text = working_memory.assemble_context(**{ strategy: strategy.to_sym, max_tokens: }.compact)
          data = { robot_name: memory.robot_name, strategy:, node_count: working_memory.node_count,
                   token_count: HTM.count_tokens(text), context: text }
          report(data) { out.puts text }
        end

        # Clear the robot's working memory; the memories stay in long-term memory
        #
        # @return [Hash] { robot_name:, cleared: }
        #
        def clear
          cleared = memory.clear_working_memory
          name    = memory.robot_name
          report({ robot_name: name, cleared: }) do
            out.puts "Cleared #{MemoryCommands.plural(cleared, 'node')} from #{name}'s working memory."
          end
        end

        private

        def restored
          working_memory = memory.working_memory
          working_memory.restore(memory.robot_id)
          working_memory
        end
      end
    end
  end
end
