# frozen_string_literal: true

# HTM (Hierarchical Temporal Memory) error classes
#
# All HTM errors inherit from HTM::Error, allowing you to catch
# all HTM-related errors with a single rescue clause.
#
# @example Catching all HTM errors
#   begin
#     htm.remember("some content")
#   rescue HTM::Error => e
#     logger.error "HTM error: #{e.message}"
#   end
#
# @example Catching specific errors
#   begin
#     htm.forget(node_id, soft: false)
#   rescue HTM::NotFoundError
#     puts "Node not found"
#   rescue HTM::ValidationError
#     puts "Invalid input"
#   end
#
class HTM
  # Base error class for all HTM errors
  #
  # All custom HTM errors inherit from this class, providing a common
  # ancestor for error handling.
  #
  class Error < StandardError; end

  # Raised when input validation fails
  #
  # Common causes:
  # - Empty or nil content for remember()
  # - Content exceeding maximum size limit
  # - Invalid tag format
  # - Invalid recall strategy
  # - Invalid timeframe format
  #
  # @example
  #   htm.remember("")  # => raises ValidationError
  #   htm.remember("x", tags: ["INVALID!"])  # => raises ValidationError
  #
  class ValidationError < Error; end

  # Raised when the write gate refuses content (write_gate.mode: strict)
  #
  # Common causes:
  # - Terminal output, a stack trace, a bare "ok", a long dump
  # - A secret: an API key, a token, a private key, a URL with a password
  # - A match of one of write_gate.ignore_patterns
  #
  # The message, the reasons and the labels never contain the secret
  # itself, so the error is safe to log or to hand back to a robot.
  #
  # @example
  #   begin
  #     htm.remember(text)
  #   rescue HTM::RejectedError => e
  #     e.reasons  # => ["contains a secret (aws_access_key)"]
  #     e.secrets  # => ["aws_access_key"]
  #   end
  #
  # @see HTM::WriteGate
  #
  class RejectedError < ValidationError
    # @return [Array<String>] why the content was refused
    attr_reader :reasons

    # @return [Array<String>] labels of the secrets found (never the secrets)
    attr_reader :secrets

    # @return [Float, nil] the noise score, 0.0 to 1.0
    attr_reader :score

    # @param message [String]
    # @param reasons [Array<String>]
    # @param secrets [Array<String>] labels
    # @param score [Float, nil]
    def initialize(message = 'Content rejected by the write gate', reasons: [], secrets: [], score: nil)
      super(message)
      @reasons = reasons
      @secrets = secrets
      @score = score
    end
  end

  # Raised when configuration is invalid or incomplete
  #
  # Common causes:
  # - Invalid HTM_ENV value (not defined in config)
  # - Missing database configuration for environment
  # - HTM_CONF pointing to non-existent file
  # - Invalid YAML syntax in config file
  #
  # @example
  #   HTM_ENV=staginr htm db create  # => raises ConfigurationError
  #   HTM_ENV=defaults htm db setup  # => raises ConfigurationError
  #
  class ConfigurationError < Error; end

  # Raised when a domain profile cannot be used
  #
  # Common causes:
  # - domain.profiles names a profile that does not exist
  # - The profile file is not plain YAML, or has an unknown key
  # - A predicate names an entity type its profile does not define
  #
  # @see HTM::Domain
  #
  class DomainError < ConfigurationError; end

  # Raised when system resources are exhausted
  #
  # Common causes:
  # - Working memory token limit exceeded
  # - Database connection pool exhausted
  # - Memory allocation failures
  #
  class ResourceExhaustedError < Error; end

  # Raised when a requested resource cannot be found
  #
  # Common causes:
  # - Node ID does not exist
  # - Robot not registered
  # - File source not found
  #
  # @example
  #   htm.forget(999999)  # => raises NotFoundError if node doesn't exist
  #
  class NotFoundError < Error; end

  # Raised when embedding generation fails
  #
  # Common causes:
  # - LLM provider API errors
  # - Invalid embedding response format
  # - Network connectivity issues
  # - Model not available
  #
  # Note: This error is distinct from CircuitBreakerOpenError.
  # EmbeddingError indicates a single failure, while CircuitBreakerOpenError
  # indicates repeated failures have triggered protective circuit breaking.
  #
  class EmbeddingError < Error; end

  # Raised when tag extraction fails
  #
  # Common causes:
  # - LLM provider API errors
  # - Invalid tag response format
  # - Network connectivity issues
  # - Model not available
  #
  # Note: This error is distinct from CircuitBreakerOpenError.
  # TagError indicates a single failure, while CircuitBreakerOpenError
  # indicates repeated failures have triggered protective circuit breaking.
  #
  class TagError < Error; end

  # Raised when proposition extraction fails
  #
  # Common causes:
  # - LLM provider API errors
  # - Invalid proposition response format
  # - Network connectivity issues
  # - Model not available
  #
  # Note: This error is distinct from CircuitBreakerOpenError.
  # PropositionError indicates a single failure, while CircuitBreakerOpenError
  # indicates repeated failures have triggered protective circuit breaking.
  #
  class PropositionError < Error; end

  # Raised when entity extraction or an entity operation fails
  #
  # Common causes:
  # - LLM provider API errors
  # - An entity response that is not JSON
  # - An entity type that is not configured (entity.types, entity.custom_types)
  # - Merging an entity into itself
  #
  # Note: This error is distinct from CircuitBreakerOpenError.
  # EntityError indicates a single failure, while CircuitBreakerOpenError
  # indicates repeated failures have triggered protective circuit breaking.
  #
  class EntityError < Error; end

  # Raised when a write to an entity's profile breaks one of its rules
  #
  # Common causes:
  # - The profile is full (profile.max_entries)
  # - The content is longer than profile.max_entry_length
  # - A kind that is not identity, attribute, relationship or instruction
  # - An instruction that cites no source node
  # - A source that is not an active node
  #
  # The message says what is wrong and what the limit is, so a robot that
  # maintains a profile can correct itself; #reason is the same as a Symbol.
  #
  # @example
  #   begin
  #     htm.profile_add("Maria Okafor", kind: :instruction, content: "Use metric units")
  #   rescue HTM::ProfileError => e
  #     e.reason   # => :instruction_without_source
  #     e.message  # => "an instruction is recorded only when it was explicitly given: cite ..."
  #   end
  #
  # @see HTM::Profile::Rules
  #
  class ProfileError < ValidationError
    # @return [Symbol, nil] :unknown_kind, :blank_content, :content_too_long, :profile_full,
    #   :duplicate, :invalid_source, :unknown_source or :instruction_without_source
    attr_reader :reason

    # @param message [String]
    # @param reason [Symbol, nil]
    def initialize(message = 'Profile write rejected', reason: nil)
      super(message)
      @reason = reason
    end
  end

  # Raised when database operations fail
  #
  # Common causes:
  # - Connection failures
  # - Query syntax errors
  # - Constraint violations
  # - Extension not installed (pgvector, pg_trgm)
  #
  class DatabaseError < Error; end

  # Raised when a migration is refused. Its changes are rolled back and it is
  # not recorded as applied.
  #
  # Common causes:
  # - An extension's migration created a table without the extension's prefix,
  #   or changed one of HTM's tables
  # - One of the migration's assertions was not true
  # - The file does not define exactly one HTM::Migration
  # - Two migration files have the same number
  #
  # @see HTM::Database.register_extension
  #
  class MigrationError < DatabaseError; end

  # Raised when a database query exceeds the configured timeout
  #
  # Default timeout is 30 seconds. Configure with database.statement_timeout
  # (HTM.configure or HTM_DATABASE__STATEMENT_TIMEOUT).
  #
  # @example Handling timeout
  #   begin
  #     htm.recall("complex query", strategy: :hybrid)
  #   rescue HTM::QueryTimeoutError
  #     # Retry with simpler query or smaller limit
  #   end
  #
  class QueryTimeoutError < DatabaseError; end

  # Raised when an operation is not authorized
  #
  # Reserved for future multi-tenant scenarios where access control
  # may restrict certain operations.
  #
  class AuthorizationError < Error; end

  # Raised when circuit breaker is open due to repeated failures
  #
  # The circuit breaker pattern protects against cascading failures when
  # external LLM services are unavailable. When too many consecutive
  # failures occur, the circuit "opens" and subsequent calls fail fast
  # without attempting the operation.
  #
  # Circuit states:
  # - :closed - Normal operation, requests flow through
  # - :open - Too many failures, requests fail immediately
  # - :half_open - Testing if service recovered
  #
  # After a reset timeout (default: 60 seconds), the circuit transitions
  # to half-open and tests if the service has recovered.
  #
  # HTM#remember does not raise it: its jobs log it, and the :sidekiq and
  # :active_job backends run them again later.
  #
  # @example Handling circuit breaker
  #   begin
  #     HTM::EmbeddingService.generate("some text")
  #   rescue HTM::CircuitBreakerOpenError
  #     # The embedding service failed repeatedly; try again later
  #   end
  #
  # @see HTM::CircuitBreaker
  # @see HTM::Observability.circuit_breaker_stats
  #
  class CircuitBreakerOpenError < Error; end
end
