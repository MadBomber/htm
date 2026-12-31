# frozen_string_literal: true

class HTM
  module Jobs
    # Times one LLM call made by a background job and records the outcome
    # through HTM::Telemetry: a latency sample plus a job counter increment.
    #
    # @example
    #   timer = HTM::Jobs::LlmCallTimer.start(job: 'tags', latency: :tag_latency, provider: :lms)
    #   tags = HTM::TagService.extract(text)
    #   timer.success
    #
    LlmCallTimer = Data.define(:job, :latency, :provider, :started_at) do
      # @return [Float] the monotonic clock, in seconds
      def self.now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      # Start timing a call
      #
      # @param job [String] job name used in the job counter ('embedding', 'tags')
      # @param latency [Symbol] HTM::Telemetry histogram to record into
      # @param provider [Symbol, String] LLM provider making the call
      # @return [LlmCallTimer]
      #
      def self.start(job:, latency:, provider:)
        new(job:, latency:, provider: provider.to_s, started_at: now)
      end

      # @param at [Float] monotonic clock reading to measure up to
      # @return [Integer] milliseconds since the timer started
      def elapsed_ms(at = self.class.now) = ((at - started_at) * 1000).round

      # Run the block as the call being timed, recording how it ended
      #
      # @return [Object] the block's value
      # @raise whatever the block raises, once it is recorded
      #
      def measure
        yield.tap { success }
      rescue HTM::CircuitBreakerOpenError
        circuit_open
        raise
      rescue StandardError
        error
        raise
      end

      # Record a successful call
      def success = finish('success')

      # Record a failed call
      def error = finish('error')

      # Record a call refused by an open circuit breaker (no latency sample)
      def circuit_open = count('circuit_open')

      private

      def finish(status)
        HTM::Telemetry.public_send(latency).record(elapsed_ms, attributes: { 'provider' => provider, 'status' => status })
        count(status)
      end

      def count(status)
        HTM::Telemetry.job_counter.add(1, attributes: { 'job' => job, 'status' => status })
      end
    end
  end
end
