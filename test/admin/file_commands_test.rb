# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'
require 'stringio'
require 'tmpdir'
require 'fileutils'

# The helpers behind `asgard files ...` that need no database.
class FileCommandsHelpersTest < Minitest::Test
  def test_chunk_summary
    result = { chunks_created: 3, chunks_updated: 1, chunks_deleted: 0 }

    assert_equal "3 created, 1 updated, 0 deleted", HTM::Admin::FileCommands.chunk_summary(result)
  end

  def test_load_totals_leave_skipped_files_out_of_the_chunk_counts
    results = [
      { chunks_created: 2, chunks_updated: 1, chunks_deleted: 0 },
      { skipped: true },
      { chunks_created: 1, chunks_updated: 0, chunks_deleted: 4 }
    ]

    assert_equal({ files: 3, skipped: 1, created: 3, updated: 1, deleted: 4 },
                 HTM::Admin::FileCommands.load_totals(results))
  end

  def test_preview_is_one_line_and_truncated
    assert_equal "short text", HTM::Admin::FileCommands.preview("short\ntext")
    long = "x" * 70

    assert_equal "#{'x' * 61}...", HTM::Admin::FileCommands.preview(long)
  end

  def test_load_rejects_a_missing_file
    error = assert_raises(HTM::Admin::Error) { HTM::Admin::FileCommands::Console.new(out: StringIO.new).load("/no/such/file.md") }

    assert_includes error.message, "File not found: /no/such/file.md"
  end

  def test_load_dir_rejects_a_missing_directory
    assert_raises(HTM::Admin::Error) { HTM::Admin::FileCommands::Console.new(out: StringIO.new).load_dir("/no/such/dir") }
  end

  def test_sync_state
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'a.md')
      File.write(path, "a")
      source = Struct.new(:file_path, :stale) do
        def needs_sync?(_mtime) = stale
      end

      assert_equal :missing, HTM::Admin::FileCommands.sync_state(source.new(File.join(dir, 'gone.md'), false))
      assert_equal :needs_sync, HTM::Admin::FileCommands.sync_state(source.new(path, true))
      assert_equal :synced, HTM::Admin::FileCommands.sync_state(source.new(path, false))
    end
  end
end

# `asgard files unload` against the test database. Guards the regression
# where the command branched on unload_file's return value (a chunk count:
# 0 when nothing matched, and 0 is truthy), so an unknown path still
# printed "Unloaded:".
class FileCommandsUnloadTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks

    @htm = HTM.new(robot_name: "FileCommandsUnloadTest")
    @temp_dir = Dir.mktmpdir('htm_unload_command_test')
    clean_sources
  end

  def teardown
    return unless database_available?

    clean_sources
    FileUtils.rm_rf(@temp_dir) if @temp_dir && Dir.exist?(@temp_dir)
  end

  def test_unload_reports_not_found_for_unknown_file
    path = File.join(@temp_dir, 'never_loaded.md')
    out = StringIO.new

    assert_equal 0, HTM::Admin::FileCommands::Console.new(out:, memory: @htm).unload(path)
    assert_includes out.string, "File not found: #{path}"
    refute_includes out.string, "Unloaded:"
  end

  def test_unload_reports_success_for_loaded_file
    path = File.join(@temp_dir, 'loaded.md')
    File.write(path, "# Heading\n\nA paragraph worth remembering.")
    @htm.load_file(path, force: true)
    out = StringIO.new

    assert_predicate HTM::Admin::FileCommands::Console.new(out:, memory: @htm).unload(path), :positive?
    assert_match(/Unloaded: #{Regexp.escape(path)} \(\d+ chunks\)/, out.string)
  end

  def test_load_then_info_report_the_file
    path = File.join(@temp_dir, 'info.md')
    File.write(path, "# Info\n\nSomething to load.")
    out = StringIO.new

    result = HTM::Admin::FileCommands::Console.new(out:, memory: @htm).load(path, force: true)
    source = HTM::Admin::FileCommands::Console.new(out:).info(path)

    assert_equal result[:file_source_id], source.id
    assert_includes out.string, "Loaded successfully:"
    assert_includes out.string, "File: #{path}"
  end

  private

  def clean_sources
    HTM::Models::FileSource.where(Sequel.like(:file_path, "%#{@temp_dir}%")).each do |fs|
      fs.nodes_dataset.update(source_id: nil)
      fs.destroy
    end
  end
end
