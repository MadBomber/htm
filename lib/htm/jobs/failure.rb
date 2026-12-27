# frozen_string_literal: true

require 'pg'
require 'sequel'
require 'timeout'
require 'socket'
require 'json'
require_relative '../errors'

class HTM
  module Jobs
    # What a queue sees of a permanent failure when job.permanent_failures is
    # :fail: it is not retried, and its cause is the job's own error
    class PermanentFailure < HTM::Error; end

    # What the error a batch job raises knows of the nodes it failed on, so
    # that each is recorded with its own failure, and a node the batch did not
    # reach with none. The error keeps its class.
    module NodeFailures
      # @param error [StandardError]
      # @param failures [Hash{Integer => StandardError}] node id => its error
      # @return [StandardError] +error+
      def self.attach(error, failures)
        error.extend(self)
        error.node_failures.merge!(failures)
        error
      end

      # @return [Hash{Integer => StandardError}]
      def node_failures = @node_failures ||= {}
    end

    # What a failed background job means: whether waiting can cure it, and how
    # it is logged.
    #
    # An HTM job raises whatever goes wrong. Whoever ran it asks here:
    # Runner (Sidekiq and ActiveJob) lets a temporary failure reach the queue,
    # which runs the job again later, and ends a permanent one; the local
    # backends (HTM::JobAdapter::Job) log either and go on.
    #
    # An error is judged by its whole chain of causes, because the LLM
    # services report every failure as their own error (HTM::EmbeddingError
    # and so on) with the original as its cause.
    #
    # - permanent, when the chain holds a PERMANENT or RUBY_LLM_PERMANENT error
    # - temporary, when it holds a TEMPORARY one
    # - temporary, when it is an LLM service's error with any other cause: the
    #   call failed
    # - permanent otherwise. That includes an LLM service's error without a
    #   cause: the provider answered, but the reply was unusable. Waiting does
    #   not improve a reply, and each new try is a full model call.
    #
    # @example
    #   HTM::Jobs::Failure.temporary?(HTM::CircuitBreakerOpenError.new('open'))  # => true
    #
    module Failure
      # Failures of everything at once, not of one node: the next node would
      # fail as well
      OUTAGES = [HTM::CircuitBreakerOpenError, Sequel::DatabaseConnectionError, Sequel::DatabaseDisconnectError,
                 Sequel::PoolTimeout, PG::ConnectionBad].freeze

      # Failures that may be gone on another try: an outage, a network error,
      # a slow, full or contended database, a row another job stored first
      TEMPORARY = [*OUTAGES, Sequel::SerializationFailure, Sequel::DatabaseLockTimeout, Sequel::UniqueConstraintViolation,
                   PG::OperatorIntervention, PG::InsufficientResources, SystemCallError, SocketError, IOError, Timeout::Error].freeze

      # Failures that stay until somebody changes the data, the settings or the code
      PERMANENT = [HTM::ValidationError, HTM::NotFoundError, HTM::ConfigurationError, Sequel::ValidationFailed,
                   JSON::ParserError, ArgumentError, TypeError, NameError].freeze

      # The same among RubyLLM's errors, by name because RubyLLM loads with
      # the first model call. HTTP 400 is not here: a local server also
      # answers it when it has no model loaded.
      RUBY_LLM_PERMANENT = %i[UnauthorizedError PaymentRequiredError ForbiddenError ContextLengthExceededError
                              ContentFilterError ConfigurationError ModelNotFoundError].freeze

      # What the LLM services raise
      SERVICE_ERRORS = [HTM::EmbeddingError, HTM::TagError, HTM::PropositionError, HTM::EntityError].freeze

      module_function

      # Whether the same job may succeed later, with nothing changed by hand
      #
      # @param error [StandardError]
      # @return [Boolean]
      #
      def temporary?(error)
        chain = causes(error)
        return false if any_of?(chain, PERMANENT + ruby_llm_permanent)

        any_of?(chain, TEMPORARY) || (any_of?([error], SERVICE_ERRORS) && chain.size > 1)
      end

      # Whether other nodes would fail the same way right now
      #
      # @param error [StandardError]
      # @return [Boolean]
      #
      def outage?(error) = any_of?(causes(error), OUTAGES)

      # @param error [Exception]
      # @return [Array<Exception>] the error, its cause, the cause of that, and so on
      #
      def causes(error)
        chain = []
        while error && chain.none? { it.equal?(error) }
          chain << error
          error = error.cause
        end
        chain
      end

      # @param errors [Array<Exception>]
      # @param classes [Array<Class>]
      # @return [Boolean] whether one of the errors is of one of the classes
      #
      def any_of?(errors, classes) = errors.any? { |error| classes.any? { error.is_a?(it) } }

      # @return [Array<Class>] RUBY_LLM_PERMANENT, once RubyLLM is loaded
      def ruby_llm_permanent = defined?(::RubyLLM) ? RUBY_LLM_PERMANENT.map { ::RubyLLM.const_get(it) } : []

      # Lets a permanent failure reach the queue when job.permanent_failures
      # is :fail
      #
      # @param error [StandardError]
      # @return [nil]
      # @raise [PermanentFailure]
      #
      def give_up(error)
        return unless HTM.configuration.job_permanent_failures == :fail
        raise error if error.is_a?(PermanentFailure)

        raise PermanentFailure, "#{error.class.name}: #{error.message}", cause: error
      end

      # Log one failed run of a job, on one line: a refusal by an open
      # circuit breaker as a warning, anything else as an error
      #
      # @param job [Module] the HTM job
      # @param params [Hash] what it was run with
      # @param error [StandardError]
      # @param note [String, nil] what happens next, e.g. "not retried"
      # @return [void]
      #
      def log(job, params, error, note: nil)
        level = error.is_a?(HTM::CircuitBreakerOpenError) ? :warn : :error
        HTM.logger.public_send(level, [message(job, params, error), note].compact.join('; '))
      end

      # @return [String] e.g. "GenerateTagsJob: Failed for node 7: HTM::TagError - Tag extraction failed: offline"
      def message(job, params, error)
        "#{(job.name || job.to_s).split('::').last}: Failed for #{subject(params)}: #{error.class.name} - #{error.message}"
      end

      # @param params [Hash] a job's arguments
      # @return [String] the nodes the job is about: "node 7", "nodes 7, 8"
      #
      def subject(params)
        case params
        in { node_id: } then "node #{node_id}"
        in { node_ids: } then "nodes #{node_ids.join(', ')}"
        else params.inspect
        end
      end
    end
  end
end
