# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'
require 'minitest/mock'
require 'securerandom'
require 'stringio'
require 'tmpdir'

# The helpers behind `asgard enrich ...` and `asgard tags ...` that need no database.
class EnrichAndTagHelpersTest < Minitest::Test
  def test_tag_depth_counts_by_colons
    names = %w[a a:b a:b:c d d:e]

    assert_equal({ 0 => 2, 1 => 2, 2 => 1 }, HTM::Admin::EnrichCommands.tag_depth_counts(names))
  end

  def test_prefix_note_and_title
    assert_equal "", HTM::Admin::TagCommands.prefix_note(nil)
    assert_equal " (prefix: ai)", HTM::Admin::TagCommands.prefix_note("ai")
    assert_equal "HTM Tag Hierarchy", HTM::Admin::TagCommands.title(nil)
    assert_equal "HTM Tags: ai*", HTM::Admin::TagCommands.title("ai")
  end
end

# `asgard enrich process_tags` against the test database. Guards the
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

  def test_process_tags_links_parent_tags
    leaf = "#{@prefix}:b:c"
    only_this_node = HTM::Models::Node.where(id: @node.id)

    counts = HTM::Admin::EnrichCommands.stub(:nodes_without_tags, ->(*) { only_this_node }) do
      HTM::TagService.stub(:extract, [leaf]) { HTM::Admin::EnrichCommands.process_tags(out: StringIO.new) }
    end

    assert_equal({ ok: 1, failed: 0 }, counts)
    assert_equal [@prefix, "#{@prefix}:b", leaf], @node.reload.tag_names.sort
  end

  def test_process_tags_rebuilds_the_node_tag_links
    related = []
    only_this_node = HTM::Models::Node.where(id: @node.id)

    HTM::Admin::EnrichCommands.stub(:nodes_without_tags, ->(*) { only_this_node }) do
      HTM::TagService.stub(:extract, ["#{@prefix}:b"]) do
        HTM::Jobs::GenerateRelationshipsJob.stub(:perform, ->(node_id:) { related << node_id }) do
          HTM::Admin::EnrichCommands.process_tags(out: StringIO.new)
        end
      end
    end

    assert_equal [@node.id], related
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

# `asgard tags tree|export PREFIX` against the test database. Guards the
# regression where the rake tasks called tree_string on a Sequel dataset
# (or an Array, without a prefix), which neither has.
class TagCommandsTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks

    @prefix = "tc#{SecureRandom.hex(4)}"
    HTM::Models::Tag.find_or_create_with_ancestors("#{@prefix}:db:postgresql")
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
