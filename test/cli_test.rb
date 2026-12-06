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
                 schema_dump schema_load rebuild_embeddings rebuild_propositions rebuild_relationships purge_all],
      "enrich" => %w[stats process_embeddings process_tags process_entities process_propositions process_all
                     reprocess_embeddings failed clear_all],
      "entities" => %w[list show nodes related report add remove merge unmerge alias delete graph rebuild],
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
                                        status: nil, min_confidence: nil,
                                        entities: nil, entity_match: "any", entity_type: nil }], received
  end

  def test_recall_passes_entity_filters
    received = run_memory_command(["recall", "travel", "--entity", "Alice Chen", "--entity", "Globex", "--entity-match", "all",
                                   "--entity-type", "person"], :Search, :recall)

    assert_equal({ entities: ["Alice Chen", "Globex"], entity_match: "all", entity_type: "person" },
                 received.last.slice(:entities, :entity_match, :entity_type))
  end

  def test_recall_rejects_an_unknown_entity_match
    _out, err = capture_io { assert_raises(SystemExit) { HTM::CLI.start(%w[recall travel --entity-match most]) } }

    assert_includes err, "Expected '--entity-match' to be one of any, all"
  end

  def test_timeline_of_an_entity
    received = run_memory_command(["timeline", "--entity", "Alice Chen", "--entity-type", "person", "--depth", "3"],
                                  :Search, :entity_timeline)

    assert_equal [["Alice Chen"], { type: "person", depth: 3 }], received
  end

  def test_timeline_takes_a_query_or_an_entity
    _out, err = capture_io do
      error = assert_raises(SystemExit) { run_memory_command(%w[timeline alice --entity Globex], :Search, :timeline) }

      assert_equal 1, error.status
    end

    assert_includes err, "Error: give a QUERY or --entity, not both"
  end

  def test_remember_parses_entities
    received = run_memory_command(["remember", "alice joined", "--entities", "Alice Chen:person", "Globex:organization"],
                                  :Edit, :remember)

    assert_equal [{ name: "Alice Chen", type: "person" }, { name: "Globex", type: "organization" }], received.last[:entities]
  end

  def test_remember_rejects_an_entity_without_a_type
    _out, err = capture_io { assert_raises(SystemExit) { run_memory_command(%w[remember hi --entities Alice], :Edit, :remember) } }

    assert_includes err, 'Error: --entities takes NAME:TYPE (got "Alice")'
  end

  def test_forget_an_entity
    received = run_memory_command(["forget", "--entity", "Alice Chen", "--entity-type", "person"], :Edit, :forget_entity)

    assert_equal [["Alice Chen"], { type: "person" }], received
  end

  def test_forget_an_entity_is_never_permanent
    _out, err = capture_io do
      assert_raises(SystemExit) { run_memory_command(%w[forget --entity Globex --permanent], :Edit, :forget_entity) }
    end

    assert_includes err, "Error: --entity soft deletes only"
  end

  def test_entities_commands_reach_the_console_with_their_type
    settings = nil
    received = nil
    console = Object.new.tap { |c| c.define_singleton_method(:nodes) { |*args, **kw| received = [args, kw] } }
    HTM::Admin::MemoryCommands::Entities.stub(:new, ->(**kw) { (settings = kw) && console }) do
      HTM::Admin::MemoryCommands.stub(:log_to_stderr!, nil) do
        HTM::CLI.start(["entities", "nodes", "Mercury", "--type", "product", "--as-of", "2026-01-01", "-t", "last month", "-l", "3",
                        "--json", "--robot", "r2"])
      end
    end

    assert_equal({ robot: "r2", json: true, full: nil, assume_yes: nil, type: "product" }, settings)
    assert_equal [["Mercury"], { as_of: "2026-01-01", timeframe: "last month", limit: 3 }], received
  end

  def test_each_entities_command_calls_its_console_method
    { %w[list -l 5] => [:list, [], { limit: 5, unmentioned: false }],
      %w[list --unmentioned] => [:list, [], { limit: 20, unmentioned: true }],
      %w[delete Globex] => [:delete, ["Globex"], {}], %w[show Globex] => [:show, ["Globex"], {}],
      %w[related Globex -l 4] => [:related, ["Globex"], { limit: 4 }], %w[report Globex] => [:about, ["Globex"], {}],
      %w[add 42 Globex --type organization] => [:add, [42, "Globex"], {}], %w[remove 42 Globex] => [:remove, [42, "Globex"], {}],
      %w[merge Globix Globex] => [:merge, %w[Globix Globex], {}], %w[unmerge Globix] => [:unmerge, ["Globix"], {}],
      %w[alias Globex GBX] => [:alias_entity, %w[Globex GBX], {}] }.each do |argv, (command, args, kwargs)|
      assert_equal [args, kwargs], run_memory_command(["entities", *argv], :Entities, command), argv.join(" ")
    end
  end

  def test_entities_add_requires_a_type
    _out, err = capture_io { assert_raises(SystemExit) { HTM::CLI.start(%w[entities add 42 Globex]) } }

    assert_match(/No value provided for required options '--type'/, err)
  end

  def test_entities_graph_and_rebuild_reach_the_admin_commands
    drawn = nil
    graph = Object.new.tap { |g| g.define_singleton_method(:write) { |**kw| drawn << kw } }
    HTM::Admin::EntityGraph.stub(:for, ->(*args, **kw) { (drawn = [args, kw]) && graph }) do
      HTM::CLI.start(%w[entities graph Globex --type organization --limit 9 -o g.html --title T])
    end
    confirmed = :unset
    HTM::Admin::EntityCommands.stub(:rebuild, ->(confirm:) { confirmed = confirm }) do
      HTM::CLI.start(%w[entities rebuild --yes])
    end

    assert_equal [["Globex"], { type: "organization", limit: 9 }, { path: "g.html", title: "T" }], drawn
    assert_equal true, confirmed
  end

  def test_enrich_process_entities_reaches_the_admin_command
    called = false
    HTM::Admin::EnrichCommands.stub(:process_entities, -> { called = true }) { HTM::CLI.start(%w[enrich process_entities]) }

    assert called
  end

  def test_an_unknown_entity_prints_its_message_and_exits
    unknown = ->(*) { raise HTM::NotFoundError, 'Entity not found: "Nobody"' }
    console = Object.new.tap { |c| c.define_singleton_method(:show, &unknown) }
    _out, err = capture_io do
      HTM::Admin::MemoryCommands::Entities.stub(:new, ->(**) { console }) do
        HTM::Admin::MemoryCommands.stub(:log_to_stderr!, nil) { assert_raises(SystemExit) { HTM::CLI.start(%w[entities show Nobody]) } }
      end
    end

    assert_equal %(Entity not found: "Nobody"\n), err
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

  # unknown options

  def test_an_unknown_option_is_an_error_naming_it
    { %w[recall ZQREV7 -s fulltext --entities Globex] => "--entities", %w[remember hello --entity Globex] => "--entity",
      %w[timeline alice --entities Globex] => "--entities", %w[forget 4 --nosuch Globex] => "--nosuch",
      %w[entities list --typ person] => "--typ", %w[tags tree --bogus] => "--bogus" }.each do |argv, option|
      _out, err = capture_io do
        error = assert_raises(SystemExit, argv.join(" ")) { run_memory_command(argv, :Search, :recall) }

        assert_equal 1, error.status
      end

      assert_match(/Unknown switches "#{option}"/, err, argv.join(" "))
    end
  end

  def test_text_after_a_double_dash_may_look_like_an_option
    received = run_memory_command(%w[remember --reason typo -- --entities is an option], :Edit, :remember)

    assert_equal ["--entities is an option"], received.first
  end

  # forget takes ids, --matching or --entity

  def test_forget_takes_one_way_of_naming_memories
    [%w[forget 42 --entity Globex], %w[forget --entity Globex --matching text], %w[forget 42 --matching text]].each do |argv|
      _out, err = capture_io do
        error = assert_raises(SystemExit, argv.join(" ")) { run_memory_command(argv, :Edit, :forget_entity) }

        assert_equal 1, error.status
      end

      assert_equal "Error: give node IDs, --matching TEXT or --entity NAME, not several of them\n", err, argv.join(" ")
    end
    assert_includes HTM::CLI.commands["forget"].long_description, "one of the three"
  end

  # configuration errors

  def test_a_configuration_error_is_one_line_and_exit_one
    invalid = -> { raise Anyway::Config::ValidationError, "entity.resolution must be one of: exact, fuzzy, auto (got :bogus)" }
    _out, err = capture_io do
      HTM::Admin::EnrichCommands.stub(:stats, invalid) do
        error = assert_raises(SystemExit) { HTM::CLI.start(%w[enrich stats]) }

        assert_equal 1, error.status
      end
    end

    assert_equal "Configuration error: entity.resolution must be one of: exact, fuzzy, auto (got :bogus)\n" \
                 "Suggestion: Run 'htm env' for the configuration variables.\n", err
  end

  # enrich exit status

  def test_enrich_commands_fail_when_every_node_failed
    %w[process_embeddings process_tags process_entities process_propositions reprocess_embeddings].each do |command|
      _out, err = capture_io do
        HTM::Admin::EnrichCommands.stub(command.to_sym, -> { { ok: 0, failed: 2 } }) do
          error = assert_raises(SystemExit, command) { HTM::CLI.start(["enrich", command]) }

          assert_equal 1, error.status
        end
      end

      assert_equal "Error: nothing was processed: all 2 nodes failed (see the errors above)\n", err, command
    end
  end

  def test_enrich_commands_succeed_when_a_node_did_or_nothing_was_pending
    [{ ok: 1, failed: 3 }, { ok: 0, failed: 0 }, nil].each do |counts|
      HTM::Admin::EnrichCommands.stub(:process_entities, -> { counts }) { HTM::CLI.start(%w[enrich process_entities]) }
    end
  end

  def test_enrich_process_all_fails_when_a_step_failed_every_node
    _out, err = capture_io do
      HTM::Admin::EnrichCommands.stub(:process_all, -> { [{ ok: 2, failed: 0 }, nil, { ok: 0, failed: 1 }] }) do
        assert_raises(SystemExit) { HTM::CLI.start(%w[enrich process_all]) }
      end
    end

    assert_equal "Error: nothing was processed: all 1 nodes failed (see the errors above)\n", err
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
