# frozen_string_literal: true

require_relative 'test_helper'

# The default tag prompt (HTM::Config::Builder)
class TagPromptTest < Minitest::Test
  def setup
    @config = HTM::Config.new
  end

  def test_the_prompt_asks_for_the_subject_and_allows_no_tags
    prompt = @config.build_tag_extraction_prompt('Hi! How are you?', [])

    ['SUBJECT, NOT FORM', 'NEVER tag the kind of text', 'Return 0-5 tags', 'return exactly NONE'].each { assert_includes prompt, it }
    assert_includes @config.build_tag_system_prompt, '0-5 classification paths'
    refute_match(/%\{|2-5/, prompt + @config.build_tag_system_prompt)
  end

  def test_the_prompt_has_technical_and_everyday_domains
    prompt = @config.build_tag_extraction_prompt('text', [])

    %w[database:relational:postgresql travel:camping health:fitness work:career-change].each { assert_includes prompt, it }
  end

  def test_existing_tags_are_offered_only_where_they_fit
    prompt = @config.build_tag_extraction_prompt('text', ['music:jazz'])

    assert_includes prompt, 'Existing taxonomy paths: music:jazz'
    assert_includes prompt, 'do not force the text into this list'
  end
end
