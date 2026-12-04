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
        # The tool's MCP name; derived from the class name unless one is given
        def tool_name(name = nil)
          return super if name

          @name || super(default_tool_name)
        end

        # Marks the tool as only reading memory
        def read_only! = annotations(read_only_hint: true, destructive_hint: false)

        # Marks the tool as one that can remove data
        def destructive! = annotations(read_only_hint: false, destructive_hint: true)

        private

        # SetRobotTool => set_robot
        def default_tool_name
          name.split('::').last.delete_suffix('Tool').gsub(/(?<=[a-z\d])(?=[A-Z])/, '_').downcase
        end
      end
    end
  end
end
