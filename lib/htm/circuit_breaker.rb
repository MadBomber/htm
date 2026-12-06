# frozen_string_literal: true

require_relative 'errors'

class HTM
  # Circuit Breaker - Prevents cascading failures from external LLM services
  #
  # Implements the circuit breaker pattern to protect against repeated failures
  # when calling external LLM APIs for embeddings or tag extraction.
  #
  # States:
  # - :closed - Normal operation, requests flow through
  # - :open - Circuit tripped, requests fail fast with CircuitBreakerOpenError
  # - :half_open - Testing if service recovered, allows limited requests
  #
  # @example Basic usage
  #   breaker = HTM::CircuitBreaker.new(name: 'embedding')
  #   result = breaker.call { external_api_call }
  #
  # @example With custom thresholds
  #   breaker = HTM::CircuitBreaker.new(
  #     name: 'tag_extraction',
  #     failure_threshold: 3,
  #     reset_timeout: 30
  #   )
  #
  class CircuitBreaker
    # Thresholds that govern when the circuit opens and closes again
    Settings = Data.define(:failure_threshold, :reset_timeout, :half_open_max_calls)

    # Mutable state of one circuit
    Status = Struct.new(:state, :failure_count, :success_count, :last_failure_time)

    # Mutable state of one circuit: its position plus the counters that move it
    class Status
      # @return [Status] a fresh closed circuit with no history
      def self.closed = new(:closed, 0, 0, nil)

      # @return [Boolean] whether the circuit is in the given state
      def in?(position) = state == position

      # Count one failure
      #
      # @return [Integer] the new failure count
      def tally_failure
        self.last_failure_time = Time.now
        self.success_count = 0
        self.failure_count += 1
      end

      # Count a success while half-open; close the circuit once enough succeed
      #
      # @param needed [Integer] successes required to close the circuit
      # @return [Boolean] true when this success closed the circuit
      def success_closes?(needed)
        return false if (self.success_count += 1) < needed

        self.state = :closed
        self.failure_count = 0
        self.success_count = 0
        true
      end
    end

    attr_reader :name

    # Default configuration
    DEFAULT_FAILURE_THRESHOLD = 5      # Failures before opening circuit
    DEFAULT_RESET_TIMEOUT = 60         # Seconds before trying half-open
    DEFAULT_HALF_OPEN_MAX_CALLS = 3    # Successful calls to close circuit

    # Build a circuit breaker with HTM's configured thresholds
    #
    # @param name [String] Identifier for this circuit breaker
    # @param config [HTM::Config] Source of the thresholds
    # @return [HTM::CircuitBreaker]
    #
    def self.from_config(name, config = HTM.configuration)
      new(
        name:,
        failure_threshold: config.circuit_breaker_failure_threshold,
        reset_timeout: config.circuit_breaker_reset_timeout,
        half_open_max_calls: config.circuit_breaker_half_open_max_calls
      )
    end

    # Gives a service class one lazily built, thread-safe circuit breaker
    #
    # The breaker is named after the class (EmbeddingService -> "embedding_service").
    #
    # @example
    #   class TagService
    #     extend HTM::CircuitBreaker::Guarded
    #   end
    #   TagService.circuit_breaker.call { llm_request }
    #
    module Guarded
      def self.extended(service)
        service.instance_variable_set(:@circuit_breaker_mutex, Mutex.new)
      end

      # @return [String] snake_case name of the extending class
      def circuit_breaker_name
        name.split('::').last.gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
      end

      # @return [HTM::CircuitBreaker] this service's circuit breaker
      def circuit_breaker
        @circuit_breaker_mutex.synchronize do
          @circuit_breaker ||= HTM::CircuitBreaker.from_config(circuit_breaker_name)
        end
      end

      # Reset the circuit breaker (useful for testing)
      #
      # @return [void]
      #
      def reset_circuit_breaker!
        @circuit_breaker_mutex.synchronize { @circuit_breaker&.reset! }
      end

      # Run the block, reporting whatever goes wrong in it as the service's
      # own error: an open circuit and +error+ itself pass through, anything
      # else is logged under the service's name and raised as +error+
      #
      # @param error [Class] the service's error class, e.g. HTM::EntityError
      # @param failure [String] what failed, e.g. "Entity extraction failed"
      # @return [Object] the block's value
      # @raise [HTM::CircuitBreakerOpenError, error]
      #
      def failing_as(error, failure)
        yield
      rescue HTM::CircuitBreakerOpenError, error
        raise
      rescue StandardError => e
        message = "#{failure}: #{e.message}"
        HTM.logger.error "#{name.split('::').last}: #{message}"
        raise error, message
      end
    end

    # Initialize a new circuit breaker
    #
    # @param name [String] Identifier for this circuit breaker (for logging)
    # @param failure_threshold [Integer] Number of failures before opening circuit
    # @param reset_timeout [Integer] Seconds to wait before attempting recovery
    # @param half_open_max_calls [Integer] Successful calls needed to close circuit
    #
    def initialize(
      name:,
      failure_threshold: DEFAULT_FAILURE_THRESHOLD,
      reset_timeout: DEFAULT_RESET_TIMEOUT,
      half_open_max_calls: DEFAULT_HALF_OPEN_MAX_CALLS
    )
      @name = name
      @settings = Settings.new(failure_threshold:, reset_timeout:, half_open_max_calls:)
      @status = Status.closed
      @mutex = Mutex.new
    end

    # @return [Symbol] :closed, :open or :half_open
    def state = @status.state

    # @return [Integer] consecutive failures recorded
    def failure_count = @status.failure_count

    # @return [Time, nil] when the last failure happened
    def last_failure_time = @status.last_failure_time

    # Execute a block with circuit breaker protection
    #
    # @yield Block containing the protected operation
    # @return [Object] Result of the block if successful
    # @raise [CircuitBreakerOpenError] If circuit is open
    # @raise [StandardError] If the block raises an error (after recording failure)
    #
    def call
      @mutex.synchronize { fail_fast_if_open }

      begin
        result = yield
        record_success
        result
      rescue StandardError => e
        record_failure(e)
        raise
      end
    end

    # Check if circuit is currently open
    #
    # @return [Boolean] true if circuit is open
    #
    def open?
      @mutex.synchronize { @status.in?(:open) }
    end

    # Check if circuit is currently closed (normal operation)
    #
    # @return [Boolean] true if circuit is closed
    #
    def closed?
      @mutex.synchronize { @status.in?(:closed) }
    end

    # Check if circuit is in half-open state (testing recovery)
    #
    # @return [Boolean] true if circuit is half-open
    #
    def half_open?
      @mutex.synchronize { @status.in?(:half_open) }
    end

    # Manually reset the circuit breaker to closed state
    #
    # @return [void]
    #
    def reset!
      @mutex.synchronize do
        @status = Status.closed
        HTM.logger.info "CircuitBreaker[#{@name}]: Manually reset to CLOSED"
      end
    end

    # Get current circuit breaker statistics
    #
    # @return [Hash] Statistics including state, failure count, etc.
    #
    def stats
      @mutex.synchronize do
        { name: @name, **@status.to_h, failure_threshold: @settings.failure_threshold,
          reset_timeout: @settings.reset_timeout }
      end
    end

    private

    # Raise when the circuit is open and its reset timeout has not elapsed
    def fail_fast_if_open
      check_reset_timeout
      return unless @status.in?(:open)

      HTM.logger.warn "CircuitBreaker[#{@name}]: Circuit is OPEN, failing fast"
      raise CircuitBreakerOpenError, "Circuit breaker '#{@name}' is open. Service unavailable."
    end

    # Record a successful call
    def record_success
      @mutex.synchronize do
        if @status.in?(:half_open)
          recovered = @status.success_closes?(@settings.half_open_max_calls)
          HTM.logger.info "CircuitBreaker[#{@name}]: Service recovered, circuit CLOSED" if recovered
        elsif @status.in?(:closed)
          @status.failure_count = 0
        end
      end
    end

    # Record a failed call
    def record_failure(error)
      @mutex.synchronize do
        failures = @status.tally_failure
        HTM.logger.warn "CircuitBreaker[#{@name}]: Failure ##{failures} - #{error.class}: #{error.message}"

        if @status.in?(:half_open)
          trip("Failed during recovery test, circuit OPEN", level: :warn)
        elsif @status.in?(:closed) && failures >= (threshold = @settings.failure_threshold)
          trip("Threshold reached (#{threshold}), circuit OPEN", level: :error)
        end
      end
    end

    # Open the circuit and log why
    def trip(reason, level:)
      @status.state = :open
      HTM.logger.public_send(level, "CircuitBreaker[#{@name}]: #{reason}")
    end

    # Check if reset timeout has elapsed and transition to half-open
    def check_reset_timeout
      last_failure = @status.last_failure_time
      return unless @status.in?(:open) && last_failure

      timeout = @settings.reset_timeout
      return unless Time.now - last_failure >= timeout

      @status.state = :half_open
      @status.success_count = 0
      HTM.logger.info "CircuitBreaker[#{@name}]: Reset timeout elapsed (#{timeout}s), circuit HALF-OPEN"
    end
  end
end
