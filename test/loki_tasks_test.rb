# frozen_string_literal: true

require_relative 'test_helper'
require 'asgard'
require 'open3'
require 'stringio'

# Loads the repo-only task files (test, examples, doc, bench) into this process's
# asgard Tasks class once. Not .loki itself, which also imports the shared
# dev/ files.
module HTMLokiFiles
  ROOT = File.expand_path('..', __dir__)

  def self.load!
    @load ||= begin
      %w[test.loki examples.loki doc.loki bench.loki ci.loki].each { import File.join(Asgard.glob_escape(ROOT), it) }
      true
    end
  end
end

class LokiTasksTest < Minitest::Test
  def setup
    HTMLokiFiles.load!
  end

  def test_subcommands_are_registered
    %w[examples doc bench].each do |name|
      assert_includes Tasks.subcommands, name
    end
  end

  def test_each_group_has_the_converted_tasks
    expected = {
      ExamplesCommands => %w[setup reset basic timeframe_demo pubmed pubmed_graph pubmed_atlas all status],
      DocCommands => %w[db yard yard_server yard_stats fix_anchors clean all],
      BenchCommands => %w[setup run_bench report diff check]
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

    # Under parallel_tests the worker's own service (htm3 -> htm3_test)
    service = ENV.fetch('HTM_SERVICE__NAME', 'htm')
    assert_match(%r{\AHTM_ENV=test HTM_DATABASE__URL=postgresql://\S+@localhost:5432/#{service}_test }, command)
    assert_includes command, "bundle exec ruby -Ilib:test -e "
    assert command.end_with?("-- test/a_test.rb -n /x\\ y/")
  end

  def test_test_command_without_env_leaves_variables_to_the_caller
    command = Tasks.new.send(:htm_test_command, [], env: false)

    assert command.start_with?("bundle exec ruby")
    assert command.end_with?("--")
  end

  def test_bench_runs_always_use_the_bench_database
    command = nil
    capture_io { command = BenchCommands.new.send(:bench_command, 'run', ['--without-source', 'vector']) }

    service = ENV.fetch('HTM_SERVICE__NAME', 'htm')
    assert_match(%r{\AHTM_ENV=bench HTM_DATABASE__URL=postgresql://\S+@localhost:5432/#{service}_bench }, command)
    assert command.end_with?("bundle exec ruby bench/bin/run --without-source vector")
  end

  def test_worker_env_names_the_workers_own_service_and_database
    env  = { 'USER' => 'robot', 'HTM_DATABASE__URL' => 'postgresql://robot@localhost:5432/htm_test' }
    vars = Tasks.new.send(:worker_env, 'htm', 3, env)

    assert_equal({ 'HTM_ENV' => 'test', 'HTM_DATABASE__URL' => 'postgresql://robot@localhost:5432/htm3_test',
                   'HTM_SERVICE__NAME' => 'htm3' }, vars)
  end

  def test_migration_versions_is_nil_for_a_missing_database
    assert_nil Tasks.new.send(:migration_versions, 'htm_no_such_database_test')
  end

  def test_a_worker_database_missing_an_earlier_migration_is_migrated
    tasks    = Tasks.new
    applied  = { 'htm_test' => '00019,00020,00024', 'htm2_test' => '00019,00024', 'htm3_test' => '00019,00020,00024' }
    commands = []

    ENV.stub(:[], ->(name) { name == 'HTM_SERVICE__NAME' ? 'htm' : ENV.fetch(name, nil) }) do
      tasks.stub(:migration_versions, ->(name) { applied[name] }) do
        tasks.stub(:htm_db!, ->(command, env) { commands << [command, env['HTM_SERVICE__NAME']] }) do
          assert_equal [%w[htm2_test migrated]], tasks.send(:prepare_worker_databases, 3)
        end
      end
    end

    assert_equal [%w[migrate htm2]], commands
  end

  def test_a_required_gate_that_was_skipped_or_is_absent_is_missing
    results = Tasks::REQUIRED_GATES.to_h { [it, :pass] }.merge(reek_check: :warn, fasterer_check: :skip)

    assert_empty Tasks.new.send(:missing_gates, results)
    assert_equal %i[flay_check typos_check], Tasks.new.send(:missing_gates, results.except(:flay_check).merge(typos_check: :skip))
  end

  def test_env_prefix_escapes_values
    assert_equal "A=1 B=two\\ words ", Tasks.new.send(:env_prefix, { 'A' => '1', 'B' => 'two words' })
  end

  def test_code_stats_counts_files_and_lines
    stats = Tasks.new.send(:code_stats, [__FILE__])

    assert_equal 1, stats[:files]
    assert_equal File.foreach(__FILE__).count, stats[:lines]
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
    %w[examples doc test].each do |group|
      assert_match(/^  asgard #{group}\b/, out)
    end
  end
end

# htm_cli.loki: htm-cli's code by load path, never by activating the gem
class HTMCliPathTest < Minitest::Test
  def setup
    HTMLokiFiles.load!
    @own = File.join(HTMLokiFiles::ROOT, 'lib')
  end

  def test_lib_dirs_prefers_the_sibling_checkout
    Dir.mktmpdir do |sibling|
      assert_equal [sibling], HTMCliPath.lib_dirs(sibling:)
    end
  end

  def test_lib_dirs_falls_back_to_the_installed_gem
    dirs = HTMCliPath.lib_dirs(sibling: '/no/such/checkout')

    assert_equal Gem::Specification.find_by_name('htm-cli').full_require_paths, dirs
  end

  def test_add_puts_this_checkout_and_htm_cli_on_an_empty_load_path
    load_path = []
    added = HTMCliPath.add!(load_path)

    assert_equal [@own, *HTMCliPath.lib_dirs], added
    assert_equal added.sort, load_path.sort
    assert HTMCliPath.on?(load_path)
    refute HTMCliPath.on?([@own])
  end

  def test_add_changes_nothing_when_both_are_there
    load_path = [@own, *HTMCliPath.lib_dirs]

    assert_empty HTMCliPath.add!(load_path)
    assert_equal [@own, *HTMCliPath.lib_dirs], load_path
  end

  def test_the_tasks_do_not_activate_the_htm_cli_gem
    out, status = Open3.capture2e({ 'BUNDLE_GEMFILE' => nil, 'RUBYOPT' => nil }, 'asgard', 'doc', 'help', chdir: HTMLokiFiles::ROOT)

    assert_predicate status, :success?, out
    refute_match(/ConflictError/, out)
  end
end
