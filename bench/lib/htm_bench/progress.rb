# frozen_string_literal: true

class HTM
  module Bench
    # Prints how far a run has come, from the events its Runner logs: a line
    # when a stage starts and ends, and at most one every +interval+ seconds
    # between. Whole lines, flushed, so a run sent to a file or through tee
    # reads the same as one in a terminal.
    class Progress
      INTERVAL = 30

      # @param seconds [Numeric]
      # @return [String] "42s", "5m 03s" or "3h 42m"
      def self.duration(seconds)
        minutes, rest = seconds.round.divmod(60)
        return "#{rest}s" if minutes.zero?
        return format("%<minutes>dm %<rest>02ds", minutes:, rest:) if minutes < 60

        hours, minutes = minutes.divmod(60)
        format("%<hours>dh %<minutes>02dm", hours:, minutes:)
      end

      # @param done [Integer] above zero
      # @param total [Integer]
      # @param elapsed [Numeric] seconds +done+ took
      # @return [Float] the seconds the rest takes at the same pace
      def self.remaining(done, total, elapsed) = elapsed.to_f / done * (total - done)

      # @param out [IO]
      # @param corpora [Integer] how many conversations the run has
      # @param interval [Numeric] least seconds between two lines of a stage
      # @param clock [#call] monotonic seconds
      def initialize(out, corpora: 1, interval: INTERVAL,
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @out = out
        @corpora = corpora
        @interval = interval
        @clock = clock
        @corpus = 0
        @questions = 0
      end

      # @param event [Hash] what a Runner logs; events it does not know are ignored
      # @return [void]
      def call(event)
        case event
        in { event: "start", corpus:, turns:, questions: }
          @corpus += 1
          @questions = questions
          say("#{corpus} (#{@corpus} of #{@corpora}): storing #{turns} turns, then asking #{questions} questions")
          stage("turns", turns)
        in { event: "turn" } | { event: "question" }
          advance
        in { event: "ingested", turns:, seconds: }
          say("  stored #{turns} turns in #{self.class.duration(seconds)}")
          stage("questions", @questions)
        in { event: "asked", questions:, seconds: }
          say("  asked #{questions} questions in #{self.class.duration(seconds)}")
        else
          nil
        end
      end

      private

      def stage(unit, total)
        @unit = unit
        @total = total
        @done = 0
        @started = @said = @clock.call
      end

      # Counts one turn or question. The last one prints nothing: the
      # stage's closing line follows it.
      def advance
        @done += 1
        now = @clock.call
        return if @done >= @total || now - @said < @interval

        @said = now
        say(line(now - @started))
      end

      def line(elapsed)
        left = self.class.remaining(@done, @total, elapsed)
        "  #{@unit} #{@done}/#{@total} (#{@done * 100 / @total}%), #{self.class.duration(elapsed)} so far, " \
          "about #{self.class.duration(left)} left for #{@unit}"
      end

      def say(text)
        @out.write("#{text}\n")
        @out.flush
      end
    end
  end
end
