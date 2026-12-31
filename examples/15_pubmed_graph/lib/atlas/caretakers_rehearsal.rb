# frozen_string_literal: true

module Atlas
  module Caretakers
    # Lets a real team robot decide a case without changing anything.
    #
    # The robot has its team's own prompt, brief and tools. A tool does
    # everything as always, but inside a transaction that is rolled back at
    # once. So a merge HTM would refuse is refused here too, with the same
    # words for the robot to think again, and the numbers in the result
    # are real. The transaction is opened where the tool acts and not around
    # the whole run, for two reasons: a transaction belongs to one thread and
    # robot_lab decides on which one a tool runs; and nothing stays locked
    # while the model thinks.
    #
    # Jobs wait for a commit that never comes. The one action that starts jobs
    # by itself, writing a digest, is only checked (see .rehearse).
    module Rehearsal
      # What the robot decided. tool and arguments repeat it exactly.
      Decision = Data.define(:action, :tool, :arguments, :result)

      module_function

      # Runs the block and undoes what it did to the database
      #
      # @return [Object] the block's value
      def undone
        value = nil
        HTM.db.transaction(rollback: :always, savepoint: true) { value = yield }
        value
      end

      # @param action [Symbol] what the tool is about to do
      # @param arguments [Hash] what the robot called it with
      # @yield the tool's real work
      # @return [Hash] its result, as if it had been done
      # @raise [ArgumentError] when HTM refuses it
      def rehearse(action, arguments, &)
        action == :archive_nodes ? check_digest(**arguments) : undone(&)
      end

      # What Actions.archive_nodes checks before it writes. Writing would
      # start the digest's embedding and tags on other threads at once.
      def check_digest(node_ids:, summary:, confidence: nil)
        nodes = HTM::Robots::Tools.ids(node_ids).map { HTM::Robots::Actions.active_node!(it) }
        HTM::Robots::Actions.validate_archive!(nodes, summary)
        HTM::Robots::Actions.confidence!(confidence)
        { digest: nil, archived: nodes.map(&:id) }
      end

      # Without a new wording that is none: robots repeat the kept memory's text,
      # or send an empty one, when they mean "leave it as it is"
      #
      # @param arguments [Hash] of any tool
      # @return [Hash]
      def tidy(arguments)
        keep, wording = arguments.values_at(:keep_id, :content)
        return arguments unless keep && wording.is_a?(String)

        text = wording.strip
        text.empty? || text == HTM::Models::Node.where(id: keep.to_i).get(:content)&.strip ? arguments.except(:content) : arguments
      end

      # Goes on each of the robot's tools
      module Tool
        def call(tool_call: nil, **arguments)
          @arguments = Rehearsal.tidy(arguments.transform_keys(&:to_sym))
          super(tool_call:, **@arguments)
        end

        private

        def decide(action)
          super do
            Bounds.check!(team.slug, team.kase, action, @arguments)
            Rehearsal.rehearse(action, @arguments) { yield }
                     .tap { team.decided(Decision.new(action:, tool: name, arguments: @arguments, result: it)) }
          end
        end
      end

      # Goes on a team: it looks at one case, and leaves no mark on it
      module Team
        # @return [Decision, nil]
        attr_reader :decision

        # @return [Hash] the case the robot was asked about
        attr_reader :kase

        # @param kase [Hash] as #pending returned it
        # @return [Decision, nil] nil when the robot decided nothing
        def rehearse(kase)
          @kase = kase
          handle(kase)
          decision
        end

        # Called by the tools
        def decided(decision) = @decision = decision

        private

        def mark_reviewed(_kase) = nil

        # HTM logs a failed robot and tries again later. Here someone is waiting for it.
        def ask_robot(kase)
          @robot_factory.call(self).run(brief(kase), tools: :inherit)
          false
        end

        # Two entities whose names say it all are merged without a robot
        def settle(kase)
          Rehearsal.undone { super }
          made = decisions.last or return
          result = made[:result]
          decided(Decision.new(action: made[:decision], tool: made[:decision].to_s, result:,
                               arguments: { from_id: result[:merged], into_id: result[:into] }))
        end
      end

      # Goes on a team that does what was decided
      module Doing
        # @param kase [Hash]
        # @param decision [Decision]
        # @return [Hash] the action's result
        # @raise [ArgumentError] when HTM refuses it, or when it is about something else than the case
        def carry_out(kase, decision)
          Bounds.check!(slug, kase, decision.action, decision.arguments)
          @current_case = kase
          result = tool(decision.action).execute(**decision.arguments)
          raise ArgumentError, result[:error] if result.is_a?(Hash) && result[:error]

          decisions.last[:result]
        ensure
          @current_case = nil
        end

        private

        def tool(action)
          made = [*tool_classes, HTM::Robots::Tools::Pass].find { it.name.split('::').last.gsub(/(?<!\A)[A-Z]/) { "_#{it}" }.downcase == action.to_s }
          made&.new(self) || raise(ArgumentError, "#{slug} has no tool for #{action}")
        end
      end
    end
  end
end
