# frozen_string_literal: true

require "test_helper"
require "htm/mcp/cli"

# HTM::MCP::CLI's helpers and HTM::MCP::ErrorSuggestion, without a database
class MCPCLIHelpersTest < Minitest::Test
  CLI = HTM::MCP::CLI

  # Records the settings assigned to it
  class Recorder
    attr_reader :values

    def initialize = @values = {}

    def method_missing(name, *args)
      return super unless name.end_with?("=")

      @values[name.to_s.delete_suffix("=").to_sym] = args.first
    end

    def respond_to_missing?(name, include_private = false) = name.end_with?("=") || super
  end

  def test_error_suggestion_matching
    suggestion = HTM::MCP::ErrorSuggestion.new(lines: ["x"], all: ["a"], any: %w[b c], none: ["d"])

    assert suggestion.applies_to?("a c")
    refute suggestion.applies_to?("a")
    refute suggestion.applies_to?("a b d")
  end

  def test_error_suggestion_fills_in_the_database_name
    suggestion = HTM::MCP::ErrorSuggestion.new(lines: ["createdb {dbname}"])

    assert_equal ["createdb htm_test"], suggestion.lines_for("htm_test")
    assert_equal ["createdb "], suggestion.lines_for(nil)
  end

  def test_suggestions_tell_a_missing_database_from_a_missing_role
    with_env("HTM_DATABASE__URL" => "postgresql://u@h:5432/mydb") do
      assert_includes CLI.suggestion_lines_for('database "mydb" does not exist'), "  createdb mydb"
    end
    assert_includes CLI.suggestion_lines_for('role "bob" does not exist'), "  createuser -s YOUR_USERNAME"
    assert_equal ["Suggestion: Run 'htm_mcp help' for configuration details."], CLI.suggestion_lines_for("odd")
  end

  def test_print_error_suggestion_writes_to_stderr
    _out, err = with_warnings { capture_io { CLI.print_error_suggestion("Connection refused") } }

    assert_match(/PostgreSQL server is not running/, err)
  end

  def test_migration_entry_and_line
    migration = CLI.migration_entry("/x/20250101000000_create_nodes.rb")

    assert_equal({ version: "20250101000000", name: "20250101000000_create_nodes" }, migration)
    assert_equal "  + 20250101000000_create_nodes", CLI.migration_line(migration, ["20250101000000"])
    assert_equal "  - 20250101000000_create_nodes", CLI.migration_line(migration, [])
  end

  def test_print_migration_status_counts_pending
    migrations = [{ version: "1", name: "1_a" }, { version: "2", name: "2_b" }]

    pending = nil
    out, = capture_io { pending = CLI.print_migration_status(migrations, ["1"]) }

    assert_equal 1, pending
    assert_match(/1 applied, 1 pending/, out)
  end

  def test_print_migration_status_without_files
    pending = nil
    out, = capture_io { pending = CLI.print_migration_status([], []) }

    assert_equal 0, pending
    assert_match(/No migration files found/, out)
  end

  def test_stats_lines
    counts = { nodes: 5, deleted: 1, with_embeddings: 4, tags: 3, robots: 2, files: 0, db_size: "9 MB" }

    lines = CLI.stats_lines(counts)

    assert_equal "Nodes:   5 active, 1 deleted, 4 with embeddings", lines.first
    assert_equal "Database size: 9 MB", lines.last
  end

  def test_config_for_env_merges_the_environment_over_defaults
    data = { defaults: { a: 1, b: { c: 2, d: 3 } }, test: { b: { d: 4 } } }

    assert_equal({ a: 1, b: { c: 2, d: 4 } }, CLI.config_for_env(data, :test))
    assert_equal({}, CLI.config_for_env({}, :test))
  end

  def test_apply_scalars_skips_missing_values_but_keeps_false_telemetry
    target = Recorder.new

    CLI.apply_scalars(target, { week_start: :monday, log_level: nil, telemetry_enabled: false })

    assert_equal({ week_start: :monday, telemetry_enabled: false }, target.values)
  end

  def test_assign_values_skips_nil
    target = Recorder.new

    CLI.assign_values(target, { a: 1, b: nil })

    assert_equal({ a: 1 }, target.values)
  end

  def test_unknown_option_and_command_exit
    _out, err = with_warnings { capture_io { assert_raises(SystemExit) { CLI.run(["-x"]) } } }
    assert_match(/Unknown option: -x/, err)

    _out, err = with_warnings { capture_io { assert_raises(SystemExit) { CLI.run(["bogus"]) } } }
    assert_match(/Unknown command: bogus/, err)
  end

  def test_server_commands_return_false
    assert_equal false, CLI.run([])
    assert_equal false, CLI.run(["STDIO"])
  end

  def test_version_command
    out, = capture_io { assert CLI.run(["--version"]) }

    assert_equal "HTM #{HTM::VERSION}\n", out
  end

  def test_config_flag_without_a_path_prints_defaults_and_exits
    out, = capture_io { assert_raises(SystemExit) { CLI.handle_config_option(%w[--config version]) } }

    assert_match(/defaults:/, out)
  end

  def test_handle_config_option_without_the_flag
    args = ["stats"]

    assert_nil CLI.handle_config_option(args)
    assert_equal ["stats"], args
  end

  private

  # Kernel#warn is silent while $VERBOSE is nil
  def with_warnings
    verbose = $VERBOSE
    $VERBOSE = false
    yield
  ensure
    $VERBOSE = verbose
  end

  def with_env(values)
    saved = values.keys.to_h { [it, ENV.fetch(it, nil)] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    saved.each { |key, value| ENV[key] = value }
  end
end
