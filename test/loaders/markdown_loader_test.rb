# frozen_string_literal: true

require_relative '../test_helper'
require 'tempfile'
require 'fileutils'
require 'securerandom'

class MarkdownLoaderTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks

    @htm = HTM.new(robot_name: "MarkdownLoaderTest")

    # Create temp directory for test files
    @temp_dir = Dir.mktmpdir('htm_loader_test')

    # Clean up any existing test file sources
    HTM::Models::FileSource.where(Sequel.like(:file_path, "%#{@temp_dir}%")).each do |fs|
      fs.nodes_dataset.update(source_id: nil)
      fs.destroy
    end
  end

  def teardown
    return unless database_available?

    # Clean up test file sources and associated nodes
    return unless @temp_dir && Dir.exist?(@temp_dir)
    HTM::Models::FileSource.where(Sequel.like(:file_path, "%#{@temp_dir}%")).each do |fs|
      fs.nodes_dataset.update(source_id: nil)
      fs.destroy
    end
    FileUtils.rm_rf(@temp_dir)
    return unless @propositions

    HTM::Models::RobotNode.dataset.unfiltered.where(node_id: @propositions).delete
    HTM::Models::Node.dataset.unfiltered.where(id: @propositions).delete
    return unless @propositions

    HTM::Models::RobotNode.dataset.unfiltered.where(node_id: @propositions).delete
    HTM::Models::Node.dataset.unfiltered.where(id: @propositions).delete
  end

  # Helper to create a test markdown file
  def create_test_file(name, content)
    path = File.join(@temp_dir, name)
    File.write(path, content)
    path
  end

  # Basic loading tests

  def test_load_file_creates_file_source
    path = create_test_file('basic.md', "# Hello\n\nThis is a test paragraph.")

    result = @htm.load_file(path, force: true)

    assert result[:file_source_id]
    refute result[:skipped]

    source = HTM::Models::FileSource[result[:file_source_id]]
    assert_equal File.expand_path(path), source.file_path
  end

  def test_load_file_creates_chunks
    content = <<~MD
      First paragraph here.

      Second paragraph here.

      Third paragraph here.
    MD
    path = create_test_file('chunks.md', content)

    # Use small chunk_size to ensure paragraphs are split
    loader = HTM::Loaders::MarkdownLoader.new(@htm, chunk_size: 30, chunk_overlap: 5)
    result = loader.load_file(path, force: true)

    assert result[:chunks_created] >= 1
    assert_equal 0, result[:chunks_updated]
    assert_equal 0, result[:chunks_deleted]
  end

  def test_load_file_extracts_frontmatter
    content = <<~MD
      ---
      title: My Document
      author: Test Author
      tags:
        - ruby
        - testing
      ---

      Document content here.
    MD
    path = create_test_file('frontmatter.md', content)

    result = @htm.load_file(path, force: true)
    source = HTM::Models::FileSource[result[:file_source_id]]

    assert_equal 'My Document', source.frontmatter['title']
    assert_equal 'Test Author', source.frontmatter['author']
    assert_equal %w[ruby testing], source.frontmatter['tags']
  end

  def test_chunks_take_the_frontmatter_date_else_the_file_mtime
    dated   = create_test_file('dated.md', "---\ndate: 2024-02-29\n---\n\nDated #{SecureRandom.hex(4)} content.\n")
    undated = create_test_file('undated.md', "Undated #{SecureRandom.hex(4)} content.\n")
    File.utime(Time.utc(2023, 5, 6), Time.utc(2023, 5, 6), undated)

    [dated, undated].each { @htm.load_file(it, force: true) }

    dated_node, undated_node = [dated, undated].map { @htm.nodes_from_file(it).first }
    assert_equal [2024, 2, 29, 'frontmatter'], [*dated_node.occurred_at.then { [it.year, it.month, it.day] }, dated_node.time_source]
    assert_equal [Time.utc(2023, 5, 6), 'file'], [dated_node && undated_node.occurred_at.utc, undated_node.time_source]
  end

  def test_load_file_keeps_frontmatter_out_of_chunk_text
    content = <<~MD
      ---
      title: Test Doc
      ---

      First paragraph.

      Second paragraph.
    MD
    path = create_test_file('fm_chunk.md', content)

    result = @htm.load_file(path, force: true)
    source = HTM::Models::FileSource[result[:file_source_id]]
    first_chunk = source.chunks.first

    assert_equal 'Test Doc', source.frontmatter['title']
    assert first_chunk.content.start_with?('First paragraph'), first_chunk.content
    refute(source.chunks.any? { it.content.include?('title: Test Doc') })
  end

  # Skip unchanged files

  def test_load_file_skips_unchanged_file
    path = create_test_file('unchanged.md', "Content here.")

    # First load
    result1 = @htm.load_file(path)
    refute result1[:skipped]

    # Second load without changes (wait for DELTA_TIME to pass)
    # Since we can't easily wait 5 seconds, we test with force instead
    result2 = @htm.load_file(path)
    assert result2[:skipped]
  end

  def test_load_file_resyncs_changed_content_with_unchanged_mtime
    path = create_test_file('edited.md', "Original paragraph.")
    first = @htm.load_file(path)
    mtime = File.mtime(path)

    File.write(path, "Edited paragraph.")
    File.utime(mtime, mtime, path)
    result = @htm.load_file(path)

    refute result[:skipped], "changed content was skipped"
    contents = HTM::Models::FileSource[first[:file_source_id]].chunks_dataset.where(deleted_at: nil).select_map(:content)
    assert_equal ["Edited paragraph."], contents
  end

  def test_load_file_force_reloads_unchanged_file
    path = create_test_file('force.md', "Content here.")

    # First load
    @htm.load_file(path)

    # Force reload
    result = @htm.load_file(path, force: true)
    refute result[:skipped]
  end

  # Re-sync tests

  def test_load_file_updates_file_metadata
    path = create_test_file('metadata.md', "Initial content.")

    result = @htm.load_file(path, force: true)
    source = HTM::Models::FileSource[result[:file_source_id]]

    assert source.mtime
    assert source.file_size
    assert source.file_hash
    assert source.last_synced_at
  end

  # Error handling

  def test_load_file_raises_for_missing_file
    assert_raises(ArgumentError) do
      @htm.load_file('/nonexistent/path/file.md')
    end
  end

  def test_load_file_raises_for_directory
    assert_raises(ArgumentError) do
      @htm.load_file(@temp_dir)
    end
  end

  # load_directory tests

  def test_load_directory_loads_all_markdown_files
    create_test_file('doc1.md', "Document one content.")
    create_test_file('doc2.md', "Document two content.")
    create_test_file('doc3.txt', "Not markdown.")

    results = @htm.load_directory(@temp_dir, force: true)

    # Should load 2 .md files
    md_results = results.reject { |r| r[:error] }
    assert_equal 2, md_results.size
  end

  def test_load_directory_uses_custom_pattern
    create_test_file('doc.md', "Markdown doc.")
    create_test_file('doc.txt', "Text doc.")

    results = @htm.load_directory(@temp_dir, pattern: '*.txt', force: true)

    # Should only load .txt file
    assert_equal 1, results.size
    assert_includes results.first[:file_path], 'doc.txt'
  end

  def test_load_directory_raises_for_missing_directory
    assert_raises(ArgumentError) do
      @htm.load_directory('/nonexistent/directory')
    end
  end

  def test_load_directory_raises_for_file_path
    path = create_test_file('not_dir.md', "Content.")

    assert_raises(ArgumentError) do
      @htm.load_directory(path)
    end
  end

  # nodes_from_file tests

  def test_nodes_from_file_returns_chunks
    # Use unique content to avoid matching existing nodes
    content = "Unique paragraph one #{SecureRandom.hex(4)}.\n\nUnique paragraph two #{SecureRandom.hex(4)}.\n\nUnique paragraph three #{SecureRandom.hex(4)}."
    path = create_test_file('nodes.md', content)

    # Use small chunk_size to ensure paragraphs are split
    loader = HTM::Loaders::MarkdownLoader.new(@htm, chunk_size: 40, chunk_overlap: 5)
    loader.load_file(path, force: true)
    nodes = @htm.nodes_from_file(path)

    assert nodes.size >= 1
    assert(nodes.all?(HTM::Models::Node))
  end

  def test_nodes_from_file_returns_empty_for_unknown_file
    nodes = @htm.nodes_from_file('/nonexistent/file.md')

    assert_equal [], nodes
  end

  # unload_file tests

  def test_unload_file_removes_file_source
    path = create_test_file('unload.md', "Content to unload.")

    @htm.load_file(path, force: true)
    assert HTM::Models::FileSource.by_path(path).first

    result = @htm.unload_file(path)

    assert result
    refute HTM::Models::FileSource.by_path(path).first
  end

  def test_unload_file_soft_deletes_chunks
    path = create_test_file('unload_soft.md', "Content here.")

    result = @htm.load_file(path, force: true)
    source = HTM::Models::FileSource[result[:file_source_id]]
    node_ids = source.chunks_dataset.select_map(:id)

    @htm.unload_file(path)

    # Nodes should be soft-deleted
    node_ids.each do |id|
      node = HTM::Models::Node.with_deleted[id]
      assert node.deleted_at, "Node #{id} should be soft-deleted"
    end
  end

  def test_unload_file_cascades_to_node_tags_and_robot_nodes
    node_ids = load_tagged_file('unload_cascade.md')

    @htm.unload_file(path_for('unload_cascade.md'))

    assert active_links(node_ids).all?(&:empty?), "node_tags and robot_nodes should be soft-deleted"
    [HTM::Models::NodeTag, HTM::Models::RobotNode].each do |model|
      refute model.dataset.unfiltered.where(node_id: node_ids).exclude(deleted_at: nil).empty?, "#{model} rows should be kept, not hard-deleted"
    end
  end

  def test_reload_after_unload_restores_node_tags_and_robot_nodes
    node_ids = load_tagged_file('unload_reload.md')
    path = path_for('unload_reload.md')

    @htm.unload_file(path)
    @htm.load_file(path, force: true)

    assert active_links(node_ids).none?(&:empty?), "node_tags and robot_nodes should be active again"
  end

  def test_file_source_unload_rolls_back_when_delete_fails
    node_ids = load_tagged_file('unload_rollback.md')
    source = HTM::Models::FileSource.by_path(path_for('unload_rollback.md')).first
    source.define_singleton_method(:delete) { raise Sequel::DatabaseError, "delete failed" }

    assert_raises(Sequel::DatabaseError) { source.unload! }

    assert HTM::Models::FileSource[source.id], "FileSource should survive"
    assert_equal node_ids.sort, HTM::Models::Node.where(id: node_ids).select_map(:id).sort, "chunks should stay active"
    assert active_links(node_ids).none?(&:empty?), "node_tags and robot_nodes should stay active"
  end

  def test_unload_file_returns_zero_for_unknown_file
    result = @htm.unload_file('/nonexistent/file.md')

    assert_equal 0, result
  end

  def test_unload_file_removes_chunks_from_working_memory
    path = create_test_file('unload_wm.md', "Content for working memory test.")

    result = @htm.load_file(path, force: true)
    source = HTM::Models::FileSource[result[:file_source_id]]
    node_ids = source.chunks_dataset.select_map(:id)
    refute_empty node_ids, "expected the loaded file to have chunks"

    # Simulate the chunks sitting in active context, as they would be after a
    # recall serves them into working memory.
    node_ids.each { |id| @htm.working_memory.add(id, "wm-chunk-#{id}", token_count: 1) }
    assert_equal node_ids.size, @htm.working_memory.node_count

    count = @htm.unload_file(path)

    assert_equal node_ids.size, count, "unload_file should return the chunk count"
    assert_equal 0, @htm.working_memory.node_count, "unloaded chunks should be evicted from working memory"
    context = @htm.working_memory.assemble_context(strategy: :recent)
    node_ids.each do |id|
      refute_includes context, "wm-chunk-#{id}", "chunk #{id} should not remain in working memory after unload_file"
    end
  end

  def test_resync_removes_and_restores_a_chunks_propositions
    path = create_test_file('propositions.md', "Alpha paragraph #{SecureRandom.hex(4)}.")
    original = File.read(path)
    chunk_id = load_chunk_ids(path).first
    proposition = make_proposition(chunk_id)

    File.write(path, "Beta paragraph.")
    load_chunk_ids(path)
    assert HTM::Models::Node.with_deleted[proposition.id].deleted?, "a removed chunk takes its propositions with it"

    File.write(path, original)
    assert_equal [chunk_id], load_chunk_ids(path)
    refute HTM::Models::Node.with_deleted[proposition.id].deleted?, "a returning chunk brings its propositions back"
    refute_empty HTM::Models::RobotNode.where(node_id: proposition.id).all
  end

  def test_loading_a_file_extracts_propositions_from_its_chunks
    path = create_test_file('extract.md', "Delta paragraph #{SecureRandom.hex(4)}.")
    fact = "Delta fact #{SecureRandom.hex(8)}."
    HTM.configuration.proposition.enabled = true

    chunk_id = stub_extracted_propositions([fact]) { load_chunk_ids(path).first }
    proposition = HTM::Models::Node.first(content: fact)
    (@propositions ||= []) << proposition&.id

    refute_nil proposition, 'the chunk should yield its proposition'
    assert_equal [chunk_id], HTM::Models::NodeLink.of_kind(:derived_from).where(from_node_id: proposition.id)
                                                  .select_map(:to_node_id)
  ensure
    HTM.configuration.proposition.enabled = false
  end

  def test_unload_and_reload_cascade_to_propositions
    path = create_test_file('unload_propositions.md', "Gamma paragraph #{SecureRandom.hex(4)}.")
    proposition = make_proposition(load_chunk_ids(path).first)

    @htm.unload_file(path)
    assert HTM::Models::Node.with_deleted[proposition.id].deleted?

    @htm.load_file(path, force: true)
    refute HTM::Models::Node.with_deleted[proposition.id].deleted?
  end

  private

  def load_chunk_ids(path)
    source_id = @htm.load_file(path, force: true)[:file_source_id]
    HTM::Models::FileSource[source_id].chunks_dataset.where(deleted_at: nil).select_map(:id)
  end

  def make_proposition(source_node_id)
    node = HTM::Models::Node.create(content: "Proposition #{SecureRandom.hex(8)}.", token_count: 3,
                                    epistemic_status: 'extracted')
    HTM::Models::NodeLink.link(from: node.id, to: source_node_id, kind: 'derived_from', process: 'proposition_job')
    HTM::Models::RobotNode.create(robot_id: @htm.robot_id, node_id: node.id)
    (@propositions ||= []) << node.id
    node
  end

  def path_for(name)
    File.join(@temp_dir, name)
  end

  def load_tagged_file(name)
    result = @htm.load_file(create_test_file(name, "Content for #{name} #{SecureRandom.hex(8)}."), force: true)
    node_ids = HTM::Models::FileSource[result[:file_source_id]].chunks_dataset.select_map(:id)
    refute_empty node_ids
    node_ids.each { |id| @htm.long_term_memory.add_tag(node_id: id, tag: "unload:cascade") }
    assert active_links(node_ids).none?(&:empty?), "fixture should have active node_tags and robot_nodes"
    node_ids
  end

  def active_links(node_ids)
    [HTM::Models::NodeTag, HTM::Models::RobotNode].map { |model| model.where(node_id: node_ids) }
  end
end

class MarkdownLoaderFrontmatterTest < Minitest::Test
  def test_non_mapping_frontmatter_is_treated_as_empty
    frontmatter, body = extract("---\nJust a title line\n---\nBody")

    assert_equal({}, frontmatter)
    assert_equal "Body", body
  end

  def test_frontmatter_with_yaml_aliases_is_treated_as_empty
    frontmatter, body = extract("---\na: &b x\nc: *b\n---\nBody")

    assert_equal({}, frontmatter)
    assert_equal "Body", body
  end

  private

  def extract(content)
    HTM::Loaders::MarkdownLoader.allocate.send(:extract_frontmatter, content)
  end
end
