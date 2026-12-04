# frozen_string_literal: true

# HTM working memory commands: htm wm SUBCOMMAND
#
#   htm wm list --robot coder
#   htm wm context --strategy recent > context.txt
#   htm wm clear

require_relative "group"
require_relative "memory_command"

class HTM
  class CLI < Thor
    # The working memory commands (htm wm SUBCOMMAND): a robot's active
    # context, as it built up over earlier runs and MCP sessions
    class WorkingMemory < Thor
      include Group
      include MemoryCommand

      namespace :wm

      desc "list", "List the robot's working memory, most recently remembered first"
      memory_options
      full_option
      def list = memory_console(:WorkingMemory, &:list)

      desc "context", "Print the working memory as one context string for an LLM prompt"
      memory_options
      option :strategy, aliases: "-s", default: "balanced", enum: %w[balanced recent frequent],
                        desc: "Order: balanced (frequency x recency), recent or frequent"
      option :max_tokens, type: :numeric, desc: "Token budget (default: the working memory size)"
      def context
        memory_console(:WorkingMemory) { it.context(strategy: options[:strategy], max_tokens: options[:max_tokens]&.to_i) }
      end

      desc "clear", "Clear the robot's working memory (the memories stay in long-term memory)"
      memory_options
      def clear = memory_console(:WorkingMemory, &:clear)
    end
  end
end
