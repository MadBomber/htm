# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'write_gate_test_support'
require 'logger'
require 'stringio'

# HTM::WriteGate: scoring, the keep-word cap, the modes, and its settings
class WriteGateTest < Minitest::Test
  include WriteGateTestSupport

  Gate = HTM::WriteGate

  def teardown = reset_htm_configuration

  # ---- assess ----

  def test_prose_is_not_flagged
    assessment = Gate.assess(PROSE)

    assert_in_delta 0.0, assessment.score
    assert_empty assessment.reasons
    assert_empty assessment.secrets
    refute assessment.flagged?(0.7)
  end

  def test_noise_is_scored_with_its_reason
    assessment = Gate.assess(RUBY_TRACE)

    assert_operator assessment.score, :>=, 0.7
    assert_equal ['looks like a stack trace'], assessment.reasons
    assert assessment.noise?(0.7)
  end

  def test_the_score_is_the_highest_signal_not_the_sum
    scores = { terminal_output: 0.5, stack_trace: 0.45, dump: 0.4 }

    assessment = Gate.build(Gate.fired(scores), {}, [], capped: false)

    assert_in_delta 0.5, assessment.score
    refute assessment.flagged?(0.7)
    assert_equal 3, assessment.reasons.size
  end

  def test_a_signal_below_the_floor_has_not_fired
    assert_equal({ dump: 0.3 }, Gate.fired(stack_trace: 0.29, dump: 0.3))
  end

  def test_a_keep_word_caps_the_score
    assessment = Gate.assess("We decided never to retry this job. The trace:\n#{RUBY_TRACE}")

    assert assessment.capped
    assert_in_delta Gate::KEEP_CAP, assessment.score
    refute assessment.flagged?(0.7)
  end

  def test_keep_words
    ['The decision stands', 'I prefer tabs', 'our convention', 'always squash', 'Never force-push', 'we decided'].each do |text|
      assert Gate.keep?(text), text
    end
    ['undecidable', 'nevertheless', 'conventional', PROSE].each { refute Gate.keep?(it), it }
  end

  def test_a_secret_overrides_the_cap
    assessment = Gate.assess("We decided to always use #{FAKE_SECRETS['aws_access_key']}")

    assert_in_delta 1.0, assessment.score
    assert_equal ['aws_access_key'], assessment.secrets
    assert_equal ['contains a secret (aws_access_key)'], assessment.reasons
    assert assessment.flagged?(1.0)
  end

  def test_an_ignore_pattern_is_not_capped
    assessment = Gate.assess('heartbeat: never mind', ignore_patterns: [/\Aheartbeat:/])

    assert_in_delta 1.0, assessment.score
    assert_equal ['matches one of write_gate.ignore_patterns'], assessment.reasons
  end

  def test_scope_secrets_skips_the_noise_signals
    assert_in_delta 0.0, Gate.assess(RUBY_TRACE, scope: :secrets).score
    assert_equal ['jwt'], Gate.assess("#{RUBY_TRACE}\n#{FAKE_SECRETS['jwt']}", scope: :secrets).secrets
  end

  def test_assess_is_deterministic
    assert_equal Gate.assess(BUNDLE_OUTPUT), Gate.assess(BUNDLE_OUTPUT)
  end

  def test_assess_uses_the_configured_ignore_patterns
    with_write_gate(mode: :off, ignore_patterns: ['\Aheartbeat']) do
      assert_in_delta 1.0, Gate.assess('heartbeat 7').score
    end
  end

  # ---- Assessment ----

  def test_assessment_to_h_and_stamp
    assessment = Gate.assess("ok #{FAKE_SECRETS['npm_token']}")

    assert_equal %i[score reasons secrets signals capped], assessment.to_h.keys
    assert_equal({ 'score' => 1.0, 'reasons' => ['contains a secret (npm_token)'], 'secrets' => ['npm_token'],
                   'at' => '2026-03-04T05:06:07Z' }, assessment.stamp(now: Time.utc(2026, 3, 4, 5, 6, 7)))
  end

  def test_reasons_are_strongest_first
    assessment = Gate.build({ dump: 0.5, stack_trace: 0.8 }, {}, [], capped: false)

    assert_equal ['looks like a stack trace', 'is a long dump with few sentence breaks'], assessment.reasons
  end

  # ---- screen ----

  def test_screen_off_examines_nothing
    Gate.stub(:assess, ->(*, **) { flunk 'assessed with the gate off' }) do
      assert_nil Gate.screen(RUBY_TRACE)
      assert_nil Gate.screen(RUBY_TRACE, mode: :strict, scope: :none)
    end
  end

  def test_screen_passes_ordinary_content_in_every_mode
    assert_nil Gate.screen(PROSE, mode: :warn)
    assert_nil Gate.screen(PROSE, mode: :strict)
  end

  def test_screen_warn_logs_and_returns_the_assessment
    assessment = nil
    log = captured_log { assessment = Gate.screen(RUBY_TRACE, mode: :warn) }

    assert_equal ['looks like a stack trace'], assessment.reasons
    assert_match(/WriteGate: Content was flagged by the write gate: looks like a stack trace .*stored anyway/, log)
  end

  def test_screen_strict_raises_with_the_reasons
    error = assert_raises(HTM::RejectedError) { Gate.screen(RUBY_TRACE, mode: :strict) }

    assert_equal ['looks like a stack trace'], error.reasons
    assert_empty error.secrets
    assert_operator error.score, :>=, 0.7
    assert_match(/Content was flagged by the write gate: looks like a stack trace; not stored/, error.message)
    assert_kind_of HTM::ValidationError, error
  end

  def test_screen_names_its_subject
    error = assert_raises(HTM::RejectedError) do
      Gate.screen(secret_content('jwt'), mode: :strict, scope: :secrets, subject: 'File notes.md')
    end

    assert_match(/\AFile notes.md was flagged/, error.message)
  end

  def test_screen_uses_the_configured_mode_and_threshold
    with_write_gate(mode: :strict, noise_threshold: 1.0) do
      assert_nil Gate.screen(RUBY_TRACE)
      assert_raises(HTM::RejectedError) { Gate.screen('ok') }
    end
  end

  # ---- stamped, file_scope ----

  def test_stamped_adds_the_assessment_and_leaves_the_caller_hash_alone
    metadata = { source: 'user' }
    stamped = Gate.stamped(metadata, Gate.assess('ok'), now: Time.utc(2026, 1, 1))

    assert_equal({ source: 'user' }, metadata)
    assert_equal 'user', stamped[:source]
    assert_equal ['is a trivial acknowledgement'], stamped['write_gate']['reasons']
  end

  def test_stamped_without_an_assessment_is_the_metadata
    metadata = { source: 'user' }

    assert_same metadata, Gate.stamped(metadata, nil)
  end

  def test_file_scope_follows_check_files
    assert_equal :secrets, Gate.file_scope
    with_write_gate(mode: :strict, check_files: false) { assert_equal :none, Gate.file_scope }
  end

  # ---- RejectedError ----

  def test_rejected_error_defaults
    error = HTM::RejectedError.new

    assert_equal 'Content rejected by the write gate', error.message
    assert_equal [[], [], nil], [error.reasons, error.secrets, error.score]
  end

  # ---- settings ----

  def test_defaults
    config = HTM::Config.new

    assert_equal :off, config.write_gate_mode
    assert_in_delta 0.7, config.write_gate_noise_threshold
    assert_empty config.write_gate_ignore_patterns
    assert config.write_gate_check_files
  end

  def test_mode_reader_accepts_strings_and_yaml_false
    readers = HTM::Config::Readers

    assert_equal :off, readers.gate_mode(false)
    assert_equal :off, readers.gate_mode(nil)
    assert_equal :strict, readers.gate_mode(' Strict ')
    assert_equal :warn, readers.gate_mode(:warn)
  end

  def test_patterns_reader
    readers = HTM::Config::Readers

    assert_equal [/a, b/, /c/], readers.patterns(['a, b', /c/, ''])
    assert_equal [/a, b/], readers.patterns('a, b')
    assert_empty readers.patterns(nil)
    assert_raises(RegexpError) { readers.patterns(['(']) }
  end

  def test_valid_settings_pass
    assert_empty settings { it.mode = 'warn' }.validate_write_gate
  end

  def test_screen_refuses_a_mode_it_does_not_know
    error = assert_raises(HTM::ConfigurationError) { Gate.screen(PROSE, mode: :strct) }

    assert_match(/write_gate.mode must be one of: off, warn, strict \(got :strct\)/, error.message)
  end

  def test_an_unknown_mode_is_rejected
    error = assert_raises(StandardError) { settings { it.mode = :loud }.validate_settings! }

    assert_match(/write_gate.mode must be one of: off, warn, strict/, error.message)
  end

  def test_a_threshold_outside_zero_to_one_is_rejected
    error = assert_raises(StandardError) { settings { it.noise_threshold = 1.5 }.validate_settings! }

    assert_match(/write_gate.noise_threshold must be between 0 and 1/, error.message)
  end

  def test_an_invalid_ignore_pattern_is_rejected
    error = assert_raises(StandardError) { settings { it.ignore_patterns = ['('] }.validate_settings! }

    assert_match(/write_gate.ignore_patterns holds an invalid regular expression/, error.message)
  end

  private

  # A fresh config with its write_gate section changed by the block
  def settings
    HTM::Config.new.tap { yield it.write_gate }
  end
end
