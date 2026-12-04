# frozen_string_literal: true

require_relative 'test_helper'
require 'asgard'
require 'open3'
require 'stringio'

# Loads HTM's task files into this process's asgard Tasks class once: the
# gem-shipped ones (lib/htm/loki) and the repo-only ones (test, examples,
# doc). Not .loki itself, which also imports the shared dev/ files.
module HTMLokiFiles
  ROOT = File.expand_path('..', __dir__)

  def self.load!
    @load ||= begin
      import "#{Asgard.glob_escape(HTM.loki_dir)}/*.loki"
      %w[test.loki examples.loki doc.loki].each { import File.join(Asgard.glob_escape(ROOT), it) }
      true
    end
  end
end

class LokiTasksTest < Minitest::Test
  def setup
    HTMLokiFiles.load!
  end

  def test_loki_dir_holds_the_gem_task_files
    assert_equal File.expand_path('../lib/htm/loki', __dir__), HTM.loki_dir
    %w[db enrich files tags].each { assert_path_exists File.join(HTM.loki_dir, "#{it}.loki") }
  end

  def test_subcommands_are_registered
    %w[db enrich files tags examples doc].each do |name|
      assert_includes Tasks.subcommands, name
    end
  end

  def test_each_group_has_the_converted_tasks
    expected = {
      HTMDbCommands => %w[create setup migrate status drop reset verify console seed info stats
                          schema_dump schema_load rebuild_embeddings rebuild_propositions purge_all],
      HTMEnrichCommands => %w[stats process_embeddings process_tags process_propositions process_all
                              reprocess_embeddings failed clear_all],
      HTMTagsCommands => %w[tree mermaid svg export rebuild cleanup],
      HTMFilesCommands => %w[load load_dir list info unload sync stats],
      ExamplesCommands => %w[setup reset basic timeframe_demo all status],
      DocCommands => %w[db yard yard_server yard_stats fix_anchors clean all]
    }

    expected.each do |klass, commands|
      assert_empty commands - klass.commands.keys, "#{klass} is missing tasks"
    end
  end

  def test_htm_env_for_always_names_the_service_database
    env = { 'USER' => 'robot', 'HTM_DATABASE__URL' => 'postgresql://robot@localhost:5432/htm_development' }
    vars = nil
    _out, err = with_warnings { capture_io { vars = Tasks.new.send(:htm_env_for, 'test', env) } }

    assert_equal({ 'HTM_ENV' => 'test', 'HTM_DATABASE__URL' => 'postgresql://robot@localhost:5432/htm_test' }, vars)
    assert_includes err, "Overriding to use test database"
  end

  def test_htm_env_for_uses_the_service_name_quietly_when_already_right
    env = { 'USER' => 'robot', 'HTM_SERVICE__NAME' => 'memory', 'HTM_DATABASE__URL' => 'postgresql://x/memory_examples' }
    vars = nil
    _out, err = with_warnings { capture_io { vars = Tasks.new.send(:htm_env_for, 'examples', env) } }

    assert_equal 'postgresql://robot@localhost:5432/memory_examples', vars['HTM_DATABASE__URL']
    assert_empty err
  end

  def test_test_command_forces_the_test_database
    command = nil
    capture_io { command = Tasks.new.send(:htm_test_command, ['test/a_test.rb', '-n', '/x y/']) }

    assert_match(%r{\AHTM_ENV=test HTM_DATABASE__URL=postgresql://\S+@localhost:5432/htm_test }, command)
    assert_includes command, "bundle exec ruby -Ilib:test -e "
    assert command.end_with?("-- test/a_test.rb -n /x\\ y/")
  end

  def test_test_command_without_env_leaves_variables_to_the_caller
    command = Tasks.new.send(:htm_test_command, [], env: false)

    assert command.start_with?("bundle exec ruby")
    assert command.end_with?("--")
  end

  def test_env_prefix_escapes_values
    assert_equal "A=1 B=two\\ words ", Tasks.new.send(:env_prefix, { 'A' => '1', 'B' => 'two words' })
  end

  def test_code_stats_counts_files_and_lines
    stats = Tasks.new.send(:code_stats, [__FILE__])

    assert_equal 1, stats[:files]
    assert_equal File.foreach(__FILE__).count, stats[:lines]
  end

  def test_htm_task_turns_an_admin_error_into_an_exit
    task = HTMDbCommands.new
    _out, err = capture_io do
      error = assert_raises(SystemExit) { task.send(:htm_task) { raise HTM::Admin::Error, "nope" } }
      refute_predicate error, :success?
    end

    assert_includes err, "nope"
  end

  def test_htm_task_lets_other_errors_through
    assert_raises(ArgumentError) { HTMDbCommands.new.send(:htm_task) { raise ArgumentError } }
  end

  private

  # Kernel#warn is silent while $VERBOSE is nil, as it is once HTM loads
  def with_warnings
    verbose = $VERBOSE
    $VERBOSE = false
    yield
  ensure
    $VERBOSE = verbose
  end
end

# The examples status report. Guards the regression where it still called
# HTM::ActiveRecordConfig after HTM moved to Sequel, so it always reported
# "Database connected: No". Runs against the test database, not htm_examples.
class ExamplesStatusTest < Minitest::Test
  def setup
    skip_without_database
    HTMLokiFiles.load!
  end

  def test_status_reports_connection_and_table_counts
    report = ExamplesCommands.new.send(:examples_status)

    assert_includes report, "Database connected: Yes"
    %w[nodes robots tags file_sources].each do |table|
      assert_match(/^  #{table}: \d+$/, report)
    end
  end
end

# `asgard help` from the repo root loads every task file, the shared dev/
# ones included when that repository sits beside this one, without a
# clash.
class AsgardHelpTest < Minitest::Test
  def test_help_lists_htm_groups
    out, err, status = Open3.capture3(Gem.ruby, '-W0', Gem.bin_path('asgard', 'asgard'), 'help',
                                      chdir: HTMLokiFiles::ROOT, stdin_data: '')

    assert status.success?, err
    %w[db enrich files tags examples doc test].each do |group|
      assert_match(/^  asgard #{group}\b/, out)
    end
  end
end
