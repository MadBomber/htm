# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'

# HTM::Loaders::FrontmatterPeople: a file's frontmatter authors become person
# entities of its first chunk
class FrontmatterPeopleTest < Minitest::Test
  include EntityTestSupport

  PEOPLE = HTM::Loaders::FrontmatterPeople

  def test_names_reads_a_name_a_list_and_hashes_each_once
    frontmatter = { 'author' => 'Ada Lovelace',
                    'authors' => ["Feiya Li", { 'name' => 'Sean Whalen' }, 'ada lovelace', '', 'they', 'x' * 30] }

    names = PEOPLE.names(frontmatter, keys: %w[author authors], max_length: 20)

    assert_equal ['Ada Lovelace', 'Feiya Li', 'Sean Whalen'], names
  end

  def test_names_reads_only_the_configured_keys
    assert_empty PEOPLE.names({ 'editors' => ['Ada Lovelace'] }, keys: %w[authors], max_length: 200)
    assert_empty PEOPLE.names(nil, keys: %w[authors], max_length: 200)
  end

  def test_a_loaded_file_links_its_authors_to_the_first_chunk
    HTM.configure { |config| config.entity.enabled = true }
    extract

    with_loaded_file(authors: [named('Sanjeev Ranade'), named('Feiya Li')]) do |chunks|
      first, second = chunks

      assert_equal [named('Feiya Li'), named('Sanjeev Ranade')], first.entities.map(&:name).sort
      assert_equal ['person'], first.entities.map(&:entity_type).uniq
      assert_empty second.entities
    end
  end

  def test_no_author_is_linked_while_entity_extraction_is_off
    HTM.configure { |config| config.entity.enabled = false }

    with_loaded_file(authors: [named('Sanjeev Ranade')]) do |chunks|
      assert_empty chunks.first.entities
      assert_nil HTM::Models::Entity.lookup(named('Sanjeev Ranade'))
    end
  end

  def test_rebuilding_the_first_chunk_keeps_its_authors
    HTM.configure { |config| config.entity.enabled = true }
    extract

    with_loaded_file(authors: [named('Sanjeev Ranade')]) do |chunks|
      first = chunks.first
      HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: first.id)

      assert_equal [named('Sanjeev Ranade')], first.entities.map(&:name)
      assert_empty PEOPLE.mentions(chunks.last)
    end
  end

  private

  # The extractor finds nothing, so only frontmatter people are linked
  def extract = HTM.configure { |config| config.entity_extractor = ->(_text, _existing) { [] } }

  # Loads a two-chunk file whose frontmatter names +authors+ and yields its
  # chunks in order
  def with_loaded_file(authors:)
    htm = HTM.new(robot_name: "frontmatter-#{@marker}")
    Dir.mktmpdir do |dir|
      path = File.join(dir, "#{@marker}.md")
      File.write(path, document(authors))
      htm.load_file(path)
      yield htm.nodes_from_file(path)
    ensure
      htm.unload_file(path)
      HTM::Models::FileSource.where(file_path: File.expand_path(path)).delete
    end
  end

  def document(authors)
    <<~MARKDOWN
      #{{ 'title' => 'A paper', 'authors' => authors }.to_yaml}---

      # Results #{@marker}

      #{'The first section says something. ' * 30}

      # Methods #{@marker}

      #{'The second section says something else. ' * 30}
    MARKDOWN
  end
end
