# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'
require 'stringio'
require 'minitest/mock'
require 'tmpdir'
require 'fileutils'

# The helpers every admin command shares; none touches the database.
class AdminTest < Minitest::Test
  def test_confirmed_only_on_yes
    out = StringIO.new

    assert HTM::Admin.confirmed?("Sure? ", input: StringIO.new("yes\n"), out:)
    assert HTM::Admin.confirmed?("Sure? ", input: StringIO.new(" YES \n"), out: StringIO.new)
    refute HTM::Admin.confirmed?("Sure? ", input: StringIO.new("y\n"), out: StringIO.new)
    refute HTM::Admin.confirmed?("Sure? ", input: StringIO.new(""), out: StringIO.new)
    assert_equal "Sure? ", out.string
  end

  def test_print_counts
    out = StringIO.new

    HTM::Admin.print_counts("Summary:", { 'Synced' => 2, 'Missing files' => 0 }, out:)

    assert_equal "Summary:\n  Synced: 2\n  Missing files: 0\n", out.string
  end

  def test_percentage
    assert_equal 0, HTM::Admin.percentage(3, 0)
    assert_in_delta 33.3, HTM::Admin.percentage(1, 3)
    assert_in_delta 100.0, HTM::Admin.percentage(4, 4)
  end

  def test_time_ago_picks_the_largest_whole_unit
    now = Time.at(1_000_000)

    assert_equal "59 seconds ago", HTM::Admin.time_ago(now - 59, now:)
    assert_equal "2 minutes ago", HTM::Admin.time_ago(now - 150, now:)
    assert_equal "3 hours ago", HTM::Admin.time_ago(now - (3 * 3600) - 5, now:)
    assert_equal "2 days ago", HTM::Admin.time_ago(now - (2 * 86_400), now:)
  end

  def test_each_with_progress_counts_failures_and_carries_on
    records = [Struct.new(:id).new(1), Struct.new(:id).new(2), Struct.new(:id).new(3)]
    dataset = Object.new
    dataset.define_singleton_method(:count) { records.size }
    seen = []

    counts = HTM::Admin.stub(:each_by_id, ->(_dataset, &block) { records.each(&block) }) do
      HTM::Admin.each_with_progress(dataset, 'Test', out: StringIO.new) do |record, _bar|
        seen << record.id
        raise "boom" if record.id == 2
      end
    end

    assert_equal [1, 2, 3], seen
    assert_equal({ ok: 2, failed: 1 }, counts)
  end
end

# The parts of the db commands that need no database.
class DatabaseCommandsTest < Minitest::Test
  CONFIG = { host: 'db.example', port: 5433, database: 'htm_test', username: 'robot', password: 'x' }.freeze

  def test_console_command_targets_the_configured_database
    assert_equal %w[psql -h db.example -p 5433 -U robot -d htm_test],
                 HTM::Admin::DatabaseCommands.console_command(CONFIG)
  end

  def test_count_line_pads_label_and_right_aligns_count
    assert_equal "nodes        12", HTM::Admin::DatabaseCommands.count_line('nodes', 12, 5)
    assert_equal "#{'nodes'.ljust(20)} #{'7'.rjust(8)}", HTM::Admin::DatabaseCommands.count_line('nodes', 7, 20, gap: 1)
  end

  def test_drop_asks_and_cancels_without_yes
    out = StringIO.new
    HTM::Database.stub(:drop, -> { flunk "dropped without confirmation" }) do
      assert_nil HTM::Admin::DatabaseCommands.drop(input: StringIO.new("no\n"), out:)
    end
    assert_includes out.string, "Cancelled."
  end

  def test_drop_with_confirm_skips_the_prompt
    dropped = false
    HTM::Database.stub(:drop, -> { dropped = true }) do
      assert_equal :dropped, HTM::Admin::DatabaseCommands.drop(confirm: true, input: StringIO.new, out: StringIO.new)
    end
    assert dropped
  end
end

# The YARD-to-MkDocs rewriting behind `asgard doc yard` and `doc fix_anchors`.
class YardDocsTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir('htm_yard_docs_test')
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def test_fix_content_rewrites_heading_anchors
    text, anchors, tags = HTM::Admin::YardDocs.fix_content("## remember(content) [](#method-i-remember)\n")

    assert_equal "## remember(content) {: #method-i-remember }\n", text
    assert_equal 1, anchors
    assert_equal 0, tags
  end

  def test_fix_content_splits_a_fence_joined_to_a_heading
    text, = HTM::Admin::YardDocs.fix_content("```## call() [](#method-i-call)\n")

    assert_equal "```\n## call() {: #method-i-call }\n", text
  end

  def test_fix_content_keeps_attribute_markers
    text, = HTM::Admin::YardDocs.fix_content("## robot_id[RW] [](#attribute-i-robot_id)\n")

    assert_equal "## robot_id [RW] {: #attribute-i-robot_id }\n", text
  end

  def test_fix_content_escapes_yard_tags
    text, _anchors, tags = HTM::Admin::YardDocs.fix_content("**@param** x\n**@return** y\n")

    assert_equal "**`@param`** x\n**`@return`** y\n", text
    assert_equal 2, tags
  end

  def test_fix_anchors_rewrites_only_changed_files
    File.write(File.join(@dir, 'A.md'), "## a() [](#a)\n")
    File.write(File.join(@dir, 'B.md'), "plain\n")

    totals = HTM::Admin::YardDocs.fix_anchors(@dir)

    assert_equal({ files: 1, anchors: 1, tags: 0 }, totals)
    assert_equal "## a() {: #a }\n", File.read(File.join(@dir, 'A.md'))
  end

  def test_classes_skips_indexes_errors_and_internals
    FileUtils.mkdir_p(File.join(@dir, 'HTM'))
    %w[HTM.md index.md _index.md HTM/Database.md HTM/NotFoundError.md HTM/Railtie.md].each do |page|
      File.write(File.join(@dir, page), "x")
    end

    classes = HTM::Admin::YardDocs.classes(@dir).sort

    assert_equal [["HTM", "Main API class for memory operations", "yard/HTM.md"],
                  ["HTM::Database", "Database schema and connection management", "yard/HTM/Database.md"]], classes
  end

  def test_index_page_lists_classes_and_asgard_commands
    page = HTM::Admin::YardDocs.index_page([["HTM", "Main", "yard/HTM.md"]])

    assert_includes page, "| [HTM](yard/HTM.md) | Main |"
    assert_includes page, "asgard doc yard"
    refute_includes page, "rake"
  end

  def test_yard_command_writes_into_the_output_dir
    command = HTM::Admin::YardDocs.yard_command("out/dir")

    assert command.start_with?("yard doc --output-dir out/dir ")
    assert_includes command, "'lib/**/*.rb'"
  end

  def test_build_returns_nil_when_yard_fails
    out = StringIO.new
    result = HTM::Admin::YardDocs.build(output_dir: File.join(@dir, 'yard'), index_path: File.join(@dir, 'index.md'),
                                        out:, runner: ->(_cmd) { false })

    assert_nil result
    refute_path_exists File.join(@dir, 'index.md')
  end

  def test_build_fixes_output_and_writes_the_index
    output = File.join(@dir, 'yard')
    index = File.join(@dir, 'index.md')
    runner = lambda do |_cmd|
      File.write(File.join(output, 'HTM.md'), "## new() [](#method-c-new)\n")
      true
    end

    totals = HTM::Admin::YardDocs.build(output_dir: output, index_path: index, out: StringIO.new, runner:)

    assert_equal 1, totals[:anchors]
    assert_includes File.read(index), "[HTM](yard/HTM.md)"
  end

  def test_clean_removes_what_exists
    present = File.join(@dir, 'present')
    FileUtils.mkdir_p(present)

    removed = HTM::Admin::YardDocs.clean([present, File.join(@dir, 'absent')], out: StringIO.new)

    assert_equal [present], removed
    refute_path_exists present
  end
end
