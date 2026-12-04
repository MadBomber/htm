# frozen_string_literal: true

class HTM
  module Robots
    # Keeps the teams working: each cycle gives every team one batch, and
    # when a whole cycle finds nothing to do the supervisor idles for
    # robots.idle_seconds before looking again. A team that raises is logged
    # and benched for one idle period; the others keep going.
    class Supervisor
      # The teams, and which of them sit out after raising
      class Roster
        attr_reader :teams

        # @param teams [Array<Team>]
        # @param bench_seconds [Numeric] how long a team that raised sits out
        def initialize(teams, bench_seconds)
          @teams         = teams
          @bench_seconds = bench_seconds
          @benched       = {}
        end

        # One batch from every team not on the bench
        #
        # @return [Integer] cases handled across the teams
        def work = @teams.sum { work_team(it) }

        # Whether the team with this slug is still sitting out
        def benched?(slug)
          until_time = @benched[slug]
          return false unless until_time
          return true if Time.now < until_time

          @benched.delete(slug)
          false
        end

        private

        def work_team(team)
          slug = team.slug
          return 0 if benched?(slug)

          team.work_once
        rescue StandardError => e
          HTM.logger.error "Robots[#{slug}] #{e.class}: #{e.message}"
          @benched[slug] = Time.now + @bench_seconds
          0
        end
      end

      # Waits out idle periods; #stop! ends the run and cuts a wait short
      class Idler
        # @param seconds [Numeric] length of an idle period
        # @param sleeper [#call] waits n seconds; a test seam
        def initialize(seconds, sleeper: method(:wait))
          @seconds = seconds
          @sleeper = sleeper
          @wake    = Queue.new
          @stopped = false
        end

        def stopped? = @stopped

        # Clears a previous stop so a new run can start
        def resume
          @stopped = false
        end

        def stop!
          @stopped = true
          @wake << :stop
        end

        # Waits one idle period, unless stopped
        def idle
          @sleeper.call(@seconds) unless @stopped
        end

        private

        # Sleeps, but #stop! wakes it at once
        def wait(seconds)
          @wake.pop(timeout: seconds)
        end
      end

      attr_reader :cycles

      # @param teams [Array<Team>]
      # @param idle_seconds [Numeric] pause after a cycle with no work
      # @param idler_options [Hash] sleeper: (#call) waits n seconds; a test seam
      def initialize(teams:, idle_seconds: Robots.settings[:idle_seconds], **idler_options)
        seconds = idle_seconds.to_f
        @roster = Roster.new(teams, seconds)
        @idler  = Idler.new(seconds, **idler_options)
        @cycles = 0
        @thread = nil
      end

      def teams = @roster.teams

      # One pass over the teams
      #
      # @return [Integer] cases handled across all teams
      def cycle
        @cycles += 1
        @roster.work
      end

      # Works until #stop (or until +max_cycles+, for tests and one-shot runs)
      def run(max_cycles: nil)
        @idler.resume
        until @idler.stopped? || (max_cycles && @cycles >= max_cycles)
          @idler.idle if cycle.zero?
        end
        self
      end

      # Runs in a background thread
      #
      # @return [Thread]
      def start
        return @thread if @thread

        @thread = Thread.new do
          Thread.current.name = 'htm-robots'
          run
        end
      end

      def stop
        @idler.stop!
        @thread&.join
        @thread = nil
      end

      def running? = @thread&.alive? || false
    end
  end
end
