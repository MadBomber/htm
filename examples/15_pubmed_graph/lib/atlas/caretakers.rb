# frozen_string_literal: true

require_relative 'caretakers_words'
require_relative 'caretakers_bounds'
require_relative 'caretakers_rehearsal'
require_relative 'caretakers_queue'
require_relative 'caretakers_cases'
require_relative 'caretakers_proposals'

module Atlas
  # HTM's six robot teams, which look after the memory, seen one case at a
  # time. By themselves they act at once. Here a robot is asked and answers
  # with a proposal (Rehearsal); a person applies it or not (Proposals).
  module Caretakers
    # Said to the robot on top of its team's instructions: someone reads along
    EXPLAIN = 'Before you call the tool, write one or two plain sentences for the person who reads along: what you decide, and why. ' \
              'Name the things themselves, not their ids.'

    class << self
      # @return [Hash] as the teams have it, with the model the Atlas uses
      def settings
        @settings ||= HTM::Robots.settings.merge(provider: :lms, model: ENV['ATLAS_MODEL'] || 'qwen4-35b-a3b-mlx')
      end

      def queue = @queue ||= Queue.new(HTM::Robots.team_classes.transform_values { it.new(settings:) })
      def proposals = @proposals ||= Proposals.new(queue:, settings:)

      # One page of a team's cases. What is gone meanwhile leaves the list, so that the next page starts in the right place.
      #
      # @return [Array<Hash>] see Cases#show, and proposal: the id of an open one
      def cases(slug, offset, limit, dataset)
        loop do
          pairs = queue.page(slug, offset, limit)
          shown = Cases.new(dataset).show(slug, pairs)
          gone  = pairs.map(&:first) - shown.map { it[:key] }
          return shown.map { it.merge(proposal: proposals.open_ids[it[:key]]) } if gone.empty?

          queue.drop(slug) { |key, _kase| gone.include?(key) }
        end
      end

      # The team's own tools, which only rehearse
      def tools(team) = [*team.tool_classes, HTM::Robots::Tools::Pass].map { it.new(team).extend(Rehearsal::Tool) }

      # Forgets all that was found and proposed; for tests
      def reset! = @queue = @proposals = @settings = nil

      # The robot for one case, as HTM::Robots::Team builds it, except that its
      # tools rehearse and that it is told to say why
      #
      # @param team [HTM::Robots::Team]
      # @yieldparam name [Symbol] :text, :thought, :tool or :answer
      # @yieldparam payload [Object]
      # @return [RobotLab::Robot]
      def robot(team, settings: self.settings, &tell)
        HTM.config.configure_ruby_llm(settings[:provider])
        RobotLab.build(name: "htm_#{team.slug}", system_prompt: "#{team.system_prompt}\n\n#{HTM::Robots::Team::DECIDE}\n\n#{EXPLAIN}",
                       provider: settings[:provider], model: settings[:model], local_tools: tools(team), max_tool_rounds: 4,
                       on_content: ->(chunk) { tell_chunk(chunk, &tell) },
                       on_tool_call: ->(call) { tell.call(:tool, { name: call.name, arguments: call.arguments }) },
                       on_tool_result: ->(result) { tell_result(result, &tell) })
      end

      private

      def tell_chunk(chunk)
        thought = chunk.thinking.respond_to?(:text) ? chunk.thinking.text : nil
        yield :thought, { text: thought } unless thought.to_s.empty?
        yield :text, { text: chunk.content } if chunk.content.is_a?(String) && !chunk.content.empty?
      end

      # Only a refusal: what was decided comes as the proposal
      def tell_result(result)
        content = result.respond_to?(:content) ? result.content : result
        refused = content.is_a?(Hash) ? content[:error] : content.to_s[/"?error"?\s*(?:=>|:)\s*"(.+)"/, 1]
        yield :refused, { error: refused } if refused
      end
    end
  end
end
