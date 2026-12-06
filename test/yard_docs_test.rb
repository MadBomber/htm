# frozen_string_literal: true

require_relative 'test_helper'
require 'asgard'
require 'stringio'
require 'tmpdir'
require 'fileutils'

import File.expand_path('../yard_docs.loki', __dir__)

# The YARD-to-MkDocs rewriting behind `asgard doc yard` and `doc fix_anchors`.
class YardDocsTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir('htm_yard_docs_test')
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def test_fix_content_rewrites_heading_anchors
    text, anchors, tags = HTM::YardDocs.fix_content("## remember(content) [](#method-i-remember)\n")

    assert_equal "## remember(content) {: #method-i-remember }\n", text
    assert_equal 1, anchors
    assert_equal 0, tags
  end

  def test_fix_content_splits_a_fence_joined_to_a_heading
    text, = HTM::YardDocs.fix_content("```## call() [](#method-i-call)\n")

    assert_equal "```\n## call() {: #method-i-call }\n", text
  end

  def test_fix_content_keeps_attribute_markers
    text, = HTM::YardDocs.fix_content("## robot_id[RW] [](#attribute-i-robot_id)\n")

    assert_equal "## robot_id [RW] {: #attribute-i-robot_id }\n", text
  end

  def test_fix_content_escapes_yard_tags
    text, _anchors, tags = HTM::YardDocs.fix_content("**@param** x\n**@return** y\n")

    assert_equal "**`@param`** x\n**`@return`** y\n", text
    assert_equal 2, tags
  end

  def test_fix_anchors_rewrites_only_changed_files
    File.write(File.join(@dir, 'A.md'), "## a() [](#a)\n")
    File.write(File.join(@dir, 'B.md'), "plain\n")

    totals = HTM::YardDocs.fix_anchors(@dir)

    assert_equal({ files: 1, anchors: 1, tags: 0 }, totals)
    assert_equal "## a() {: #a }\n", File.read(File.join(@dir, 'A.md'))
  end

  def test_classes_skips_indexes_errors_and_internals
    FileUtils.mkdir_p(File.join(@dir, 'HTM'))
    %w[HTM.md index.md _index.md HTM/Database.md HTM/NotFoundError.md HTM/Railtie.md].each do |page|
      File.write(File.join(@dir, page), "x")
    end

    classes = HTM::YardDocs.classes(@dir).sort

    assert_equal [["HTM", "Main API class for memory operations", "yard/HTM.md"],
                  ["HTM::Database", "Database schema and connection management", "yard/HTM/Database.md"]], classes
  end

  def test_index_page_lists_classes_and_asgard_commands
    page = HTM::YardDocs.index_page([["HTM", "Main", "yard/HTM.md"]])

    assert_includes page, "| [HTM](yard/HTM.md) | Main |"
    assert_includes page, "asgard doc yard"
    refute_includes page, "rake"
  end

  def test_yard_command_writes_into_the_output_dir
    command = HTM::YardDocs.yard_command("out/dir")

    assert command.start_with?("yard doc --output-dir out/dir ")
    assert_includes command, "'lib/**/*.rb'"
  end

  def test_build_returns_nil_when_yard_fails
    out = StringIO.new
    result = HTM::YardDocs.build(output_dir: File.join(@dir, 'yard'), index_path: File.join(@dir, 'index.md'),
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

    totals = HTM::YardDocs.build(output_dir: output, index_path: index, out: StringIO.new, runner:)

    assert_equal 1, totals[:anchors]
    assert_includes File.read(index), "[HTM](yard/HTM.md)"
  end

  def test_clean_removes_what_exists
    present = File.join(@dir, 'present')
    FileUtils.mkdir_p(present)

    removed = HTM::YardDocs.clean([present, File.join(@dir, 'absent')], out: StringIO.new)

    assert_equal [present], removed
    refute_path_exists present
  end
end

# The parts of YardDocs#build's report that need no YARD run
class YardDocsNotesTest < Minitest::Test
  def test_fix_notes_only_when_something_changed
    assert_empty HTM::YardDocs.fix_notes({ files: 0, anchors: 0, tags: 0 })
    assert_equal ["Fixed 3 anchors in 2 files for MkDocs compatibility"],
                 HTM::YardDocs.fix_notes({ files: 2, anchors: 3, tags: 0 })
  end

  def test_anchor_fixes_run_the_fence_case_first
    patterns = HTM::YardDocs.anchor_fixes.map(&:first)

    assert_equal 3, patterns.size
    assert_match patterns.first, "```## call() [](#method-i-call)"
  end
end
