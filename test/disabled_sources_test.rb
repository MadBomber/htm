# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# search.disabled_sources: the hybrid search sources left out of the fusion
# whatever the query has. The setting, and its effect on HTM#recall.
class DisabledSourcesTest < Minitest::Test
  include EntityTestSupport
  include ExactNeighbors

  # An embedding service that must not be asked
  module ForbiddenEmbedding
    def self.embed(_text) = raise('the query was embedded')
  end

  def setup
    super
    @htm  = HTM.new(robot_name: "disabled-sources-#{@marker}")
    @word = "quokka#{@marker.downcase}"
    @node = @htm.remember("The #{@word} sleeps in the afternoon #{@marker}")
  end

  def teardown
    HTM::Models::Robot.where(name: "disabled-sources-#{@marker}").delete if database_available? && @marker
    super
  end

  # the setting

  def test_no_source_is_disabled_by_default
    assert_empty HTM::Config.new.search_disabled_sources
  end

  def test_the_setting_is_a_list_of_names
    config = HTM::Config.new
    config.search.disabled_sources = %w[Tags vector tags]

    assert_equal %i[tags vector], config.search_disabled_sources
  end

  def test_the_environment_variable_form_is_comma_separated
    assert_equal %i[tags entities], HTM::Config::Readers.source_list('tags, entities')
    assert_empty HTM::Config::Readers.source_list(nil)
  end

  # recall

  def test_every_source_takes_part_by_default
    assert_equal %w[vector fulltext], sources_of(found.first)
  end

  def test_a_disabled_source_ranks_nothing
    HTM.configure { it.search.disabled_sources = [:fulltext] }

    # Rows from other tests may outrank this node by vector alone, so every row is checked
    rows = @htm.recall(@word, strategy: :hybrid, limit: 50, raw: true)

    refute_empty rows
    refute(rows.any? { sources_of(it).include?('fulltext') })
    assert(rows.all? { it['fulltext_rank'].nil? })
  end

  def test_a_disabled_vector_source_does_not_embed_the_query
    HTM.configure { it.search.disabled_sources = [:vector] }

    rows = long_term_memory.search_hybrid(query: @word, limit: 5, embedding_service: ForbiddenEmbedding)

    assert_equal([@node], rows.map { it['id'] })
    assert_equal %w[fulltext], sources_of(rows.first)
  end

  def test_a_disabled_tag_source_does_not_extract_the_query_tags
    asked = []
    HTM.configure do |config|
      config.tag_extractor = lambda { |text, _ontology|
        asked << text
        []
      }
      config.search.disabled_sources = [:tags]
    end

    found

    assert_empty asked
  end

  def test_every_source_disabled_finds_nothing
    HTM.configure { it.search.disabled_sources = %i[fulltext tags vector entities] }

    assert_empty long_term_memory.search_hybrid(query: @word, limit: 5, embedding_service: ForbiddenEmbedding)
  end

  def test_the_setting_is_part_of_the_cache_key
    with_everything = found
    HTM.configure { it.search.disabled_sources = [:vector] }

    assert_equal %w[vector fulltext], sources_of(with_everything.first)
    assert_equal %w[fulltext], sources_of(found.first)
  end

  private

  def long_term_memory = @htm.long_term_memory

  # @return [Array<Hash>] the rows hybrid recall gives for this test's word, its own node only
  def found = @htm.recall(@word, strategy: :hybrid, limit: 50, raw: true).select { it['id'] == @node }

  def sources_of(row) = row.fetch('sources')
end
