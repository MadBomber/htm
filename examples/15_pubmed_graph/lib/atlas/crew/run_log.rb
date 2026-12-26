# frozen_string_literal: true

require 'robot_lab'
require 'robot_lab/audit'

module Atlas
  module Crew
    # robot_lab-audit's log of every run, robot and tool call, in tmp/audit.db
    module RunLog
      PATH = File.join(ROOT, 'tmp', 'audit.db')

      # The log knows a run by a value of the current thread. The librarians
      # work in threads of their own, so each task is told.
      class Thread < RobotLab::Hook
        self.namespace = :atlas_run

        class << self
          def before_network_run(context) = context.memory.set(:run_id, ::Thread.current[:robot_lab_audit_run_id])

          def around_task(context)
            ::Thread.current[:robot_lab_audit_run_id] = context.memory.get(:run_id)
            yield
          end
        end
      end

      @guard = Mutex.new

      module_function

      # Only this network's robots are logged, not those of the rest of the Atlas
      #
      # @param network [RobotLab::Network]
      def listen(network)
        network.on(RobotLab::Web::StreamHook)
        return if ENV['ATLAS_ENV'] == 'test' && RobotLab::Audit::Hook.event_log.nil? # a test that wants a log sets one

        log
        network.on(RobotLab::Audit::Hook)
        network.on(Thread)
      end

      # @return [RobotLab::Audit::EventLog]
      def log = @guard.synchronize { RobotLab::Audit::Hook.event_log ||= RobotLab::Audit::EventLog.new(db_path: PATH) }

      # @param log [RobotLab::Audit::EventLog]
      # @param pages [Array<Hash>] see Pages#list; they know the tokens, and what became of the run
      # @return [Array<Hash>] run_id:, page: id or nil, question:, state:, error:, started_at:, ms:,
      #   robots: [{ name:, ms:, tokens_in:, tokens_out:, error: }], tools: [{ robot:, name:, arguments:, result:, ms:, error: }]; the newest first
      def runs(limit: 50, log: self.log, pages: [])
        by_run = pages.to_h { [it[:run_id], it] }
        log.network_runs(limit:).map do |run|
          page = by_run[run[:run_id]]
          robots, tools = log.events_for(run[:run_id]).partition { it[:event_type] == 'robot_run' }
          { run_id: run[:run_id], page: page&.dig(:id), question: parse(run[:input]), state: page&.dig(:state), error: run[:error_message],
            started_at: run[:started_at], ms: run[:duration_ms]&.round, robots: robots.map { robot(it, page) }, tools: tools.map { tool(it) } }
        end
      end

      def robot(event, page)
        spent = page&.dig(:crew).to_a.find { it[:robot].to_s == event[:robot_name] } || {}
        { name: event[:robot_name], ms: event[:duration_ms]&.round, tokens_in: spent[:tokens_in], tokens_out: spent[:tokens_out], error: event[:error_message] }
      end

      def tool(event)
        result = parse(event[:output]).to_s
        # A result that ended the turn is logged as the object it came in
        result = result[/\A#<data RubyLLM::Tool::Halt content=(".*")>\z/m, 1]&.then { parse(it.gsub('\#', '#')) } || result
        { robot: event[:robot_name], name: event[:tool_name], arguments: parse(event[:input]), result: Text.shorten(result.lines.first.to_s.strip, 200),
          ms: event[:duration_ms]&.round, error: event[:error_message] }
      end

      # @return [Object] what the log wrote as JSON; what is not JSON as it is
      def parse(text)
        text && JSON.parse(text)
      rescue JSON::ParserError
        text
      end
    end
  end
end
