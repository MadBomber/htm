# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'
require 'minitest/mock'
require 'securerandom'
require 'stringio'
require 'tmpdir'

# The helpers behind `htm enrich ...` and `htm tags ...` that need no database.
class EnrichAndTagHelpersTest < Minitest::Test
  def test_tag_depth_counts_by_colons
    names = %w[a a:b a:b:c d d:e]

    assert_equal({ 0 => 2, 1 => 2, 2 => 1 }, HTM::Admin::EnrichCommands.tag_depth_counts(names))
  end

  def test_succeeded_refuses_a_command_that_failed_on_every_node
    commands = HTM::Admin::EnrichCommands

    [nil, { ok: 0, failed: 0 }, { ok: 1, failed: 5 }, [nil, { ok: 2, failed: 0 }]].each { assert_same it, commands.succeeded!(it) }
    error = assert_raises(HTM::Admin::Error) { commands.succeeded!([{ ok: 3, failed: 0 }, nil, { ok: 0, failed: 2, created: 0 }]) }
    assert_equal "Error: nothing was processed: all 2 nodes failed (see the errors above)", error.message
  end

  def test_checked_runs_the_command_and_checks_it
    commands = HTM::Admin::EnrichCommands

    commands.stub(:process_tags, { ok: 0, failed: 1 }) { assert_raises(HTM::Admin::Error) { commands.checked(:process_tags) } }
    commands.stub(:process_tags, { ok: 1, failed: 1 }) { assert_equal({ ok: 1, failed: 1 }, commands.checked(:process_tags)) }
  end

  def test_process_all_returns_what_each_step_did
    commands = HTM::Admin::EnrichCommands
    step     = ->(counts) { ->(out:) { out && counts } }
    out      = StringIO.new

    steps = commands.stub(:process_embeddings, step.call(nil)) do
      commands.stub(:process_tags, step.call({ ok: 1, failed: 0 })) do
        commands.stub(:process_enabled_entities, step.call(nil)) do
          commands.stub(:process_propositions, step.call({ ok: 0, failed: 2, created: 0 })) { commands.process_all(out:) }
        end
      end
    end

    assert_equal [nil, { ok: 1, failed: 0 }, nil, { ok: 0, failed: 2, created: 0 }], steps
    assert_includes out.string, "All pending jobs processed!"
  end

  def test_prefix_note_and_title
    assert_equal "", HTM::Admin::TagCommands.prefix_note(nil)
    assert_equal " (prefix: ai)", HTM::Admin::TagCommands.prefix_note("ai")
    assert_equal "HTM Tag Hierarchy", HTM::Admin::TagCommands.title(nil)
    assert_equal "HTM Tags: ai*", HTM::Admin::TagCommands.title("ai")
  end
end

# `htm enrich process_tags` against the test database. Guards the
# regression where it linked only the leaf tag an extraction returned
# (a:b:c), never its parents (a, a:b), unlike every other tagging path.
class EnrichProcessTagsTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks

    @prefix = "pt#{SecureRandom.hex(4)}"
    content = "process_tags command test #{SecureRandom.hex(8)}"
    @node = HTM::Models::Node.create(content: content, content_hash: Digest::SHA256.hexdigest(content))
  end

  def teardown
    return unless database_available?

    @node&.destroy
    HTM::Models::Tag.where(Sequel.like(:name, "#{@prefix}%")).delete
  end

  def test_process_tags_links_the_extracted_tag_without_its_ancestors
    leaf = "#{@prefix}:b:c"
    only_this_node = HTM::Models::Node.where(id: @node.id)

    counts = HTM::Admin::EnrichCommands.stub(:nodes_without_tags, ->(*) { only_this_node }) do
      HTM::TagService.stub(:extract, [leaf]) { HTM::Admin::EnrichCommands.process_tags(out: StringIO.new) }
    end

    assert_equal({ ok: 1, failed: 0 }, counts)
    assert_equal [leaf], @node.reload.tag_names
  end

  def test_process_embeddings_links_the_node_to_its_neighbors
    related = []
    only_this_node = HTM::Models::Node.where(id: @node.id)

    counts = HTM::Admin::EnrichCommands.stub(:nodes_without_embeddings, ->(*) { only_this_node }) do
      HTM::Jobs::GenerateRelationshipsJob.stub(:relate, ->(node_id) { related << node_id }) do
        HTM::Admin::EnrichCommands.process_embeddings(out: StringIO.new)
      end
    end

    assert_equal({ ok: 1, failed: 0 }, counts)
    assert_equal [@node.id], related
    refute_nil @node.reload.embedding
  end

  def test_process_tags_reports_nothing_pending
    out = StringIO.new
    result = HTM::Admin::EnrichCommands.stub(:nodes_without_tags, ->(*) { HTM::Models::Node.where(id: -1) }) do
      HTM::Admin::EnrichCommands.process_tags(out:)
    end

    assert_nil result
    assert_includes out.string, "No pending tag extraction jobs"
  end
end

# `htm tags tree|export PREFIX` against the test database. Guards the
# regression where the rake tasks called tree_string on a Sequel dataset
# (or an Array, without a prefix), which neither has.
class TagCommandsTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks

    @prefix = "tc#{SecureRandom.hex(4)}"
    %W[#{@prefix} #{@prefix}:db #{@prefix}:db:postgresql].each { HTM::Models::Tag.find_or_create_by_name(it) }
    @dir = Dir.mktmpdir('htm_tag_commands_test')
  end

  def teardown
    return unless database_available?

    HTM::Models::Tag.where(Sequel.like(:name, "#{@prefix}%")).delete
    FileUtils.rm_rf(@dir) if @dir
  end

  def test_tree_shows_only_tags_under_the_prefix
    out = StringIO.new

    assert_equal 3, HTM::Admin::TagCommands::Console.new(out:).tree(@prefix)
    assert_includes out.string, "HTM Tags Tree (prefix: #{@prefix})"
    assert_includes out.string, "postgresql"
    assert_includes out.string, "Total tags: 3"
  end

  def test_tree_without_prefix_covers_every_tag
    out = StringIO.new

    assert_equal HTM::Models::Tag.count, HTM::Admin::TagCommands::Console.new(out:).tree
    assert_includes out.string, @prefix
  end

  def test_tree_reports_an_unknown_prefix
    out = StringIO.new

    assert_nil HTM::Admin::TagCommands::Console.new(out:).tree("zz#{SecureRandom.hex(6)}")
    assert_includes out.string, "No tags found with prefix"
  end

  def test_export_writes_all_three_formats
    files = HTM::Admin::TagCommands::Console.new(out: StringIO.new).export(@prefix, dir: @dir)

    assert_equal %w[tags.md tags.svg tags.txt], files.map { File.basename(it) }.sort
    assert_includes File.read(File.join(@dir, 'tags.txt')), "postgresql"
    assert_includes File.read(File.join(@dir, 'tags.md')), "flowchart"
    assert_includes File.read(File.join(@dir, 'tags.svg')), "HTM Tags: #{@prefix}*"
  end
end
