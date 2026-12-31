# frozen_string_literal: true

require_relative 'test_helper'
require 'minitest/mock'
require 'stringio'

# HTM::Jobs::Failure: which failures a queue retries, and how they are logged
class JobFailureTest < Minitest::Test
  Failure = HTM::Jobs::Failure

  def test_an_outage_is_temporary
    [HTM::CircuitBreakerOpenError, Sequel::DatabaseConnectionError, Sequel::DatabaseDisconnectError, Sequel::PoolTimeout].each do |outage|
      assert Failure.temporary?(outage.new('down')), outage
      assert Failure.outage?(outage.new('down')), outage
    end
  end

  def test_contention_is_temporary_but_no_outage
    [Sequel::SerializationFailure, Sequel::UniqueConstraintViolation, Errno::ECONNREFUSED, Timeout::Error].each do |error|
      assert Failure.temporary?(error.new('busy')), error
      refute Failure.outage?(error.new('busy')), error
    end
  end

  def test_a_failed_model_call_is_temporary_whatever_it_raised
    [RuntimeError, Errno::ECONNREFUSED, Net::ReadTimeout].each do |cause|
      assert Failure.temporary?(caused_by(cause.new('offline'), HTM::EmbeddingError)), cause
    end
  end

  def test_an_unusable_reply_is_permanent
    refute Failure.temporary?(HTM::EntityError.new('Entity response is not JSON'))
    refute Failure.temporary?(caused_by(JSON::ParserError.new('bad'), HTM::TagError))
    refute Failure.temporary?(caused_by(ArgumentError.new('bad vector'), HTM::EmbeddingError))
  end

  def test_bad_data_settings_and_code_are_permanent
    [HTM::ValidationError, HTM::NotFoundError, HTM::ConfigurationError, Sequel::ValidationFailed,
     Sequel::ForeignKeyConstraintViolation, NoMethodError, RuntimeError].each do |error|
      refute Failure.temporary?(error.new('wrong')), error
    end
  end

  def test_a_refused_key_or_a_text_too_long_is_permanent_a_server_error_is_not
    HTM::Config.load_ruby_llm!
    [RubyLLM::UnauthorizedError, RubyLLM::ContextLengthExceededError, RubyLLM::ModelNotFoundError].each do |refusal|
      refute Failure.temporary?(caused_by(refusal.new('no'), HTM::TagError)), refusal
    end
    [RubyLLM::ServerError, RubyLLM::RateLimitError, RubyLLM::BadRequestError].each do |failure|
      assert Failure.temporary?(caused_by(failure.new('later'), HTM::TagError)), failure
    end
  end

  # What the services and Sequel really raise

  def test_the_services_errors_are_told_apart
    HTM::TagService.reset_circuit_breaker!
    HTM.configuration.tag_extractor = ->(*) { raise 'offline' }
    down = assert_raises(HTM::TagError) { HTM::TagService.extract('text') }
    HTM.configuration.tag_extractor = ->(*) { 42 }
    unusable = assert_raises(HTM::TagError) { HTM::TagService.extract('text') }

    assert Failure.temporary?(down)
    refute Failure.temporary?(unusable)
  ensure
    HTM::TagService.reset_circuit_breaker!
    reset_htm_configuration
  end

  def test_a_lost_connection_and_a_statement_timeout_are_temporary
    skip_without_database
    lost = assert_raises(Sequel::DatabaseError) { HTM.db.run('SELECT pg_terminate_backend(pg_backend_pid())') }
    slow = assert_raises(Sequel::DatabaseError) do
      HTM.db.transaction { HTM.db.run('SET LOCAL statement_timeout = 20; SELECT pg_sleep(1)') }
    end
    wrong = assert_raises(Sequel::DatabaseError) { HTM.db.run('SELECT no_such_column') }

    assert Failure.outage?(lost)
    assert Failure.temporary?(slow)
    refute Failure.temporary?(wrong)
  end

  def test_causes_ends_on_a_circle
    first = RuntimeError.new('a')
    second = RuntimeError.new('b')
    first.define_singleton_method(:cause) { second }
    second.define_singleton_method(:cause) { first }

    assert_equal [first, second], Failure.causes(first)
  end

  # Logging

  def test_log_writes_one_line_naming_the_job_the_nodes_and_the_error
    log = capture_log { Failure.log(HTM::Jobs::GenerateTagsJob, { node_id: 7 }, HTM::TagError.new('bad'), note: 'not retried') }

    assert_equal 1, log.lines.size
    assert_includes log, 'ERROR -- : GenerateTagsJob: Failed for node 7: HTM::TagError - bad; not retried'
  end

  def test_an_open_circuit_is_a_warning
    log = capture_log { Failure.log(HTM::Jobs::GenerateTagsBatchJob, { node_ids: [7, 8] }, HTM::CircuitBreakerOpenError.new('open')) }

    assert_includes log, 'WARN -- : GenerateTagsBatchJob: Failed for nodes 7, 8: HTM::CircuitBreakerOpenError - open'
  end

  private

  # A +klass+ error raised while +cause+ was being handled
  def caused_by(cause, klass)
    raise klass, 'failed', cause:
  rescue StandardError => e
    e
  end

  def capture_log(&)
    output = StringIO.new
    HTM.stub(:logger, Logger.new(output), &)
    output.string
  end
end
