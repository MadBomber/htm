# frozen_string_literal: true

require "test_helper"

# Unit tests for the option objects and validator behind HTM's public API
# (HTM::Confirmation, HTM::Deletion, HTM::Settings, HTM::RecallQuery,
# HTM::InputValidator). None of them touch the database.
class RequestOptionsTest < Minitest::Test
  # ========================================
  # Confirmation
  # ========================================

  def test_confirmation_accepts_only_confirmed_symbol
    assert HTM::Confirmation.new(:confirmed).confirmed?
    [nil, false, true, "confirmed", :yes].each do |value|
      refute HTM::Confirmation.new(value).confirmed?, "#{value.inspect} should not confirm"
    end
  end

  def test_confirmation_require_raises_with_message
    error = assert_raises(ArgumentError) { HTM::Confirmation.new(nil).require!("nope") }

    assert_equal "nope", error.message
  end

  # ========================================
  # Deletion
  # ========================================

  def test_deletion_defaults_to_soft
    deletion = HTM::Deletion.build(soft: true, confirm: nil)

    assert deletion.soft
    refute deletion.permanent?
  end

  def test_deletion_permanent_requires_confirmation
    error = assert_raises(ArgumentError) { HTM::Deletion.build(soft: false, confirm: nil) }

    assert_equal "Permanent deletion requires confirm: :confirmed", error.message
    assert_raises(ArgumentError) { HTM::Deletion.build(soft: false, confirm: false) }
  end

  def test_deletion_permanent_with_confirmation
    assert HTM::Deletion.build(soft: false, confirm: :confirmed).permanent?
  end

  def test_deletion_rejects_unknown_option
    assert_raises(ArgumentError) { HTM::Deletion.build(soft: true, confirm: nil, hard: true) }
  end

  def test_deletion_round_trips_through_to_h
    deletion = HTM::Deletion.build(soft: false, confirm: :confirmed)

    assert_equal deletion, HTM::Deletion.build(**deletion.to_h)
  end

  # ========================================
  # Settings
  # ========================================

  def test_htm_new_lists_its_keywords
    keywords = HTM.instance_method(:initialize).parameters.select { it.first == :key }.map(&:last)

    assert_equal HTM::Settings.members, keywords
  end

  def test_settings_robot_name_given_or_generated
    assert_equal "bob", settings(robot_name: "bob").robot_name_or_generated
    assert_match(/\Arobot_\h{8}\z/, settings.robot_name_or_generated)
  end

  def test_settings_db_config_given_or_default
    config = { host: "db.example" }

    assert_same config, settings(db_config: config).db_config_or_default
  end

  def test_settings_rejects_unknown_option
    assert_raises(ArgumentError) { HTM::Settings.new(**SETTINGS, working_memory: 10) }
  end

  # ========================================
  # RecallQuery
  # ========================================

  def test_htm_recall_lists_its_keywords
    keywords = defined_method(HTM, :recall).parameters.select { it.first == :key }.map(&:last)

    assert_equal HTM::RecallQuery.members - [:topic], keywords
  end

  def test_recall_query_validates_options
    assert_raises(HTM::ValidationError) { recall_query("t", limit: 0) }
    assert_raises(HTM::ValidationError) { recall_query("t", strategy: :magic) }
    assert_raises(HTM::ValidationError) { recall_query("t", metadata: "x") }
    assert_raises(ArgumentError) { HTM::RecallQuery.build("t", **RECALL, bogus: 1) }
  end

  def test_recall_query_checked_normalizes_the_options_it_checks
    checked = HTM::RecallQuery.checked(HTM::RecallQuery::DEFAULTS.merge(include_history: 'yes', entity_match: 'ALL',
                                                                        entity_type: 'Person, work of art', min_confidence: '0.5'))

    assert_equal %i[time_axis as_of include_history status min_confidence entity_match entity_type rerank now
                    tags tag_match sources offset distinct embedding_service namespace session node_ids explain raw],
                 checked.keys
    assert_equal [false, false], checked.values_at(:explain, :raw)
    assert_equal [false, :all, %w[person work_of_art]], checked.values_at(:include_history, :entity_match, :entity_type)
    assert_in_delta 0.5, checked[:min_confidence]
    assert_raises(HTM::ValidationError) { HTM::RecallQuery.checked(HTM::RecallQuery::DEFAULTS.merge(entity_match: :most)) }
  end

  def test_recall_query_search_method_by_strategy
    assert_equal :search, recall_query("t", strategy: :vector).search_method
    assert_equal :search_fulltext, recall_query("t", strategy: :fulltext).search_method
    assert_equal :search_hybrid, recall_query("t", strategy: :hybrid).search_method
    assert_equal :search_with_relevance, recall_query("t", with_relevance: true).search_method
  end

  def test_recall_query_fulltext_kwargs_have_no_embedding_service
    kwargs = recall_query("pg", limit: 3, metadata: { a: 1 }).search_kwargs

    assert_equal %i[query limit filters], kwargs.keys
    assert_equal ["pg", 3], kwargs.values_at(:query, :limit)
    assert_equal({ a: 1 }, kwargs[:filters].metadata)
    assert_equal :event, kwargs[:filters].time_axis
  end

  def test_recall_query_semantic_kwargs_use_htm_embedding_service
    kwargs = recall_query("pg", strategy: :hybrid).search_kwargs

    assert_equal HTM, kwargs[:embedding_service]
  end

  def test_recall_query_relevance_kwargs_include_tags_and_service
    fulltext = recall_query("pg", with_relevance: true, query_tags: ["db"]).search_kwargs
    vector   = recall_query("pg", with_relevance: true, strategy: :vector).search_kwargs

    assert_equal ["db"], fulltext[:query_tags]
    assert fulltext.key?(:embedding_service)
    assert_nil fulltext[:embedding_service]
    assert_equal HTM, vector[:embedding_service]
  end

  def test_recall_query_search_calls_the_chosen_method
    memory = Minitest::Mock.new
    memory.expect(:search_fulltext, [{ 'content' => "x" }], query: "pg", limit: 20, filters: HTM::SearchFilters.none)

    assert_equal [{ 'content' => "x" }], recall_query("pg").search(memory)
    memory.verify
  end

  def test_recall_query_present
    nodes = [{ 'content' => "a" }, { 'content' => "b" }]

    assert_equal %w[a b], recall_query("t").present(nodes)
    assert_same nodes, recall_query("t", raw: true).present(nodes)
  end

  # ========================================
  # InputValidator
  # ========================================

  def test_remember_content_strips_and_validates
    assert_equal "hi", HTM::InputValidator.remember_content!("  hi \n")
    assert_raises(HTM::ValidationError) { HTM::InputValidator.remember_content!(nil) }
    assert_raises(HTM::ValidationError) { HTM::InputValidator.remember_content!("   ") }
    assert_raises(HTM::ValidationError) { HTM::InputValidator.remember_content!("x" * (HTM::MAX_VALUE_LENGTH + 1)) }
  end

  def test_tags_validation
    HTM::InputValidator.tags!(%w[database database:postgresql-17])

    assert_raises(HTM::ValidationError) { HTM::InputValidator.tags!("database") }
    assert_raises(HTM::ValidationError) { HTM::InputValidator.tags!(["Database"]) }
    assert_raises(HTM::ValidationError) { HTM::InputValidator.tags!([nil]) }
  end

  def test_array_validation
    assert_raises(HTM::ValidationError) { HTM::InputValidator.array!({}, "x") }
    assert_raises(HTM::ValidationError) { HTM::InputValidator.array!([1, 2], "x", max_size: 1) }
  end

  def test_positive_integer_validation
    HTM::InputValidator.positive_integer!(1, "n")

    [0, -1, 1.5, "1", nil].each do |value|
      assert_raises(HTM::ValidationError) { HTM::InputValidator.positive_integer!(value, "n") }
    end
  end

  def test_metadata_validation
    HTM::InputValidator.metadata!({ "a" => 1, b: 2 })

    assert_raises(HTM::ValidationError) { HTM::InputValidator.metadata!([]) }
    assert_raises(HTM::ValidationError) { HTM::InputValidator.metadata!({ 1 => "x" }) }
  end

  # HTM.new defaults
  SETTINGS = { working_memory_size: 128_000, robot_name: nil, db_config: nil,
               db_cache_size: 1000, db_cache_ttl: 300 }.freeze

  # HTM#recall defaults
  RECALL = { timeframe: nil, limit: 20, strategy: :fulltext, with_relevance: false,
             query_tags: [], raw: false, metadata: {} }.freeze

  private

  def settings(**) = HTM::Settings.new(**SETTINGS, **)

  def recall_query(topic, **) = HTM::RecallQuery.build(topic, **RECALL, **)
end
