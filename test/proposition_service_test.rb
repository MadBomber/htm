# frozen_string_literal: true

require "test_helper"

class PropositionServiceTest < Minitest::Test
  def setup
    # Reset circuit breaker before each test
    HTM::PropositionService.reset_circuit_breaker!

    # Store original extractor
    @original_extractor = HTM.configuration.proposition_extractor

    # Configure HTM with mock proposition extractor for tests
    HTM.configure do |config|
      config.job.backend = :inline
      config.proposition_extractor = lambda { |text|
        # Simple mock that returns propositions based on content
        if text.to_s.downcase.include?("neil armstrong")
          [
            "Neil Armstrong was an astronaut.",
            "Neil Armstrong walked on the Moon in 1969.",
            "Neil Armstrong was the first person to walk on the Moon."
          ]
        elsif text.to_s.downcase.include?("postgresql")
          [
            "PostgreSQL is a database.",
            "PostgreSQL supports vector search."
          ]
        else
          []
        end
      }
    end
  end

  def teardown
    HTM.configuration.proposition_extractor = @original_extractor
    HTM::PropositionService.reset_circuit_breaker!
    reset_htm_configuration
  end

  # Tests for extract
  def test_extract_returns_array
    propositions = HTM::PropositionService.extract("Neil Armstrong walked on the Moon.")

    assert_kind_of Array, propositions
  end

  def test_extract_with_matching_content
    propositions = HTM::PropositionService.extract("Neil Armstrong became the first person to walk on the Moon.")

    assert_includes propositions, "Neil Armstrong was an astronaut."
    assert_includes propositions, "Neil Armstrong walked on the Moon in 1969."
    assert_includes propositions, "Neil Armstrong was the first person to walk on the Moon."
  end

  def test_extract_with_no_propositions
    # Configure to return empty array
    HTM.configure do |config|
      config.job.backend = :inline
      config.proposition_extractor = ->(_text) { [] }
    end

    propositions = HTM::PropositionService.extract("Some random text")

    assert_kind_of Array, propositions
    assert_empty propositions
  end

  # Tests for parse_propositions
  def test_parse_propositions_from_array
    result = HTM::PropositionService.parse_propositions([
                                                          "Neil Armstrong was an astronaut.",
                                                          "The Moon is Earth's only natural satellite."
                                                        ])

    assert_equal [
      "Neil Armstrong was an astronaut.",
      "The Moon is Earth's only natural satellite."
    ], result
  end

  def test_parse_propositions_from_string
    result = HTM::PropositionService.parse_propositions(
      "Neil Armstrong was an astronaut.\nThe Moon is Earth's satellite."
    )

    assert_equal [
      "Neil Armstrong was an astronaut.",
      "The Moon is Earth's satellite."
    ], result
  end

  def test_parse_propositions_removes_bullet_points
    result = HTM::PropositionService.parse_propositions(
      "- Neil Armstrong was an astronaut.\n- The Moon is far away."
    )

    assert_equal [
      "Neil Armstrong was an astronaut.",
      "The Moon is far away."
    ], result
  end

  def test_parse_propositions_removes_numbered_lists
    result = HTM::PropositionService.parse_propositions(
      "1. Neil Armstrong was an astronaut.\n2. The Moon is far away."
    )

    assert_equal [
      "Neil Armstrong was an astronaut.",
      "The Moon is far away."
    ], result
  end

  def test_parse_propositions_strips_whitespace
    result = HTM::PropositionService.parse_propositions([
                                                          "  Neil Armstrong was an astronaut.  ",
                                                          "  The Moon is Earth's satellite.  "
                                                        ])

    assert_equal [
      "Neil Armstrong was an astronaut.",
      "The Moon is Earth's satellite."
    ], result
  end

  def test_parse_propositions_rejects_empty_strings
    result = HTM::PropositionService.parse_propositions([
                                                          "Neil Armstrong was an astronaut.",
                                                          "",
                                                          "The Moon is far away."
                                                        ])

    assert_equal [
      "Neil Armstrong was an astronaut.",
      "The Moon is far away."
    ], result
  end

  def test_parse_propositions_raises_on_invalid_type
    assert_raises(HTM::PropositionError) do
      HTM::PropositionService.parse_propositions(12_345)
    end
  end

  def test_extract_of_a_reply_that_found_nothing_is_empty
    ["NONE", "- none.", "Nothing to extract — the text contains only questions about the weekend.",
     ["There are no extractable facts in the text."]].each do |reply|
      HTM.configuration.proposition_extractor = ->(_text) { reply }

      assert_empty HTM::PropositionService.extract("How was your weekend?"), reply.inspect
    end
  end

  def test_extract_keeps_facts_that_resemble_a_non_answer
    facts = ["There are no backups of the staging database.", "The report contains only questions from customers."]
    HTM.configuration.proposition_extractor = ->(_text) { "Here are the propositions I found:\n- #{facts.join("\n- ")}" }

    assert_equal facts, HTM::PropositionService.extract("The staging database and the report.")
  end

  # Tests for validate_and_filter_propositions
  def test_validate_and_filter_propositions_accepts_valid
    result = HTM::PropositionService.validate_and_filter_propositions([
                                                                        "Neil Armstrong was an astronaut.",
                                                                        "The Apollo 11 mission occurred in 1969."
                                                                      ])

    assert_equal [
      "Neil Armstrong was an astronaut.",
      "The Apollo 11 mission occurred in 1969."
    ], result
  end

  def test_validate_and_filter_propositions_rejects_too_short
    result = HTM::PropositionService.validate_and_filter_propositions([
                                                                        "Hi",  # Too short (< 10 chars)
                                                                        "Neil Armstrong was an astronaut."
                                                                      ])

    assert_equal ["Neil Armstrong was an astronaut."], result
  end

  def test_validate_and_filter_propositions_rejects_no_content
    result = HTM::PropositionService.validate_and_filter_propositions([
                                                                        "123 456 789",  # No alphabetic content
                                                                        "Neil Armstrong was an astronaut."
                                                                      ])

    assert_equal ["Neil Armstrong was an astronaut."], result
  end

  def test_validate_and_filter_propositions_removes_duplicates
    result = HTM::PropositionService.validate_and_filter_propositions([
                                                                        "Neil Armstrong was an astronaut.",
                                                                        "Neil Armstrong was an astronaut.",
                                                                        "The Moon is far away."
                                                                      ])

    assert_equal [
      "Neil Armstrong was an astronaut.",
      "The Moon is far away."
    ], result
  end

  # Tests for valid_proposition?
  def test_valid_proposition_accepts_normal_text
    assert HTM::PropositionService.valid_proposition?("Neil Armstrong was an astronaut.")
    assert HTM::PropositionService.valid_proposition?("PostgreSQL supports vector search via pgvector.")
  end

  def test_valid_proposition_rejects_nil
    refute HTM::PropositionService.valid_proposition?(nil)
  end

  def test_valid_proposition_rejects_empty
    refute HTM::PropositionService.valid_proposition?("")
  end

  def test_valid_proposition_rejects_too_short
    refute HTM::PropositionService.valid_proposition?("Hi")
  end

  def test_valid_proposition_rejects_no_letters
    refute HTM::PropositionService.valid_proposition?("123 456 789 000")
  end

  # Test config-based length accessors
  def test_min_length_from_config
    assert_equal 10, HTM::PropositionService.min_length
  end

  def test_max_length_from_config
    assert_equal 1000, HTM::PropositionService.max_length
  end

  def test_min_words_from_config
    assert_equal 5, HTM::PropositionService.min_words
  end

  # Circuit breaker tests
  def test_circuit_breaker_exists
    breaker = HTM::PropositionService.circuit_breaker

    assert_kind_of HTM::CircuitBreaker, breaker
    assert_equal 'proposition_service', breaker.name
  end

  def test_circuit_breaker_uses_configured_thresholds
    HTM.configuration.circuit_breaker.failure_threshold = 2
    HTM.configuration.circuit_breaker.reset_timeout = 5
    HTM::PropositionService.instance_variable_set(:@circuit_breaker, nil)

    stats = HTM::PropositionService.circuit_breaker.stats

    assert_equal 2, stats[:failure_threshold]
    assert_equal 5, stats[:reset_timeout]
  ensure
    HTM::PropositionService.instance_variable_set(:@circuit_breaker, nil)
  end

  def test_circuit_breaker_opens_after_failures
    HTM.configure do |config|
      config.job.backend = :inline
      config.proposition_extractor = lambda { |_text|
        raise StandardError, "API unavailable"
      }
    end

    # Trigger failures up to threshold (errors wrapped in PropositionError)
    5.times do
      assert_raises(HTM::PropositionError) do
        HTM::PropositionService.extract("test content")
      end
    end

    # Next call should fail fast with CircuitBreakerOpenError
    assert_raises(HTM::CircuitBreakerOpenError) do
      HTM::PropositionService.extract("test content")
    end
  end

  def test_circuit_breaker_can_be_reset
    HTM.configure do |config|
      config.job.backend = :inline
      config.proposition_extractor = lambda { |_text|
        raise StandardError, "API unavailable"
      }
    end

    # Open the circuit (errors wrapped in PropositionError)
    5.times do
      assert_raises(HTM::PropositionError) do
        HTM::PropositionService.extract("test")
      end
    end

    # Reset circuit breaker
    HTM::PropositionService.reset_circuit_breaker!

    # Should allow calls again (will fail but not with circuit breaker error)
    assert_raises(HTM::PropositionError) do
      HTM::PropositionService.extract("test")
    end
  end

  def test_extract_raises_proposition_error_for_invalid_response_type
    HTM.configure do |config|
      config.job.backend = :inline
      config.proposition_extractor = ->(_text) { 12_345 }
    end

    error = assert_raises(HTM::PropositionError) do
      HTM::PropositionService.extract("test content")
    end
    assert_match(/Array or String/, error.message)
  end

  def test_rejection_reason_names_each_rejection
    service = HTM::PropositionService

    assert_nil service.rejection_reason("Neil Armstrong walked on the Moon.")
    assert_equal :too_short, service.rejection_reason("Too short")
    assert_equal :too_long, service.rejection_reason("word " * 300)
    assert_equal :no_words, service.rejection_reason("12 34 56 78 90 !!")
    assert_equal :few_words, service.rejection_reason("Supercalifragilistic")
    assert_equal :meta_response, service.rejection_reason("Please provide the text to analyze.")
    assert_equal :non_answer, service.rejection_reason("Nothing to extract - the text contains only questions.")
  end

  def test_keep_proposition_returns_false_for_rejected_text
    assert HTM::PropositionService.keep_proposition?("Neil Armstrong walked on the Moon.")
    refute HTM::PropositionService.keep_proposition?("Please provide the text to analyze.")
  end
  # Tests for extraction with context

  def test_extract_gives_the_context_to_an_extractor_that_takes_one
    seen = nil
    HTM.configuration.proposition_extractor = lambda { |_text, context|
      seen = context
      ["Neil Armstrong walked on the Moon in 1969."]
    }
    context = { preceding_context: "Apollo 11 landed.", observed_on: Time.utc(2026, 12, 15) }

    assert_equal ["Neil Armstrong walked on the Moon in 1969."], HTM::PropositionService.extract("He walked on it.", context:)
    assert_equal context, seen
  end

  def test_extract_calls_a_one_argument_extractor_without_the_context
    HTM.configuration.proposition_extractor = ->(text) { ["#{text} walked on the Moon in 1969."] }

    assert_equal ["Neil Armstrong walked on the Moon in 1969."],
                 HTM::PropositionService.extract("Neil Armstrong", context: { preceding_context: "Apollo 11 landed." })
  end

  def test_extract_returns_texts_without_their_speaker_markers
    HTM.configuration.proposition_extractor = ->(_text) { "- [speaker: User] The user moved the invoices to the new API." }

    assert_equal ["The user moved the invoices to the new API."], HTM::PropositionService.extract("We did that.")
  end

  def test_extract_attributed_returns_each_proposition_with_its_speaker
    HTM.configuration.proposition_extractor = lambda { |_text|
      <<~REPLY
        - [speaker: assistant] The assistant suggested moving the invoices to the new API.
        - [speaker: user] The user said that the billing runs on Stripe.
        - The billing export is a nightly job.
      REPLY
    }

    propositions = HTM::PropositionService.extract_attributed("a conversation")

    assert_equal ["assistant", "user", nil], propositions.map(&:speaker)
    assert_equal "The billing export is a nightly job.", propositions.last.text
  end

  def test_extract_attributed_uses_the_context_speaker_for_unmarked_propositions
    HTM.configuration.proposition_extractor = lambda { |_text|
      ["The user moved the invoices to the new API.", "[speaker: assistant] The assistant suggested a rollback of the change."]
    }

    propositions = HTM::PropositionService.extract_attributed("We did that.", context: { speaker: "User" })

    assert_equal %w[user assistant], propositions.map(&:speaker)
  end

  def test_extract_attributed_wraps_an_extractor_failure
    HTM.configuration.proposition_extractor = ->(_text) { raise "model offline" }

    error = assert_raises(HTM::PropositionError) { HTM::PropositionService.extract_attributed("test content") }
    assert_match(/model offline/, error.message)
  end

  def test_htm_extract_propositions_passes_its_keywords_as_context
    seen = nil
    HTM.configuration.proposition_extractor = lambda { |_text, context|
      seen = context
      ["[speaker: user] The user moved the invoices on December 14, 2026."]
    }

    propositions = HTM.extract_propositions("We did that yesterday.", preceding_context: "Assistant: move the invoices.",
                                                                      observed_on: "2026-12-15", speaker: "user")

    assert_equal ["The user moved the invoices on December 14, 2026."], propositions
    assert_equal({ preceding_context: "Assistant: move the invoices.", observed_on: "2026-12-15", speaker: "user" }, seen)
  end

  # Tests for call_extractor and takes_context?

  def test_takes_context_reads_the_extractor_parameters
    service = HTM::PropositionService

    refute service.takes_context?(->(text) { text })
    assert service.takes_context?(->(text, context) { [text, context] })
    assert service.takes_context?(->(text, context = {}) { [text, context] })
    assert service.takes_context?(->(*args) { args })
    refute service.takes_context?(->(text, limit: 1) { [text, limit] })
    assert service.takes_context?(proc { |text, context| [text, context] })
  end

  def test_takes_context_reads_the_call_method_of_an_object
    one = Class.new { def call(text) = [text] }.new
    two = Class.new { def call(text, context = {}) = [text, context] }.new

    refute HTM::PropositionService.takes_context?(one)
    assert HTM::PropositionService.takes_context?(two)
    assert HTM::PropositionService.takes_context?(two.method(:call))
  end

  def test_call_extractor_passes_what_the_extractor_takes
    service = HTM::PropositionService

    assert_equal ["text"], service.call_extractor(->(text) { [text] }, "text", { speaker: "user" })
    assert_equal ["text", { speaker: "user" }],
                 service.call_extractor(->(text, context) { [text, context] }, "text", { speaker: "user" })
  end

  # Tests for speakers

  def test_normalize_speaker_trims_and_lowercases
    assert_equal "user", HTM::PropositionService.normalize_speaker("  User ")
    assert_equal "alice chen", HTM::PropositionService.normalize_speaker("Alice Chen")
    assert_equal "assistant", HTM::PropositionService.normalize_speaker(:assistant)
  end

  def test_normalize_speaker_is_nil_when_nobody_is_named
    [nil, "", "  ", "none", "Unknown", "(unknown)", "N/A"].each do |name|
      assert_nil HTM::PropositionService.normalize_speaker(name), "for #{name.inspect}"
    end
  end

  def test_context_speaker_reads_either_key
    assert_equal "user", HTM::PropositionService.context_speaker(speaker: "User")
    assert_equal "user", HTM::PropositionService.context_speaker("speaker" => "user")
    assert_nil HTM::PropositionService.context_speaker({})
    assert_nil HTM::PropositionService.context_speaker(nil)
  end

  def test_attribute_splits_the_marker_from_the_text
    proposition = HTM::PropositionService.attribute("[speaker: Assistant]  The assistant suggested a rollback.")

    assert_equal "The assistant suggested a rollback.", proposition.text
    assert_equal "assistant", proposition.speaker
  end

  def test_attribute_without_a_marker_uses_the_default_speaker
    assert_equal ["Billing runs on Stripe.", nil], HTM::PropositionService.attribute(" Billing runs on Stripe. ").to_h.values
    assert_equal "user", HTM::PropositionService.attribute("Billing runs on Stripe.", default_speaker: "user").speaker
  end

  def test_attribute_with_an_empty_marker_uses_the_default_speaker
    proposition = HTM::PropositionService.attribute("[speaker: unknown] Billing runs on Stripe.", default_speaker: "user")

    assert_equal ["Billing runs on Stripe.", "user"], [proposition.text, proposition.speaker]
  end

  def test_attribute_leaves_other_brackets_in_the_text
    text = "[RFC 9110] defines the semantics of HTTP."

    assert_equal [text, nil], HTM::PropositionService.attribute(text).to_h.values
  end

  def test_attribute_all_drops_invalid_and_repeated_texts
    propositions = HTM::PropositionService.attribute_all(
      ["[speaker: user] The user moved the invoices to the new API.", "[speaker: user] Too short",
       "The user moved the invoices to the new API.", "Please provide the text to analyze for me."]
    )

    assert_equal([["The user moved the invoices to the new API.", "user"]], propositions.map { [it.text, it.speaker] })
  end
end
