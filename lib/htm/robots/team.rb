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
    # that #needs_robot? asks.
    class Team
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
        @settings      = settings
        @robot_factory = robot_factory
        @decisions     = []
      end

      def slug = self.class::SLUG

      # The instructions every robot of this team starts from
      def system_prompt = self.class::SYSTEM_PROMPT

      # The HTM instance this team acts as, named after the team
      def htm
        @htm ||= HTM.new(robot_name: "htm-robots:#{slug}")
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

      def handle(candidate)
        @robot_factory.call(self).run(brief(candidate), tools: :inherit) if needs_robot?(candidate)
        mark_reviewed(candidate)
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

      # Stamps nodes as reviewed by this team without changing updated_at
      def mark_nodes_reviewed(node_ids)
        stamp = Time.now.utc.iso8601(6)
        Array(node_ids).each do |id|
          HTM.db[:nodes].where(id: id).update(
            metadata: Sequel.lit(
              "jsonb_set(COALESCE(metadata, '{}'::jsonb), '{robot_review}', " \
              "COALESCE(metadata->'robot_review', '{}'::jsonb) || jsonb_build_object(?::text, ?::text))",
              slug, stamp
            )
          )
        end
      end

      # SQL condition: the node has not been reviewed by this team since it last changed
      def unreviewed_sql(table = 'n')
        Sequel.lit(
          "(#{table}.metadata->'robot_review'->>? IS NULL OR " \
          "(#{table}.metadata->'robot_review'->>?)::timestamptz < #{table}.updated_at)",
          slug, slug
        )
      end

      def node_lines(ids)
        HTM::Models::Node.where(id: ids).order(:id).all.map do |node|
          "- id #{node.id} (#{knowledge_label(node)}, #{time_label(node)}, used #{node.access_count}x, " \
            "tags: #{node.tag_names.sort.join(', ')})\n  #{node.content.to_s.strip.gsub(/\s+/, ' ')[0, 800]}"
        end.join("\n")
      end

      # How the node is known: "stated", "inferred, confidence 0.60", ...
      def knowledge_label(node)
        word = HTM::Epistemics::WORDS.fetch(node.epistemic_status)
        node.confidence ? format('%<word>s, confidence %<confidence>.2f', word:, confidence: node.confidence) : word
      end

      # When the node's event happened and, when different, when it was recorded
      def time_label(node)
        day       = ->(time) { time&.strftime('%Y-%m-%d') }
        occurred  = day.call(node.occurred_at)
        recorded  = day.call(node.created_at)
        until_day = day.call(node.occurred_until)
        occurred = "#{occurred}..#{until_day}" if until_day && until_day != occurred
        occurred == recorded ? "occurred #{occurred}" : "occurred #{occurred}, recorded #{recorded}"
      end
    end
  end
end
