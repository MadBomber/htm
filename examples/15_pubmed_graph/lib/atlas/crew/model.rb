# frozen_string_literal: true

require 'net/http'
require 'robot_lab'

module Atlas
  module Crew
    # Makes the robots, all on one model
    class Model
      NAME     = ENV['ATLAS_MODEL'] || 'qwen4-35b-a3b-mlx'
      PROVIDER = (ENV['ATLAS_PROVIDER'] || 'lms').to_sym

      # Qwen thinks before it speaks, 500 to 2,000 tokens of it, and LM Studio
      # has no switch that this model obeys. An empty thought put in its mouth
      # does it: a tool call then takes three seconds and not eight.
      SILENCE = { role: 'assistant', content: "<think>\n\n</think>\n\n" }.freeze

      # Nobody answers, or something else than a model does
      class Unreachable < StandardError; end

      attr_reader :name

      def initialize(name: NAME, provider: PROVIDER)
        @name     = name
        @provider = provider
        # How many robots may ask the model at once
        @turns    = Thread::SizedQueue.new((ENV['ATLAS_PARALLEL'] || 1).to_i.clamp(1, 4))
      end

      # @param name [String] who it is; the run log and the page call it that
      # @param prompt [String] its instructions
      # @param tools [Array<RobotLab::Tool>]
      # @param thinks [Boolean] whether it may think first: slower, and it notices more
      # @return [RobotLab::Robot]
      def robot(name:, prompt:, tools: [], rounds: 4, max_tokens: 700, temperature: 0.2, thinks: false)
        HTM.config.configure_ruby_llm(@provider)
        RubyLLM.logger.level = Logger::WARN # else it prints every request
        robot = RobotLab.build(name:, system_prompt: prompt, provider: @provider, model: @name, local_tools: tools,
                               max_tool_rounds: rounds, max_tokens:, temperature:)
        robot.chat.before_request do |payload|
          payload[:messages] << SILENCE if @name.match?(/qwen/i) && !thinks
          # A robot with tools has nothing to say otherwise
          payload[:tool_choice] = 'required' if tools.any?
        end
        robot
      end

      # Waits until the model is free for one more robot
      def turn
        @turns.push(true)
        begin
          yield
        ensure
          @turns.pop
        end
      end

      # @return [void]
      # @raise [Unreachable] with what to do about it
      def check!
        return unless @provider == :lms

        uri      = URI("#{HTM.config.lms_url.delete_suffix('/').delete_suffix('/v1')}/v1/models")
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: 2, read_timeout: 5) { it.get(uri.path) }
        models   = JSON.parse(response.body)['data'].to_a.map { it['id'] }
        raise Unreachable, "LM Studio does not have the model #{@name}. Download it there, or name another one in ATLAS_MODEL." unless models.include?(@name)
      rescue SystemCallError, Timeout::Error, SocketError, JSON::ParserError
        raise Unreachable, "LM Studio does not answer at #{HTM.config.lms_url}. Start it (lms server start), load #{@name}, then ask again."
      end
    end
  end
end
