# frozen_string_literal: true

require_relative '../test_helper'
require 'tempfile'
require 'securerandom'

# Helpers behind MarkdownLoader: ChunkSync, MarkdownChunker and MarkdownLoader::Document
class ChunkSyncTest < Minitest::Test
  ChunkSync = HTM::Loaders::ChunkSync
  # Stands in for a stored chunk node
  StoredNode = Struct.new(:metadata, :chunk_position, :deleted_at)

  def test_with_cursor_merges_into_existing_metadata
    assert_equal({ 'a' => 1, 'cursor' => 5 }, ChunkSync.with_cursor({ 'a' => 1 }, 5))
    assert_equal({ 'cursor' => 5 }, ChunkSync.with_cursor(nil, 5))
  end

  def test_chunk_changes_is_empty_for_a_current_node
    node = StoredNode.new({ 'cursor' => 10 }, 2, nil)

    assert_empty ChunkSync.chunk_changes(node, ChunkSync::Chunk.new(content: 'x', position: 2, cursor: 10))
  end

  def test_chunk_changes_moves_restores_and_recursors
    node = StoredNode.new({ 'cursor' => 10 }, 1, Time.now)
    changes = ChunkSync.chunk_changes(node, ChunkSync::Chunk.new(content: 'x', position: 2, cursor: 20))

    assert_equal({ chunk_position: 2, deleted_at: nil, metadata: { 'cursor' => 20 } }, changes)
  end

  def test_refreshing_a_chunk_keeps_the_stamps_written_since_it_was_read
    skip_without_database
    source = HTM::Models::FileSource.create(file_path: "/nonexistent/chunk-sync-#{SecureRandom.hex(6)}.md")
    text = "chunk sync stamp #{SecureRandom.hex(6)}"
    node = HTM::Models::Node.create(content: text, token_count: 3, source_id: source.id, chunk_position: 0, metadata: { 'cursor' => 0, 'kept' => 1 })
    sync = ChunkSync.new(nil, source)
    %i[entities tags propositions].each { HTM::EnrichmentStamp.mark(node.id, it) }

    counts = sync.call([{ text: 'x' * 0, cursor: 0 }, { text:, cursor: 40 }])

    metadata = node.refresh.metadata
    assert_equal 1, counts[:chunks_updated]
    assert_equal [40, 1, 1], [metadata['cursor'], metadata['kept'], node.chunk_position]
    assert_equal %w[entities propositions tags], metadata['enrichment'].keys.sort, 'a stamp written after the sync read the node survives'
  ensure
    HTM::Models::Node.dataset.unfiltered.where(id: node.id).delete if node
    source&.delete
  end

  def test_chunker_settings_fall_back_to_configuration
    config = HTM.configuration
    settings = HTM::Loaders::MarkdownChunker.settings(chunk_size: 99, chunk_overlap: nil)

    assert_equal({ chunk_size: 99, chunk_overlap: config.chunk_overlap }, settings)
  end

  def test_chunker_normalize
    assert_nil HTM::Loaders::MarkdownChunker.normalize(nil)
    assert_nil HTM::Loaders::MarkdownChunker.normalize("  \n ")
    assert_equal "a\nb\nc", HTM::Loaders::MarkdownChunker.normalize("a\r\nb\rc")
  end

  def test_document_reads_size_and_hash
    Tempfile.create(['doc', '.md']) do |file|
      file.write('hello')
      file.flush
      document = HTM::Loaders::MarkdownLoader::Document.read(file.path, 'hello')

      assert_equal 5, document.size
      assert_equal Digest::SHA256.hexdigest('hello'), document.file_hash
      assert_equal({ file_hash: document.file_hash, mtime: document.mtime, file_size: 5 }, document.source_attributes)
    end
  end

  def test_document_changed_since
    document = HTM::Loaders::MarkdownLoader::Document.new(path: 'x.md', content: 'c', mtime: Time.at(0),
                                                          size: 1, file_hash: 'abc')
    unchanged = Struct.new(:file_hash) { def needs_sync?(_mtime) = false }

    refute document.changed_since?(unchanged.new('abc'))
    assert document.changed_since?(unchanged.new('other'))
  end
end
