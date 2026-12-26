# frozen_string_literal: true

require "test_helper"

class TagServiceTest < Minitest::Test
  def setup
    # Reset circuit breaker before each test
    HTM::TagService.reset_circuit_breaker!

    # Store original extractor
    @original_extractor = HTM.configuration.tag_extractor

    # Configure HTM with mock tag extractor for tests
    HTM.configure do |config|
      config.job.backend = :inline
      config.tag_extractor = lambda { |text, _ontology|
        # Simple mock that extracts "tags" based on keywords
        tags = []
        tags << "database:postgresql" if text.to_s.downcase.include?("postgresql")
        tags << "database:sql" if text.to_s.downcase.include?("sql")
        tags << "programming:ruby" if text.to_s.downcase.include?("ruby")
        tags << "ai:llm" if text.to_s.downcase.include?("llm")
        tags
      }
    end
  end

  def teardown
    HTM.configuration.tag_extractor = @original_extractor
    HTM::TagService.reset_circuit_breaker!
    reset_htm_configuration
  end

  # Tests for valid_tag?
  def test_valid_tag_format
    assert HTM::TagService.valid_tag?("database")
    assert HTM::TagService.valid_tag?("database:postgresql")
    assert HTM::TagService.valid_tag?("ai:llm:embeddings")
    assert HTM::TagService.valid_tag?("web-development:frontend:react")
  end

  def test_invalid_tag_format_uppercase
    refute HTM::TagService.valid_tag?("Database")
  end

  def test_invalid_tag_format_space
    refute HTM::TagService.valid_tag?("data base")
  end

  def test_invalid_tag_format_underscore
    refute HTM::TagService.valid_tag?("database_sql")
  end

  def test_invalid_tag_format_embedded_newline
    refute HTM::TagService.valid_tag?("ai\nNOT A TAG!!")
    refute HTM::TagService.valid_tag?("database\n")
  end

  def test_invalid_tag_format_empty
    refute HTM::TagService.valid_tag?("")
  end

  def test_invalid_tag_format_nil
    refute HTM::TagService.valid_tag?(nil)
  end

  def test_tag_with_numbers
    assert HTM::TagService.valid_tag?("web3")
    assert HTM::TagService.valid_tag?("html5:canvas")
    assert HTM::TagService.valid_tag?("es2015:modules")
  end

  def test_tag_with_hyphens
    assert HTM::TagService.valid_tag?("machine-learning")
    assert HTM::TagService.valid_tag?("natural-language-processing:nlp")
  end

  def test_max_depth_validation
    # Max depth is 4 levels (3 colons)
    assert HTM::TagService.valid_tag?("a:b:c:d")  # 4 levels - valid (3 colons)
    refute HTM::TagService.valid_tag?("a:b:c:d:e")  # 5 levels - invalid (4 colons)
  end

  def test_self_containment_rejected
    # Root == Leaf is rejected
    refute HTM::TagService.valid_tag?("database:sql:database")
  end

  def test_duplicate_segments_rejected
    # Duplicate segments in path are rejected
    refute HTM::TagService.valid_tag?("a:b:a")
    refute HTM::TagService.valid_tag?("sql:query:sql")
  end

  # Tests for extract
  def test_extract_returns_array
    tags = HTM::TagService.extract("PostgreSQL is a great database")

    assert_kind_of Array, tags
  end

  def test_extract_with_matching_content
    tags = HTM::TagService.extract("I love using PostgreSQL and Ruby together")

    assert_includes tags, "database:postgresql"
    assert_includes tags, "programming:ruby"
  end

  def test_extract_with_empty_content
    # Configure to return empty array for empty content
    HTM.configure do |config|
      config.job.backend = :inline
      config.tag_extractor = ->(_text, _ontology) { [] }
    end

    tags = HTM::TagService.extract("")

    assert_kind_of Array, tags
    assert_empty tags
  end

  def test_parse_tags_reads_none_as_no_tags
    ["NONE", "none", "None.", "`NONE`\n", ["NONE"], ["", "none"]].each do |reply|
      assert_empty HTM::TagService.parse_tags(reply), reply.inspect
    end
    assert_equal ["family:parenting", "none:left"], HTM::TagService.parse_tags("NONE\nfamily:parenting\nnone:left")
  end

  def test_extract_with_existing_ontology
    existing = ["database:postgresql", "database:mysql"]
    tags = HTM::TagService.extract("PostgreSQL query optimization", existing_ontology: existing)

    assert_kind_of Array, tags
  end

  # Tests for parse_tags
  def test_parse_tags_from_array
    result = HTM::TagService.parse_tags(["database", "programming:ruby"])

    assert_equal ["database", "programming:ruby"], result
  end

  def test_parse_tags_from_string
    result = HTM::TagService.parse_tags("database\nprogramming:ruby")

    assert_equal ["database", "programming:ruby"], result
  end

  def test_parse_tags_strips_whitespace
    result = HTM::TagService.parse_tags(["  database  ", "  ruby  "])

    assert_equal %w[database ruby], result
  end

  def test_parse_tags_rejects_empty_strings
    result = HTM::TagService.parse_tags(["database", "", "ruby"])

    assert_equal %w[database ruby], result
  end

  def test_parse_tags_raises_on_invalid_type
    assert_raises(HTM::TagError) do
      HTM::TagService.parse_tags(12_345)
    end
  end

  # Tests for validate_and_filter_tags
  def test_validate_and_filter_tags_accepts_valid
    result = HTM::TagService.validate_and_filter_tags(["database", "ai:llm"])

    assert_equal ["database", "ai:llm"], result
  end

  def test_validate_and_filter_tags_rejects_multiline_tag
    result = HTM::TagService.validate_and_filter_tags(["database:postgresql", "ai\nNOT A TAG!!"])

    assert_equal ["database:postgresql"], result
  end

  def test_validate_and_filter_tags_rejects_invalid_format
    result = HTM::TagService.validate_and_filter_tags(%w[Database valid-tag])

    assert_equal ["valid-tag"], result
  end

  def test_validate_and_filter_tags_rejects_too_deep
    result = HTM::TagService.validate_and_filter_tags(["a:b:c:d:e", "valid"])

    assert_equal ["valid"], result
  end

  def test_validate_and_filter_tags_removes_duplicates
    result = HTM::TagService.validate_and_filter_tags(%w[database database ruby])

    assert_equal %w[database ruby], result
  end

  # Tests for singularization
  def test_singularize_tag_levels_converts_plurals
    result = HTM::TagService.singularize_tag_levels("users:frameworks:models")

    assert_equal "user:framework:model", result
  end

  def test_singularize_tag_levels_preserves_singular
    result = HTM::TagService.singularize_tag_levels("user:framework:model")

    assert_equal "user:framework:model", result
  end

  def test_singularize_tag_levels_handles_single_level
    assert_equal "database", HTM::TagService.singularize_tag_levels("databases")
    assert_equal "user", HTM::TagService.singularize_tag_levels("users")
  end

  def test_singularize_tag_levels_mixed
    result = HTM::TagService.singularize_tag_levels("api:endpoints:user")

    assert_equal "api:endpoint:user", result
  end

  def test_singularize_tag_levels_preserves_proper_nouns
    # Rails, MkDocs, etc. should NOT be singularized
    assert_equal "programming:ruby:rails", HTM::TagService.singularize_tag_levels("programming:ruby:rails")
    assert_equal "documentation:mkdocs", HTM::TagService.singularize_tag_levels("documentation:mkdocs")
    assert_equal "devops:kubernetes", HTM::TagService.singularize_tag_levels("devops:kubernetes")
  end

  def test_singularize_tag_levels_preserves_ics_words
    # Words ending in -ics are usually singular (analytics, robotics, etc.)
    assert_equal "ai:robotics", HTM::TagService.singularize_tag_levels("ai:robotics")
    assert_equal "data:analytics", HTM::TagService.singularize_tag_levels("data:analytics")
    assert_equal "religion:ethics", HTM::TagService.singularize_tag_levels("religion:ethics")
  end

  def test_singularize_tag_levels_preserves_sis_words
    # Words ending in -sis are singular medical and scientific terms
    assert_equal "medicine:necropsis", HTM::TagService.singularize_tag_levels("medicine:necropsis")
    assert_equal "hematology:dyserythropoiesis", HTM::TagService.singularize_tag_levels("hematology:dyserythropoiesis")
    assert_equal "medicine:diagnosis", HTM::TagService.singularize_tag_levels("medicine:diagnosis")
    assert_equal "biology:cell-mitosis", HTM::TagService.singularize_tag_levels("biology:cell-mitosis")
  end

  def test_singularize_tag_levels_preserves_ous_words
    # Words ending in -ous are adjectives, not plurals
    assert_equal "victory:victorious", HTM::TagService.singularize_tag_levels("victory:victorious")
    assert_equal "state:precious", HTM::TagService.singularize_tag_levels("state:precious")
  end

  def test_validate_and_filter_normalizes_plurals
    result = HTM::TagService.validate_and_filter_tags(["users:preferences", "frameworks:components"])

    # rails is a proper noun and should be preserved
    assert_equal ["user:preference", "framework:component"], result
  end

  def test_names_written_with_inner_capitals_in_the_content_stay_plural
    content = "AlchemyCMS sites can call ActiveAgents and active_jobs from Rails."
    tags = %w[web:cms:alchemycms ai:activeagents ruby:active-jobs web:frameworks]

    assert_equal %w[web:cms:alchemycms ai:activeagents ruby:active-jobs web:framework],
                 HTM::TagService.validate_and_filter_tags(tags, content: content)
  end

  def test_proper_plurals_collects_camel_case_acronym_and_snake_case_names
    names = HTM::TagService.proper_plurals("AlchemyCMS, ActiveAgents, DNS, active_jobs, Users and frameworks")

    assert_equal %w[activeagents activejobs alchemycms dns], names.sort
  end

  def test_suffixes_that_are_never_plural_endings_are_kept
    assert_equal "web:alchemycms", HTM::TagService.singularize_tag_levels("web:alchemycms")
    assert_equal "js:nextjs", HTM::TagService.singularize_tag_levels("js:nextjs")
    assert_equal "cloud:saas", HTM::TagService.singularize_tag_levels("cloud:saas")
  end

  def test_fixed_plural_phrases_and_operating_systems_are_kept
    assert_equal "law:civil-rights", HTM::TagService.singularize_tag_levels("law:civil-rights")
    assert_equal "os:chromeos", HTM::TagService.singularize_tag_levels("os:chromeos")
    assert_equal "ml:mlops", HTM::TagService.singularize_tag_levels("ml:mlops")
    assert_equal "media:video", HTM::TagService.singularize_tag_levels("media:videos")
    assert_equal "biology:organism", HTM::TagService.singularize_tag_levels("biology:organisms")
  end

  # Tests for parse_hierarchy
  def test_parse_hierarchy_single_level
    result = HTM::TagService.parse_hierarchy("database")

    assert_equal "database", result[:full]
    assert_equal "database", result[:root]
    assert_nil result[:parent]
    assert_equal ["database"], result[:levels]
    assert_equal 1, result[:depth]
  end

  def test_parse_hierarchy_two_levels
    result = HTM::TagService.parse_hierarchy("database:postgresql")

    assert_equal "database:postgresql", result[:full]
    assert_equal "database", result[:root]
    assert_equal "database", result[:parent]
    assert_equal %w[database postgresql], result[:levels]
    assert_equal 2, result[:depth]
  end

  def test_parse_hierarchy_three_levels
    result = HTM::TagService.parse_hierarchy("ai:llm:embeddings")

    assert_equal "ai:llm:embeddings", result[:full]
    assert_equal "ai", result[:root]
    assert_equal "ai:llm", result[:parent]
    assert_equal %w[ai llm embeddings], result[:levels]
    assert_equal 3, result[:depth]
  end

  # Test max_depth (now configurable via HTM.configuration.max_tag_depth)
  def test_max_depth_default
    assert_equal 4, HTM::TagService.max_depth
  end

  def test_tag_format_constant
    assert HTM::TagService::TAG_FORMAT.is_a?(Regexp)
    assert "valid-tag".match?(HTM::TagService::TAG_FORMAT)
    assert "a:b:c".match?(HTM::TagService::TAG_FORMAT)
    refute "Invalid".match?(HTM::TagService::TAG_FORMAT)
  end

  # Circuit breaker tests

  def test_circuit_breaker_exists
    breaker = HTM::TagService.circuit_breaker

    assert_kind_of HTM::CircuitBreaker, breaker
    assert_equal 'tag_service', breaker.name
  end

  def test_circuit_breaker_opens_after_failures
    HTM.configure do |config|
      config.job.backend = :inline
      config.tag_extractor = lambda { |_text, _ontology|
        raise StandardError, "API unavailable"
      }
    end

    # Trigger failures up to threshold (errors wrapped in TagError)
    5.times do
      assert_raises(HTM::TagError) do
        HTM::TagService.extract("test content")
      end
    end

    # Next call should fail fast with CircuitBreakerOpenError
    assert_raises(HTM::CircuitBreakerOpenError) do
      HTM::TagService.extract("test content")
    end
  end

  def test_circuit_breaker_can_be_reset
    HTM.configure do |config|
      config.job.backend = :inline
      config.tag_extractor = lambda { |_text, _ontology|
        raise StandardError, "API unavailable"
      }
    end

    # Open the circuit (errors wrapped in TagError)
    5.times do
      assert_raises(HTM::TagError) do
        HTM::TagService.extract("test")
      end
    end

    # Reset circuit breaker
    HTM::TagService.reset_circuit_breaker!

    # Should allow calls again (will fail but not with circuit breaker error)
    assert_raises(HTM::TagError) do
      HTM::TagService.extract("test")
    end
  end

  def test_extract_raises_tag_error_for_invalid_response_type
    HTM.configure do |config|
      config.job.backend = :inline
      config.tag_extractor = ->(_text, _ontology) { 12_345 }
    end

    error = assert_raises(HTM::TagError) do
      HTM::TagService.extract("test content")
    end
    assert_match(/Array or String/, error.message)
  end

  def test_tag_problem_names_each_rejection
    assert_nil HTM::TagService.tag_problem("database:postgresql")
    assert_equal "Invalid tag format", HTM::TagService.tag_problem("Bad Tag!")
    assert_match(/exceeds max/, HTM::TagService.tag_problem("a:b:c:d:e:f:g:h:i:j:k"))
  end

  def test_hierarchy_problem_detects_self_containment_and_duplicates
    assert_nil HTM::TagService.hierarchy_problem(%w[ai llm])
    assert_equal "Self-containment detected (root == leaf)", HTM::TagService.hierarchy_problem(%w[ai llm ai])
    assert_equal "Duplicate segment in hierarchy", HTM::TagService.hierarchy_problem(%w[ai llm llm])
  end

  def test_singular_words_in_us_and_is_are_not_cut
    %w[strabismus chronic-prostatitis gingivitis lupus fetus hippocampus pelvis cannabis brain-gut-microbiome-axis
       antibiotic-prophylaxis diagnosis virus].each do |word|
      assert_equal "health:#{word}", HTM::TagService.singularize_tag_levels("health:#{word}")
    end
  end

  def test_plurals_in_us_and_is_are_made_singular
    { "menus" => "menu", "gpus" => "gpu", "rest-apis" => "rest-api", "taxis" => "taxi", "wikis" => "wiki" }.each do |plural, singular|
      assert_equal singular, HTM::TagService.singularize_level(plural)
    end
  end

  def test_plural_candidate_skips_names_and_singular_endings
    assert HTM::TagService.plural_candidate?("users")
    refute HTM::TagService.plural_candidate?("analytics")
    refute HTM::TagService.plural_candidate?("diagnosis")
    refute HTM::TagService.plural_candidate?("nextjs")
    refute HTM::TagService.plural_candidate?("us")
    refute HTM::TagService.plural_candidate?("user")
    refute HTM::TagService.plural_candidate?("active-jobs", keep: ["activejobs"])
  end
end
