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

  def test_validate_and_filter_tags_keeps_the_words_as_they_are
    tags = %w[health:arthritis health:lupus web:frameworks web:alchemycms law:civil-rights user:preference]

    assert_equal tags, HTM::TagService.validate_and_filter_tags(tags)
  end

  def test_hierarchy_problem_detects_self_containment_and_duplicates
    assert_nil HTM::TagService.hierarchy_problem(%w[ai llm])
    assert_equal "Self-containment detected (root == leaf)", HTM::TagService.hierarchy_problem(%w[ai llm ai])
    assert_equal "Duplicate segment in hierarchy", HTM::TagService.hierarchy_problem(%w[ai llm llm])
  end
end
