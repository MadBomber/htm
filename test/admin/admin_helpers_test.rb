# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'
require 'stringio'
require 'minitest/mock'

# HTM::Admin::Console, the terminal every interactive command runs against
class AdminConsoleTest < Minitest::Test
  def test_confirmed_reads_the_answer
    out = StringIO.new
    console = HTM::Admin::Console.new(out:, input: StringIO.new("yes\n"))

    assert console.confirmed?("Sure? ")
    assert_equal "Sure? ", out.string
  end

  def test_assume_yes_confirms_without_asking
    out = StringIO.new

    assert HTM::Admin::Console.new(out:, input: StringIO.new("no\n"), assume_yes: true).confirmed?("Sure? ")
    assert_empty out.string
  end

  def test_proceed_asks_for_yes
    refute HTM::Admin::Console.new(out: StringIO.new, input: StringIO.new("no\n")).proceed?
  end

  def test_cancelled_aborted_and_say_report_and_return_nil
    out = StringIO.new
    console = HTM::Admin::Console.new(out:)

    assert_nil console.cancelled
    assert_nil console.aborted
    assert_nil console.say("Done.")
    assert_equal "Cancelled.\nAborted.\nDone.\n", out.string
  end

  def test_heading_underlines_the_title
    out = StringIO.new
    HTM::Admin::Console.new(out:).heading("Title", 5)

    assert_equal "\nTitle\n=====\n", out.string
  end
end

# The printing helpers of `asgard db purge_all`
class DatabaseCommandsPurgeReportTest < Minitest::Test
  COUNTS = {
    deleted_nodes: 1, deleted_node_tags: 2, deleted_robot_nodes: 3, orphaned_propositions: 4,
    orphaned_node_tags: 5, orphaned_robot_nodes: 6, orphaned_robots: 7
  }.freeze

  def test_print_purge_counts_lists_every_kind_and_the_total
    out = StringIO.new
    HTM::Admin::DatabaseCommands.print_purge_counts(COUNTS, out)
    lines = out.string.lines.map(&:rstrip)

    assert_includes lines, "  #{HTM::Admin::DatabaseCommands.count_line('robot_nodes', 3, 20, gap: 1)}"
    assert_includes lines, "  #{HTM::Admin::DatabaseCommands.count_line('robots', 7, 20, gap: 1)}  (no associated memory nodes)"
    assert_equal "  #{HTM::Admin::DatabaseCommands.count_line('Total', 28, 20, gap: 1)}", lines.last
  end

  def test_purge_all_reports_when_nothing_is_left
    out = StringIO.new
    zero = COUNTS.transform_values { 0 }
    commands = HTM::Admin::DatabaseCommands

    result = HTM::Admin.stub(:connect!, nil) do
      commands.stub(:missing_proposition_source_ids, []) do
        commands.stub(:purge_counts, zero) { commands::Console.new(out:, input: StringIO.new).purge_all }
      end
    end

    assert_nil result
    assert_includes out.string, "No records to purge."
  end
end

# The `asgard files ...` helpers that need no database
class FileCommandsReportTest < Minitest::Test
  def test_load_counts_labels_a_load_result
    result = { file_source_id: 4, chunks_created: 3, chunks_updated: 1, chunks_deleted: 0 }

    assert_equal({ 'File source ID' => 4, 'Chunks created' => 3, 'Chunks updated' => 1, 'Chunks deleted' => 0 },
                 HTM::Admin::FileCommands.load_counts(result))
  end

  def test_stat_notes_only_when_they_apply
    assert_empty HTM::Admin::FileCommands.stat_notes({ files: 0, chunks: 0, missing: 0 })
    assert_equal ["  Missing files: 1", "  Average chunks per file: 2.5"],
                 HTM::Admin::FileCommands.stat_notes({ files: 2, chunks: 5, missing: 1 })
  end

  def test_sum_of
    assert_equal 5, HTM::Admin::FileCommands.sum_of([{ n: 2 }, { n: 3 }], :n)
  end
end

# The `asgard tags ...` helpers and dispatch that need no database
class TagCommandsHelpersTest < Minitest::Test
  Target = Struct.new(:updated) do
    def update(**) = (self.updated = true) && 4
  end

  def test_soft_delete_all_skips_targets_with_nothing_to_delete
    stale = Target.new
    orphaned = Target.new
    result = HTM::Admin::TagCommands.soft_delete_all({ node_tags: stale, tags: orphaned }, { node_tags: 0, tags: 2 }, Time.now)

    assert_equal({ node_tags: 0, tags: 4 }, result)
    refute stale.updated
    assert orphaned.updated
  end

  def test_restore_plurals_lists_without_apply
    out = run_restore(apply: nil, merged: [])

    assert_includes out, "  ai:activeagent  ->  ai:activeagents"
    assert_includes out, "1 tags to restore. Run again with --apply"
  end

  def test_restore_plurals_renames_with_apply
    merged = []
    out = run_restore(apply: true, merged:)

    assert_equal [%w[ai:activeagent ai:activeagents]], merged
    assert_includes out, "Restored 1 tags"
  end

  private

  def run_restore(apply:, merged:)
    out = StringIO.new
    commands = HTM::Admin::TagCommands
    HTM::Admin.stub(:connect!, nil) do
      commands.stub(:plural_repairs, [%w[ai:activeagent ai:activeagents]]) do
        commands.stub(:restore_plural, ->(from, into) { merged << [from, into] }) do
          commands::Console.new(out:).restore_plurals('ai', apply:)
        end
      end
    end
    out.string
  end
end

# The parts of YardDocs#build's report that need no YARD run
class YardDocsNotesTest < Minitest::Test
  def test_fix_notes_only_when_something_changed
    assert_empty HTM::Admin::YardDocs.fix_notes({ files: 0, anchors: 0, tags: 0 })
    assert_equal ["Fixed 3 anchors in 2 files for MkDocs compatibility"],
                 HTM::Admin::YardDocs.fix_notes({ files: 2, anchors: 3, tags: 0 })
  end

  def test_anchor_fixes_run_the_fence_case_first
    patterns = HTM::Admin::YardDocs.anchor_fixes.map(&:first)

    assert_equal 3, patterns.size
    assert_match patterns.first, "```## call() [](#method-i-call)"
  end
end
