# frozen_string_literal: true

class HTM
  module Robots
    # A team watches one kind of problem in memory.
    #
    # The cheap part is SQL: #pending finds cases that may need attention.
    # Cases that clearly need nothing are cleared without an LLM call
    # (#needs_robot?); the rest go to a fresh robot with the team's tools,
    # which decides and acts. Each case is marked reviewed afterwards
    # (#mark_reviewed) so the team moves on, and it comes back only when
    # the memory involved changes.
    #
    # Subclasses define SLUG, SYSTEM_PROMPT, #tool_classes, #pending,
    # #brief and #mark_reviewed, and may override the private #robot_case?
    # that #needs_robot? asks and the private #settle that handles a case
    # no robot is needed for.
    class Team
      include NodeReviews

      DECIDE = <<~TEXT.strip
        You maintain a long-term memory store that other AI robots rely on.
        Decide this one case and act on it by calling exactly one tool.
        If nothing should change, call the pass tool. Do not ask questions.
      TEXT

      attr_reader :decisions

      # @param htm [HTM, nil] Instance the team writes through (digest nodes); built on first use
      # @param settings [Hash] Team settings (see Robots.settings)
      # @param robot_factory [#call, nil] Builds the robot for one case; a test seam
      def initialize(htm: nil, settings: Robots.settings, robot_factory: method(:build_robot))
        @htm           = htm
        @settings      = { **settings, namespace: htm&.namespace || HTM::Namespace.home }
        @robot_factory = robot_factory
        @decisions     = []
      end

      # The namespace the team works in: its HTM instance's, else the one it was made in
      # @return [String]
      def namespace = @settings[:namespace]

      def slug = self.class::SLUG

      # The instructions every robot of this team starts from
      def system_prompt = self.class::SYSTEM_PROMPT

      # The HTM instance this team acts as, named after the team
      def htm
        @htm ||= HTM.new(robot_name: "htm-robots:#{slug}", namespace:)
      end

      # Handles up to +limit+ pending cases
      #
      # @return [Integer] cases handled (with or without a robot)
      def work_once(limit: @settings[:batch_size])
        pending(limit).each { handle(it) }.size
      end

      # Cases waiting for this team, without handling them
      def pending_count(limit: 1000)
        pending(limit).size
      end

      HTM::Namespace::Bound.wrap(self, %i[work_once pending_count])

      # Called by the tools: what the robot decided for the current case
      def record(decision, result)
        @decisions << { team: slug, decision: decision, result: result, at: Time.now }
        HTM.logger.info "Robots[#{slug}] #{decision}: #{result.inspect}"
      end

      # Whether a case goes to a robot; cases that clearly need nothing are
      # marked reviewed without an LLM call
      def needs_robot?(candidate) = robot_case?(candidate)

      # A setting from this team's section, or from another team's
      def setting(key, team: slug.to_sym)
        @settings.dig(team, key)
      end

      private

      # Every case needs a robot unless a team says otherwise
      def robot_case?(_candidate) = true

      # What a team does with a case it does not send to a robot: nothing,
      # unless a team can settle such a case itself
      def settle(_candidate) = nil

      def handle(candidate)
        if needs_robot?(candidate)
          return unless ask_robot(candidate)
        else
          settle(candidate)
        end
        mark_reviewed(candidate)
      end

      # Gives a case to a fresh robot. A robot that fails (an LLM error, too
      # many tool calls) is logged and the case is left unreviewed, so it
      # comes back next cycle; the rest of the batch goes on.
      #
      # @return [Boolean] whether the robot finished
      def ask_robot(candidate)
        @robot_factory.call(self).run(brief(candidate), tools: :inherit)
        true
      rescue RobotLab::InferenceError => e
        HTM.logger.error "Robots[#{slug}] case left for next cycle: #{e.class}: #{e.message}"
        false
      end

      # One robot per case, so no case sees another case's conversation
      def build_robot(team)
        provider = @settings[:provider]
        HTM.config.configure_ruby_llm(provider)
        RobotLab.build(
          name: "htm_#{slug}",
          system_prompt: "#{team.system_prompt}\n\n#{DECIDE}",
          provider:,
          model: @settings[:model],
          local_tools: team.tool_classes.map { it.new(team) } + [Tools::Pass.new(team)],
          max_tool_rounds: 4
        )
      end

      # The nodes with +ids+ as the robot reads them (see NodeBrief)
      def node_lines(ids) = NodeBrief.lines(ids)
    end
  end
end
