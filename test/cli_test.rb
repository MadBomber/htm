# frozen_string_literal: true

require "test_helper"
require "yaml"
require "minitest/mock"
require "htm/cli"
require "htm/admin"

# The htm command line (HTM::CLI), without a database
class CLITest < Minitest::Test
  def test_each_group_has_its_commands
    expected = {
      "db" => %w[create setup migrate status drop reset verify console seed info stats
                 schema_dump schema_load rebuild_embeddings rebuild_propositions purge_all],
      "enrich" => %w[stats process_embeddings process_tags process_propositions process_all
                     reprocess_embeddings failed clear_all],
      "files" => %w[load load_dir list info unload sync stats],
      "robots" => %w[list work once status],
      "tags" => %w[list search popular pairs nodes topic tree mermaid svg export graph rebuild
                   restore_plurals cleanup],
      "wm" => %w[list context clear]
    }

    assert_equal expected.keys.sort, HTM::CLI.subcommands.sort
    expected.each do |group, commands|
      assert_empty commands - HTM::CLI.subcommand_classes[group].commands.keys, "#{group} is missing commands"
    end
  end

  def test_arguments_reach_the_admin_command
    received = nil
    HTM::Admin::TagCommands.stub(:tree, ->(prefix) { received = prefix }) do
      HTM::CLI.start(%w[tags tree database])
    end

    assert_equal "database", received
  end

  def test_options_reach_the_admin_command
    received = nil
    HTM::Admin::FileCommands.stub(:load, ->(path, force:) { received = [path, force] }) do
      HTM::CLI.start(%w[files load docs/a.md --force])
    end

    assert_equal ["docs/a.md", true], received
  end

  def test_memory_commands_are_at_the_root
    assert_empty %w[recall remember show forget restore deleted purge tag untag related timeline first_mention confirm propositions stats] -
                 HTM::CLI.commands.keys
  end

  def test_search_runs_recall_with_its_options
    received = run_memory_command(%w[search vector storage -s fulltext -l 3 -m version:2 -t today], :Search, :recall)

    assert_equal [["vector storage"], { strategy: "fulltext", limit: 3, timeframe: "today", metadata: { "version" => 2 },
                                        query_tags: nil, with_relevance: nil,
                                        time_axis: "event", as_of: nil, include_history: false,
                                        status: nil, min_confidence: nil }], received
  end

  def test_recall_knowledge_filters
    received = run_memory_command(%w[recall alice --status asserted extracted --min-confidence 0.7], :Search, :recall)

    assert_equal [%w[asserted extracted], 0.7], received.last.values_at(:status, :min_confidence)
  end

  def test_remember_knowledge_options
    received = run_memory_command(%w[remember Alice moved --status inferred --confidence 0.6 --evidence 12 15],
                                  :Edit, :remember)

    assert_equal ['inferred', 0.6, [12, 15]], received.last.values_at(:status, :confidence, :evidence)
  end

  def test_confirm_passes_evidence_reason_and_confidence
    received = run_memory_command(%w[confirm 88 -e 91 92 --reason checked --confidence 0.9], :Edit, :confirm)

    assert_equal [[88], { evidence: [91, 92], reason: 'checked', confidence: 0.9 }], received
  end

  def test_first_mention_runs_with_its_options
    received = run_memory_command(%w[first_mention alice moved -s hybrid -l 9 -t today], :Search, :first_mention)

    assert_equal [['alice moved'], { strategy: 'hybrid', limit: 9, timeframe: 'today' }], received
  end

  def test_recall_history_flag
    received = run_memory_command(%w[recall alice --history], :Search, :recall)

    assert received.last[:include_history]
  end

  def test_timeline_runs_with_its_options
    received = run_memory_command(%w[timeline where alice lives -s hybrid -l 2 --depth 4], :Search, :timeline)

    assert_equal [["where alice lives"], { strategy: "hybrid", limit: 2, depth: 4 }], received
  end

  def test_remember_passes_supersedes
    received = run_memory_command(%w[remember alice lives in berlin --supersedes 4 5 --reason moved --transition changed],
                                  :Edit, :remember)

    assert_equal({ supersedes: [4, 5], reason: "moved", transition: "changed" },
                 received.last.slice(:supersedes, :reason, :transition))
  end

  def test_remember_passes_event_time_options
    received = run_memory_command(%w[remember shipped v2 --occurred-at 2026-03-03 --valid-until 2026-04-01], :Edit, :remember)

    assert_equal ["shipped v2"], received.first
    assert_equal({ occurred_at: "2026-03-03", valid_until: "2026-04-01" }, received.last.slice(:occurred_at, :valid_until))
  end

  def test_recall_passes_time_axis_and_as_of
    received = run_memory_command(%w[recall deploys --time-axis recorded --as-of 2026-01-01], :Search, :recall)

    assert_equal({ time_axis: "recorded", as_of: "2026-01-01" }, received.last.slice(:time_axis, :as_of))
  end

  def test_forget_turns_ids_into_integers
    assert_equal [[[4, 2]], { permanent: nil }], run_memory_command(%w[forget 4 2], :Edit, :forget)
  end

  def test_a_bad_node_id_exits_non_zero
    _out, err = capture_io do
      HTM::Admin::MemoryCommands.stub(:log_to_stderr!, nil) do
        assert_raises(SystemExit) { HTM::CLI.start(%w[show 4x]) }
      end
    end

    assert_includes err, "not a node ID: 4x"
  end

  def test_unknown_command_exits_non_zero
    _out, err = capture_io do
      error = assert_raises(SystemExit) { HTM::CLI.start(%w[db no_such_command]) }
      refute_predicate error, :success?
    end

    assert_includes err, "no_such_command"
  end

  def test_version
    out, = capture_io { HTM::CLI.start(["--version"]) }

    assert_equal "htm #{HTM::VERSION}\n", out
  end

  def test_config_prints_the_defaults
    out, = capture_io { HTM::CLI.start(["config"]) }

    assert_equal File.read(File.expand_path("../lib/htm/config/defaults.yml", __dir__)), out
  end

  def test_htm_task_turns_an_admin_error_into_an_exit
    _out, err = capture_io do
      error = assert_raises(SystemExit) { HTM::CLI::Db.new.send(:htm_task) { raise HTM::Admin::Error, "nope" } }
      refute_predicate error, :success?
    end

    assert_equal "nope\n", err
  end

  def test_htm_task_suggests_a_fix_for_a_database_error
    _out, err = capture_io do
      assert_raises(SystemExit) { HTM::CLI::Db.new.send(:htm_task) { raise Sequel::DatabaseConnectionError, "Connection refused" } }
    end

    assert_match(/PostgreSQL server is not running/, err)
  end

  def test_htm_task_lets_other_errors_through
    assert_raises(ArgumentError) { HTM::CLI::Db.new.send(:htm_task) { raise ArgumentError } }
  end

  private

  # Run +argv+ with the +name+ console's +command+ stubbed; return the arguments it got
  def run_memory_command(argv, name, command)
    received = nil
    console = HTM::Admin::MemoryCommands.const_get(name)
    console.stub(:new, ->(**) { Object.new.tap { |c| c.define_singleton_method(command) { |*args, **kw| received = [args, kw] } } }) do
      HTM::Admin::MemoryCommands.stub(:log_to_stderr!, nil) { HTM::CLI.start(argv) }
    end
    received
  end
end

# HTM::CLI::ErrorSuggestion: fix-it hints for database errors
class CLIErrorSuggestionTest < Minitest::Test
  Suggestion = HTM::CLI::ErrorSuggestion

  def test_matching
    suggestion = Suggestion.new(lines: ["x"], all: ["a"], any: %w[b c], none: ["d"])

    assert suggestion.applies_to?("a c")
    refute suggestion.applies_to?("a")
    refute suggestion.applies_to?("a b d")
  end

  def test_fills_in_the_database_name
    suggestion = Suggestion.new(lines: ["createdb {dbname}"])

    assert_equal ["createdb htm_test"], suggestion.lines_for("htm_test")
    assert_equal ["createdb "], suggestion.lines_for(nil)
  end

  def test_tells_a_missing_database_from_a_missing_role
    assert_includes Suggestion.for_error('database "mydb" does not exist', "postgresql://u@h:5432/mydb"), "  createdb mydb"
    assert_includes Suggestion.for_error('role "bob" does not exist', nil), "  createuser -s YOUR_USERNAME"
    assert_equal ["Suggestion: Run 'htm env' for the configuration variables."], Suggestion.for_error("odd", nil)
  end
end

# HTM::CLI::ConfigFile: the --config option
class CLIConfigFileTest < Minitest::Test
  ConfigFile = HTM::CLI::ConfigFile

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

  def test_for_env_merges_the_environment_over_defaults
    data = { defaults: { a: 1, b: { c: 2, d: 3 } }, test: { b: { d: 4 } } }

    assert_equal({ a: 1, b: { c: 2, d: 4 } }, ConfigFile.for_env(data, :test))
    assert_equal({}, ConfigFile.for_env({}, :test))
  end

  def test_apply_scalars_skips_missing_values_but_keeps_false_telemetry
    target = Recorder.new

    ConfigFile.apply_scalars(target, { week_start: :monday, log_level: nil, telemetry_enabled: false })

    assert_equal({ week_start: :monday, telemetry_enabled: false }, target.values)
  end

  def test_missing_file_exits
    _out, err = capture_io { assert_raises(SystemExit) { ConfigFile.load("/no/such/htm.yml") } }

    assert_includes err, "Config file not found"
  end
end

# `htm env` documents configuration environment variables. Each one must
# name a real key in the bundled defaults.yml schema, and any default it
# quotes must match that schema, or users set variables that do nothing.
class CLIEnvironmentHelpTest < Minitest::Test
  DEFAULTS_PATH = File.expand_path("../lib/htm/config/defaults.yml", __dir__)

  # HTM_ENV selects the environment and HTM_ROBOT_NAME the CLI's robot; neither is a config key.
  NON_CONFIG_VARS = %w[HTM_ENV HTM_ROBOT_NAME].freeze

  def setup
    @defaults = YAML.safe_load_file(DEFAULTS_PATH, permitted_classes: [Symbol])["defaults"]
    @help, _err = capture_io { HTM::CLI.start(["env"]) }
  end

  def test_every_documented_env_var_maps_to_a_config_key
    names = @help.scan(/\bHTM_[A-Z_]+\b/).uniq - NON_CONFIG_VARS
    refute_empty names

    unknown = names.reject { |name| key_path_exists?(key_path(name)) }

    assert_empty unknown, "htm env lists variables with no matching key in defaults.yml"
  end

  def test_documented_defaults_match_defaults_yml
    mismatches = @help.scan(/^\s+(HTM_[A-Z_]+)\s.*\(default: ([^)]+)\)/).filter_map do |name, documented|
      next if NON_CONFIG_VARS.include?(name)

      actual = @defaults.dig(*key_path(name))
      "#{name}: htm env says #{documented}, defaults.yml says #{actual}" unless documented == actual.to_s
    end

    assert_empty mismatches
  end

  def test_job_backends_include_every_supported_backend
    line = @help.lines.find { |l| l.include?("HTM_JOB__BACKEND") }

    %w[fiber thread inline active_job sidekiq].each do |backend|
      assert_includes line, backend
    end
  end

  private

  def key_path(env_name)
    env_name.delete_prefix("HTM_").downcase.split("__")
  end

  def key_path_exists?(path)
    *parents, leaf = path
    container = parents.empty? ? @defaults : @defaults.dig(*parents)
    container.is_a?(Hash) && container.key?(leaf)
  end
end

# The MCP server refuses to start without a database configured anywhere
# HTM.config reads from (env, --config file, ~/.config/htm/htm.yml), not
# only ENV.
class MCPServerDatabaseConfigTest < Minitest::Test
  def setup
    require "htm/mcp/server"
  end

  def test_passes_when_htm_config_has_a_database
    config = Struct.new(:database_configured?).new(true)

    HTM.stub(:config, config) { HTM::MCP::Server.check_database_config! }

    pass
  end

  def test_exits_when_no_database_is_configured
    config = Struct.new(:database_configured?).new(false)

    HTM.stub(:config, config) do
      capture_io { assert_raises(SystemExit) { HTM::MCP::Server.check_database_config! } }
    end
  end
end
