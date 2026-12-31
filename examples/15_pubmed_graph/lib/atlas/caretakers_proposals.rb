# frozen_string_literal: true

require 'securerandom'

module Atlas
  module Caretakers
    # What the robots proposed, and what was done with it. Kept in memory:
    # a proposal is as old as the look at the case it came from.
    class Proposals
      MEMORY_TEAMS = %w[consolidator contradiction_detector].freeze

      # state: open, applied, dismissed or undone. seen: the case's things as they were stored when the robot was asked.
      Proposal = Data.define(:id, :team, :key, :case, :seen, :sides, :decision, :words, :said, :model, :seconds, :state, :result, :at) do
        # As the page gets it
        def to_h
          { id:, team:, key:, sides:, said:, model:, seconds:, state:, at: at.iso8601, action: decision.action, arguments: decision.arguments, **words }
        end
      end

      # A robot is at work; one at a time, as there is one model
      Busy = Class.new(StandardError)
      # The page asks for something that is not there, or not any more
      Gone = Class.new(StandardError)

      # @param queue [Queue]
      # @param settings [Hash] see Caretakers.settings
      # @param robots [#call] builds the robot for a team and tells the block what it does; a test seam
      # @param dataset [#call]
      def initialize(queue:, settings:, robots: Caretakers.method(:robot), dataset: -> { Dataset.current })
        @queue    = queue
        @settings = settings
        @robots   = robots
        @dataset  = dataset
        @all      = {}
        @asking   = Mutex.new
        @guard    = Monitor.new
      end

      # @return [Array<Hash>] newest first
      def list(state) = @guard.synchronize { @all.values.select { it.state == state }.reverse.map(&:to_h) }

      # @return [Hash{String => String}] key of a case => id of its open proposal
      def open_ids = @guard.synchronize { @all.values.select { it.state == 'open' }.to_h { [it.key, it.id] } }

      # Asks the team's robot. Changes nothing (see Rehearsal).
      #
      # @param slug [String]
      # @param key [String] see Queue.key
      # @yieldparam name [Symbol] :case, then what Caretakers.robot tells
      # @yieldparam payload [Hash]
      # @return [Hash, nil] the proposal; nil when the robot decided nothing
      # @raise [Busy, Gone]
      def ask(slug, key, &tell)
        raise Busy, 'A robot is already thinking about a case. Wait until it has decided.' unless @asking.try_lock

        begin
          kase, sides, seen = fresh(slug, key)
          tell.call(:case, { key: })
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          said    = +''
          team    = watched_team(slug, said, tell)
          decided = team.rehearse(kase) or return
          words   = Words.describe(decided, sides)
          keep(slug, key, kase, sides, decided, seen:, words:, said: said.strip, asked: team.needs_robot?(kase),
                                                      seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(1))
        ensure
          @asking.unlock
        end
      end

      # Does what was proposed
      #
      # @return [Hash] the proposal, applied
      # @raise [Gone] when it is not open, or its things have changed since
      # @raise [ArgumentError] when HTM refuses it
      def apply(id)
        @guard.synchronize do
          proposal = open!(id)
          raise Gone, 'Something in this case has changed since the robot looked at it. Ask again.' unless Bounds.stored(proposal.team, proposal.case) == proposal.seen

          before = valid_until(proposal.decision)
          result = team(proposal.team, Rehearsal::Doing).carry_out(proposal.case, proposal.decision).merge(before)
          @queue.close(proposal.team, proposal.case)
          @queue.retire(*retired(proposal, result))
          @all[id] = proposal.with(state: 'applied', result:, at: Time.now)
          @all[id].to_h
        end
      end

      # Drops a proposal. The case stays on the list.
      def dismiss(id) = @guard.synchronize { (@all[id] = open!(id).with(state: 'dismissed')).to_h }

      # Takes back what was applied, where HTM can (Words: back)
      #
      # @return [Hash] the proposal
      # @raise [Gone, HTM::Error]
      def undo(id)
        @guard.synchronize do
          proposal = @all[id]
          raise Gone, 'There is nothing to undo.' unless proposal&.state == 'applied' && proposal.words[:back]

          take_back(proposal)
          (@all[id] = proposal.with(state: 'undone')).to_h
        end
      end

      private

      def open!(id) = @all[id]&.then { it if it.state == 'open' } || raise(Gone, 'This proposal is not open any more.')

      # The case and what it is about, as it is now
      def fresh(slug, key)
        kase = @queue.case(slug, key) or raise Gone, 'This case is not on the list any more. Look again.'
        seen  = Bounds.stored(slug, kase)
        shown = Cases.new(@dataset.call).show(slug, [[key, kase]]).first or raise Gone, 'One of the two is gone. Look again.'
        [kase, shown[:sides], seen]
      end

      # Retiring a memory ends its validity. What it was before goes back with .take_back
      def valid_until(decision)
        return {} unless decision.action == :supersede_node

        { valid_until: HTM.db[:nodes].where(id: decision.arguments[:stale_id].to_i).get(:valid_until) }
      end

      def watched_team(slug, said, tell)
        note  = lambda do |name, payload|
          said << payload[:text] if name == :text
          tell.call(name, payload)
        end
        team(slug, Rehearsal::Team, robot_factory: ->(team) { @robots.call(team, settings: @settings, &note) })
      end

      def team(slug, role, **) = HTM::Robots.team_class(slug).new(settings: @settings, **).extend(role)

      def keep(slug, key, kase, sides, decision, seen:, words:, said:, asked:, seconds:)
        proposal = Proposal.new(id: SecureRandom.hex(6), team: slug, key:, case: kase, seen:, sides:, decision:, words:,
                                said:, model: (@settings[:model] if asked), seconds:, state: 'open', result: nil, at: Time.now)
        @guard.synchronize do
          @all.reject! { |_id, old| old.key == key && old.state == 'open' }
          @all[proposal.id] = proposal
        end
        proposal.to_h
      end

      # What is gone after a change, and the teams that may have it on their list
      def retired(proposal, result)
        case proposal.decision.action
        when :merge_tags     then [['tag_curator'], [proposal.decision.arguments[:from]]]
        when :merge_entities then [['entity_curator'], [result[:merged]]]
        when :merge_nodes    then [MEMORY_TEAMS, result[:dropped]]
        when :supersede_node then [MEMORY_TEAMS, [result[:superseded]]]
        when :archive_nodes  then [MEMORY_TEAMS, result[:archived]]
        else [[], []]
        end
      end

      # Both or neither. The caches are cleared by whoever asked for it (see Memory.forget_recalls).
      def restore(superseded:, valid_until:)
        HTM.db.transaction do
          Memory.with { it.restore(superseded) }
          HTM.db[:nodes].where(id: superseded).update(valid_until:)
        end
      end

      # All or none
      def restore_all(ids) = HTM.db.transaction { Memory.with { |htm| ids.each { htm.restore(it) } } }

      def take_back(proposal)
        case proposal.decision.action
        when :merge_entities       then HTM::Models::Entity.first(id: proposal.result[:merged]).unmerge!
        when :supersede_node       then restore(**proposal.result.slice(:superseded, :valid_until))
        when :merge_nodes          then restore_all(proposal.result[:dropped])
        when :archive_nodes        then restore_all(proposal.result[:archived])
        when :remove_profile_entry then Memory.with { it.profile_restore(proposal.result[:removed]) }
        end
      end
    end
  end
end
