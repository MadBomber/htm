# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'
require_relative '../db/migrate/00011_strip_frontmatter_from_chunks'

# Migration 00011 removes the frontmatter MarkdownLoader used to copy into
# the first chunk of each file, and clears what was derived from that text.
class StripFrontmatterMigrationTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks

    @run = SecureRandom.hex(6)
    @source = HTM::Models::FileSource.create(file_path: "/tmp/strip_fm_#{@run}.md")
    @nodes = []
  end

  def teardown
    return unless database_available? && @source

    ids = @nodes.map(&:id)
    HTM.db[:node_relationships].where(Sequel.|({ source_id: ids }, { target_id: ids })).delete
    HTM.db[:node_tags].where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    HTM.db[:tags].where(name: "fm#{@run}").delete
    @source.destroy
  end

  def test_strips_the_block_and_clears_derived_data
    body = "First paragraph #{@run}.\n\nSecond."
    chunk = node("---\ntitle: A study.\nurl: https://example.org\n---\n\n#{body}", position: 0, embedding: [0.5, 0.25])
    other = node("Another chunk #{@run}.", position: 1)
    tag_node(chunk)
    HTM.db[:node_relationships].insert(source_id: chunk.id, target_id: other.id, rel_type: 'related_to', weight: 0.5,
                                       origin: 'tag_cooccurrence', created_at: Time.now, updated_at: Time.now)

    migrate!

    row = HTM.db[:nodes].where(id: chunk.id).first
    assert_equal body, row[:content]
    assert_equal HTM::Models::Node.generate_content_hash(body), row[:content_hash]
    assert_nil row[:embedding]
    assert_nil row[:embedding_dimension]
    assert_equal 0, HTM.db[:node_tags].where(node_id: chunk.id).count
    assert_equal 0, HTM.db[:node_relationships].where(source_id: chunk.id).count
  end

  def test_leaves_other_chunks_alone
    later = node("---\nnot: frontmatter\n---\n\nText #{@run}.", position: 1)
    unsourced = node("---\ntitle: x\n---\n\nLoose #{@run}.", position: 0, source: nil)

    migrate!

    assert_equal later.content, HTM.db[:nodes].where(id: later.id).get(:content)
    assert_equal unsourced.content, HTM.db[:nodes].where(id: unsourced.id).get(:content)
  end

  def test_skips_a_chunk_whose_stripped_text_already_exists
    body = "Duplicate body #{@run}."
    node(body, position: 3)
    chunk = node("---\ntitle: Dup\n---\n\n#{body}", position: 0)

    migrate!

    assert_equal chunk.content, HTM.db[:nodes].where(id: chunk.id).get(:content)
  end

  private

  def migrate! = StripFrontmatterFromChunks.new(HTM.db).up

  def node(content, position:, source: @source, embedding: nil)
    attrs = { content:, content_hash: HTM::Models::Node.generate_content_hash(content), source_id: source&.id,
              chunk_position: position }
    if embedding
      attrs[:embedding] = HTM::SqlBuilder.sanitize_embedding(embedding)
      attrs[:embedding_dimension] = embedding.length
    end
    HTM::Models::Node.create(attrs).tap { @nodes << it }
  end

  def tag_node(node)
    tag = HTM::Models::Tag.find_or_create_by_name("fm#{@run}")
    HTM.db[:node_tags].insert(node_id: node.id, tag_id: tag.id, created_at: Time.now)
  end
end
