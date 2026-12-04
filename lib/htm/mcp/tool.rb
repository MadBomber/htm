# frozen_string_literal: true

require 'fast_mcp'
require_relative 'tool_support'

class HTM
  module MCP
    # Base class for HTM's MCP tools.
    #
    # FastMcp names a tool after its class (HTM::MCP::SetRobotTool becomes
    # HTMMCPSetRobotTool); HTM's tools are named in snake_case without the
    # Tool suffix instead (set_robot, recall, group_remember, ...).
    class Tool < FastMcp::Tool
      include ToolSupport

      class << self
        # Names each tool after its class; a tool can still call tool_name
        # with a name of its own in its body
        def inherited(tool)
          super
          class_name = tool.name
          tool.tool_name(snake_name(class_name)) if class_name
        end

        # Marks the tool as only reading memory
        def read_only! = annotations(read_only_hint: true, destructive_hint: false)

        # Marks the tool as one that can remove data
        def destructive! = annotations(read_only_hint: false, destructive_hint: true)

        private

        # HTM::MCP::SetRobotTool => set_robot
        def snake_name(class_name)
          class_name.split('::').last.delete_suffix('Tool').gsub(/(?<=[a-z\d])(?=[A-Z])/, '_').downcase
        end
      end
    end
  end
end
