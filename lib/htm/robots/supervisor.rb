# frozen_string_literal: true

class HTM
  module Robots
    # Keeps the teams working: each cycle gives every team one batch, and
    # when a whole cycle finds nothing to do the supervisor idles for
    # robots.idle_seconds before looking again. A team that raises is logged
    # and benched for one idle period; the others keep going.
    class Supervisor
      attr_reader :teams, :cycles

      # @param teams [Array<Team>]
      # @param idle_seconds [Numeric] pause after a cycle with no work
      # @param sleeper [#call] waits n seconds; a test seam
      def initialize(teams:, idle_seconds: Robots.settings[:idle_seconds], sleeper: nil)
        @teams        = teams
        @idle_seconds = idle_seconds.to_f
        @sleeper      = sleeper || ->(seconds) { interruptible_sleep(seconds) }
        @benched      = {}
        @cycles       = 0
        @stop         = false
        @wake         = Queue.new
      end

      # One pass over the teams
      #
      # @return [Integer] cases handled across all teams
      def cycle
        @cycles += 1
        @teams.sum { work(it) }
      end

      # Works until #stop (or until +max_cycles+, for tests and one-shot runs)
      def run(max_cycles: nil)
        @stop = false
        until @stop || (max_cycles && @cycles >= max_cycles)
          handled = cycle
          @sleeper.call(@idle_seconds) if handled.zero? && !@stop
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
        @stop = true
        @wake << :stop
        @thread&.join
        @thread = nil
      end

      def running? = !@thread.nil? && @thread.alive?

      private

      def work(team)
        return 0 if benched?(team)

        team.work_once
      rescue StandardError => e
        HTM.logger.error "Robots[#{team.slug}] #{e.class}: #{e.message}"
        @benched[team.slug] = Time.now + @idle_seconds
        0
      end

      def benched?(team)
        until_time = @benched[team.slug]
        return false unless until_time
        return true if Time.now < until_time

        @benched.delete(team.slug)
        false
      end

      # Sleeps, but #stop wakes it at once
      def interruptible_sleep(seconds)
        @wake.pop(timeout: seconds)
      end
    end
  end
end
