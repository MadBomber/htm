# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "minitest/mock"

# Registering extensions; none of these needs a database
class DatabaseExtensionRegistryTest < Minitest::Test
  def setup
    @registry = HTM::Database::ExtensionRegistry.new(HTM::Database::TABLES)
  end

  def test_names_come_from_the_extension_name
    extension = @registry.register(:xyzzy, __dir__)

    assert_equal ["xyzzy_", :xyzzy_schema_migrations, __dir__], [extension.prefix, extension.versions_table, extension.dir]
    assert_equal [extension], @registry.to_a
  end

  def test_registering_the_same_extension_again_changes_nothing
    first = @registry.register(:xyzzy, __dir__)

    assert_same first, @registry.register("xyzzy", "#{__dir__}/../test")
    assert_equal 1, @registry.count
  end

  def test_register_extension_adds_to_the_extensions_of_the_process
    HTM::Database.stub(:extensions, @registry) do
      extension = HTM::Database.register_extension(:xyzzy, migrations: Pathname(__dir__))

      assert_same extension, @registry.first
    end
    assert_empty HTM::Database.extensions.to_a
  end

  def test_refuses_names_that_are_not_short_identifiers
    ["", "Xyzzy", "1abc", "a-b", "a b", "xyzzy_", "a__b", "x\ny", "x" * 31].each do |name|
      assert_match(/a name is at most 30/, refusal(name), name.inspect)
    end
  end

  def test_refuses_the_start_of_an_htm_table_name
    { "node" => "nodes", "tag" => "tags", "robot" => "robots", "file" => "file_sources", "schema" => "schema_migrations" }
      .each { |name, table| assert_match(/HTM's table #{table} begins with it/, refusal(name)) }
  end

  def test_refuses_a_prefix_that_overlaps_a_registered_one
    @registry.register(:foo_bar, __dir__)

    assert_match(/could not be told from those of foo_bar/, refusal("foo"))
    assert_match(/could not be told from those of foo_bar/, refusal("foo_bar_baz"))
    assert_match(/could not be told from those of foo_bar/, refusal("foo_bar", Dir.tmpdir))
    assert @registry.register(:foob, __dir__)
  end

  def test_refuses_a_missing_directory
    assert_match(%r{there is no directory /nowhere/at/all}, refusal("xyzzy", "/nowhere/at/all"))
  end

  def test_owns_relations_with_the_prefix_but_no_functions
    @registry.register(:xyzzy, __dir__)

    assert @registry.owns?("table", "xyzzy_authors")
    refute @registry.owns?("table", "xyzzyauthors")
    refute @registry.owns?("function", "xyzzy_touch()")
    refute @registry.owns?("table", "xyzzy_schema.authors")
  end

  private

  def refusal(name, dir = __dir__)
    assert_raises(HTM::ValidationError) { @registry.register(name, dir) }.message
  end
end

class DatabaseCatalogDiffTest < Minitest::Test
  Catalog = HTM::Database::Catalog

  def test_diff_describes_each_change
    before = { %w[table a] => { "" => "", "column x" => "text", "column y" => "text" }, %w[table gone] => { "" => "" } }
    after  = { %w[table a] => { "" => "", "column x" => "integer", "column z" => "text" }, %w[table new] => { "" => "" } }

    assert_equal ["table a: column x changed from (text) to (integer)", "table a: column y missing",
                  "table a: column z added (text)", "table gone: missing", "table new: added"],
                 Catalog.diff(before, after).map(&:to_s)
    assert_empty Catalog.diff(before, before)
  end

  def test_rehome_moves_only_what_the_file_creates
    sql = "CREATE TABLE public.nodes (e public.sparsevec(3));\nCREATE INDEX i ON public.nodes USING gin (c public.gin_trgm_ops);"

    assert_equal sql.gsub("public.nodes", "htm_drift.nodes"), HTM::Database::Drift.rehome(sql)
  end
end

# HTM::Migration.assert and finding the class of a migration file
class DatabaseMigrationClassTest < Minitest::Test
  Migrations = HTM::Database::Migrations

  def test_failed_assertions_lists_the_messages_that_do_not_hold
    migration = Class.new(HTM::Migration) do
      assert("one is one") { db == :db }
      assert("two is one") { false }
    end

    assert_equal ["two is one"], migration.new(:db).failed_assertions
    assert_empty HTM::Migration.new(:db).failed_assertions
  end

  def test_assertions_of_a_base_class_are_checked_before_its_own
    base  = Class.new(HTM::Migration) { assert("base") { false } }
    child = Class.new(base) { assert("child") { false } }

    assert_equal %w[base child], child.new(:db).failed_assertions
    assert_equal %w[base], base.new(:db).failed_assertions
    assert_equal %w[base], Class.new(base).new(:db).failed_assertions
  end

  def test_two_files_with_one_number_are_refused
    Dir.mktmpdir do |dir|
      %w[00001_a 00002_b 2_c].each { File.write(File.join(dir, "#{it}.rb"), "") }
      set = Migrations::Core.new("xyzzy", dir, :xyzzy_schema_migrations)

      assert_equal "xyzzy has several migrations with one number: 00002_b.rb and 2_c.rb",
                   assert_raises(HTM::MigrationError) { Migrations.files(set) }.message
      assert_raises(HTM::MigrationError) { Migrations.available(set) }
    end
  end

  def test_migration_class_ignores_other_constants_and_defines_none_globally
    with_file("LIMIT = 3\nclass Oddly_NAMED < HTM::Migration\nend") do |file|
      assert_operator Migrations.migration_class(file), :<, HTM::Migration
    end
    refute Object.const_defined?(:Oddly_NAMED)
  end

  def test_migration_class_refuses_a_file_without_exactly_one
    with_file("module Mine\n  class A < HTM::Migration\n  end\nend") do |file|
      assert_match(/it defines 0/, assert_raises(HTM::MigrationError) { Migrations.migration_class(file) }.message)
    end
    with_file("class A < HTM::Migration\nend\nclass B < HTM::Migration\nend") do |file|
      assert_match(/it defines 2/, assert_raises(HTM::MigrationError) { Migrations.migration_class(file) }.message)
    end
  end

  private

  def with_file(source)
    Dir.mktmpdir do |dir|
      file = File.join(dir, "00001_x.rb")
      File.write(file, source)
      yield file
    end
  end
end

# Extensions against a database of their own, which starts empty: creating it
# and running HTM's migrations once takes about a second. Tests share it, and
# each drops the extensions it made.
class DatabaseExtensionTest < Minitest::Test
  Database = HTM::Database
  # From the test database's name, so parallel workers and worktrees have one each
  NAME = "#{HTM.config.database_config[:database]}_extensions".freeze

  CREATE_AUTHORS = <<~RUBY
    class CreateAuthors < HTM::Migration
      def up
        create_table(:PREFIX_authors) do
          primary_key :id
          String :name, text: true
          foreign_key :node_id, :nodes, type: :Bignum, on_delete: :cascade
        end
      end
    end
  RUBY

  class << self
    # @return [Sequel::Database] the empty database, made on first use
    def scratch
      @scratch ||= begin
        HTM.db.run("DROP DATABASE IF EXISTS #{NAME} WITH (FORCE)")
        HTM.db.run("CREATE DATABASE #{NAME} TEMPLATE template0")
        Minitest.after_run { drop_scratch }
        Sequel.connect(HTM::SequelConfig.build_connection_string(HTM.config.database_config.except(:url).merge(database: NAME)),
                       max_connections: 2)
      end
    end

    def drop_scratch
      @scratch.disconnect
      HTM.db.run("DROP DATABASE IF EXISTS #{NAME} WITH (FORCE)")
    end
  end

  def setup
    skip_without_database
    @db = self.class.scratch
    @registry = Database::ExtensionRegistry.new(Database::TABLES)
    @dirs = []
  end

  def teardown
    return unless @db

    with_conn { |conn| [*@registry, *@forgotten].each { |extension| quietly { Database::Teardown.drop_extension(conn, extension) } } }
    @dirs.each { FileUtils.rm_rf(it) }
  end

  def test_setup_creates_htm_then_the_extension_and_a_second_run_changes_nothing
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS,
                     "00002_add_country" => migration("alter_table(:xyzzy_authors) { add_column :country, String }"))
    first = quietly { on_scratch { Database.setup } }

    assert_operator first.index("00025_add_trigram_search_index"), :<, first.index("00001_create_authors")
    assert_equal %w[00001 00002], versions(:xyzzy)
    assert_equal %i[id name node_id country], @db[:xyzzy_authors].columns

    before = Database::Catalog.snapshot(@db)
    second = quietly { on_scratch { Database.setup } }

    refute_includes second, "-->"
    assert_equal before, Database::Catalog.snapshot(@db)
  end

  def test_a_migration_that_raises_leaves_nothing_behind
    register(:xyzzy, "00001_boom" => migration("create_table(:xyzzy_a) { Integer :id }; raise 'boom'"))

    assert_equal "boom", assert_raises(RuntimeError) { migrate }.message
    refute @db.table_exists?(:xyzzy_a)
    assert_empty versions(:xyzzy)
  end

  def test_a_table_without_the_prefix_is_refused_by_name
    register(:xyzzy, "00001_stray" => migration("create_table(:authors) { Integer :id }"))

    assert_includes refusal, "table authors: added"
    refute @db.table_exists?(:authors)
    assert_empty versions(:xyzzy)
  end

  def test_two_extensions_may_have_the_same_migration_file
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS)
    register(:plugh, "00001_create_authors" => CREATE_AUTHORS)
    migrate

    assert @db.table_exists?(:xyzzy_authors)
    assert @db.table_exists?(:plugh_authors)
  end

  def test_changes_to_what_is_not_its_own_are_rolled_back_and_named
    register(:plugh, "00001_create_authors" => CREATE_AUTHORS)
    {
      "alter_table(:nodes) { drop_column :metadata }" => "table nodes: column metadata missing",
      "run 'ALTER TABLE nodes ALTER COLUMN content DROP NOT NULL'" => "table nodes: column content changed",
      "run 'ALTER TABLE nodes RENAME TO xyzzy_nodes'" => "table nodes: missing",
      "run 'CREATE INDEX xyzzy_i ON nodes (id)'" => "table nodes: index xyzzy_i added",
      "run 'ALTER TABLE nodes DISABLE TRIGGER nodes_event_time'" => "table nodes: trigger nodes_event_time changed",
      "run 'ALTER TABLE nodes ADD CONSTRAINT c CHECK (id > 0)'" => "table nodes: constraint c added",
      "run 'DROP TABLE plugh_authors'" => "table plugh_authors: missing",
      "run 'CREATE SCHEMA xyzzy_own; CREATE TABLE xyzzy_own.authors (id int)'" => "schema xyzzy_own: added\n  - table xyzzy_own.authors: added",
      "run 'CREATE RULE xyzzy_r AS ON DELETE TO nodes DO INSTEAD NOTHING'" => "table nodes: rule xyzzy_r added",
      "run 'CREATE POLICY xyzzy_p ON nodes USING (id > 0)'" => "table nodes: policy xyzzy_p added",
      "run 'CREATE TABLE xyzzy_x () INHERITS (nodes)'" => "table nodes: child xyzzy_x added",
      "run 'ALTER SEQUENCE nodes_id_seq INCREMENT BY 5'" => "table nodes: sequence nodes_id_seq changed",
      "run 'ALTER TABLE recall_logs SET UNLOGGED'" => "table recall_logs: changed",
      "run 'ALTER FUNCTION nodes_event_time() SECURITY DEFINER'" => "function nodes_event_time(): changed",
      "run 'CREATE TYPE xyzzy_pair AS (a int, b text)'" => "type xyzzy_pair: added",
      "run 'CREATE DOMAIN xyzzy_age AS int CHECK (VALUE > 0)'" => "type xyzzy_age: added",
      "run 'CREATE TEXT SEARCH CONFIGURATION xyzzy_ts (COPY = english)'" => "text search configuration xyzzy_ts: added",
      "run \"CREATE TYPE xyzzy_mood AS ENUM ('ok')\"" => "type xyzzy_mood: added",
      "run 'CREATE FUNCTION xyzzy_one() RETURNS int LANGUAGE sql AS $$ SELECT 1 $$'" => "function xyzzy_one(): added"
    }.each_with_index do |(change, message), i|
      @registry.instance_variable_get(:@extensions).reject! { it.name == "xyzzy" }
      register(:xyzzy, "#{i}_harm" => migration(change))
      assert_includes refusal, message
    end

    assert @db[:nodes].columns.include?(:metadata)
    assert_empty versions(:xyzzy)
  end

  def test_changes_in_another_schema_are_seen
    migrate
    @db.run("CREATE SCHEMA others; CREATE TABLE others.notes (id int)")
    register(:xyzzy, "00001_harm" => migration("run 'ALTER TABLE others.notes ADD COLUMN x int'"))

    assert_includes refusal, "table others.notes: column x added (integer)"
    assert_equal ["schema others: added"], drift
  ensure
    @db&.run("DROP SCHEMA IF EXISTS others CASCADE")
  end

  def test_an_extension_may_have_views_partitions_and_sequences_of_its_own
    register(:xyzzy, "00001_all" => migration(<<~BODY))
      run 'CREATE TABLE xyzzy_logs (id bigserial, at date) PARTITION BY RANGE (at)'
      run "CREATE TABLE xyzzy_logs_1 PARTITION OF xyzzy_logs FOR VALUES FROM ('2026-01-01') TO ('2027-01-01')"
      run 'CREATE SEQUENCE xyzzy_numbers'
      run 'CREATE MATERIALIZED VIEW xyzzy_count AS SELECT count(*) FROM nodes'
      run 'CREATE POLICY p ON xyzzy_logs USING (true)'
    BODY
    migrate

    assert_equal %w[00001], versions(:xyzzy)
    assert_empty drift
  end

  def test_the_second_of_two_processes_waits_and_finds_nothing_pending
    register(:xyzzy, "00001_slow" => migration("run 'SELECT pg_sleep(0.3)'; create_table(:xyzzy_slow) { Integer :id }"))
    out = quietly { on_scratch { Array.new(2) { Thread.new { Database.migrate } }.each(&:join) } }

    assert_equal 1, out.scan("--> Running 00001_slow").size
    assert_includes out, "Another process is migrating"
    assert_equal 0, @db[:pg_locks].where(locktype: "advisory", database: @db[:pg_database].where(datname: NAME).select(:oid)).count
  end

  def test_the_lock_is_released_when_a_migration_fails
    register(:xyzzy, "00001_boom" => migration("raise 'boom'"))
    assert_raises(RuntimeError) { migrate }

    @db.synchronize do
      assert_equal "free", Thread.new { Database::Migrations.locked(@db) { "free" } }.value
    end
  end

  def test_drop_and_dump_refuse_tables_of_an_unregistered_extension
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS)
    migrate
    forget_registration

    [proc { Database.drop }, proc { Database.dump_schema }].each do |action|
      message = assert_raises(HTM::DatabaseError) { quietly { on_scratch(&action) } }.message

      assert_includes message, "xyzzy_authors, xyzzy_schema_migrations"
      assert_includes message, "register_extension"
    end
    assert_equal 1, @db[:pg_constraint].where(conname: "xyzzy_authors_node_id_fkey").count
  end

  def test_dump_can_leave_an_unregistered_extension_out
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS)
    migrate
    forget_registration
    left_out = nil
    Database::SchemaFile.stub(:dump, ->(_config, extensions) { left_out = extensions.map(&:name) }) do
      on_scratch { Database.dump_schema(unregistered: :leave_out) }
    end

    assert_equal %w[xyzzy], left_out
  end

  def test_drop_can_take_an_unregistered_extension_along
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS)
    migrate
    forget_registration
    quietly { on_scratch { Database.drop(unregistered: :drop) } }

    refute @db.table_exists?(:xyzzy_authors)
    refute @db.table_exists?(:nodes)
  end

  def test_an_assertion_that_fails_stops_the_migration
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS)
    migrate
    @db[:xyzzy_authors].insert(name: nil)
    File.write(File.join(@dirs.last, "00002_need_name.rb"), <<~RUBY)
      class NeedName < HTM::Migration
        assert("every author must have a name") { db[:xyzzy_authors].where(name: nil).empty? }
        def up = alter_table(:xyzzy_authors) { set_column_not_null :name }
      end
    RUBY

    assert_equal "00002_need_name was not run: every author must have a name", refusal
    assert_equal %w[00001], versions(:xyzzy)

    @db[:xyzzy_authors].delete
    migrate

    assert_equal %w[00001 00002], versions(:xyzzy)
  end

  def test_the_schema_dump_leaves_the_extension_out
    skip "pg_dump is older than the server" if pg_dump_version < @db.server_version / 10_000
    migrate
    without = dump
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS)
    migrate

    assert_includes without, "CREATE TABLE public.nodes"
    assert_equal without, dump
  end

  def test_drop_removes_the_extension_and_htm
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS,
                     "00002_view" => migration("run 'CREATE VIEW xyzzy_names AS SELECT name FROM xyzzy_authors'"))
    migrate
    out = quietly { on_scratch { with_conn { Database::Teardown.drop_all(it) } } }

    assert_operator out.index("Dropped xyzzy_schema_migrations"), :<, out.index("Dropped nodes")
    refute_includes out, "Error"
    assert_equal(['PostgreSQL extension'], Database::Catalog.snapshot(@db).keys.map(&:first).uniq)

    migrate

    assert_equal %w[00001 00002], versions(:xyzzy)
  end

  def test_info_and_status_show_the_extension
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS)
    before = quietly { on_scratch { with_conn { Database::Report.print_extension_tables(it, @registry.first) } } }
    migrate
    info = quietly { on_scratch { with_conn { Database::Report.print_extension_tables(it, @registry.first) } } }
    status = quietly { on_scratch { Database.migration_status } }

    assert_includes before, "not created"
    assert_includes info, "xyzzy Tables:\n  xyzzy_authors: 0 rows\n  xyzzy_schema_migrations: 1 rows"
    assert_match(/HTM Migration Status.*xyzzy Migration Status.*\[x\] 00001_create_authors/m, status)
  end

  def test_drift_is_empty_until_something_is_changed_by_hand
    register(:xyzzy, "00001_create_authors" => CREATE_AUTHORS)
    migrate

    assert_empty drift

    @db.transaction(rollback: :always) do
      @db.run("ALTER TABLE nodes ADD COLUMN mood text; DROP INDEX idx_nodes_session; CREATE TABLE stray (id int)")

      assert_equal ["table nodes: column mood added (text)", "table nodes: index idx_nodes_session missing", "table stray: added"],
                   drift.sort
    end
    assert_empty @db.fetch("SELECT 1 FROM pg_namespace WHERE nspname = 'htm_drift'").all
  end

  private

  def migration(body) = "class Change < HTM::Migration\n  def up\n    #{body}\n  end\nend\n"

  # Registers extension +name+ with +files+ ({ name => source }); PREFIX in a source is the name
  def register(name, files)
    dir = Dir.mktmpdir("htm_#{name}")
    @dirs << dir
    files.each { |file, source| File.write(File.join(dir, "#{file}.rb"), source.gsub("PREFIX", name.to_s)) }
    @registry.register(name, dir)
  end

  # As in a process that did not register the extensions; teardown still drops their tables
  def forget_registration
    @forgotten = @registry
    @registry = Database::ExtensionRegistry.new(Database::TABLES)
  end

  # Runs the block with HTM's connection and registry replaced by the test's
  def on_scratch(&)
    HTM.stub(:db, -> { @db }) do
      Database.stub(:connect_for_migrations, nil) do
        Database.stub(:default_config, scratch_config) { Database.stub(:extensions, @registry, &) }
      end
    end
  end

  def migrate = quietly { on_scratch { Database.migrate } }

  def refusal = assert_raises(HTM::MigrationError) { migrate }.message

  def drift = on_scratch { Database.drift }.map(&:to_s)

  def scratch_config = Database::Connection.from_htm_config(HTM.config.database_config).merge(dbname: NAME)

  def dump = on_scratch { Database::SchemaFile.read(scratch_config) }

  # pg_dump refuses a server of a later major version
  def pg_dump_version = `pg_dump --version`[/\d+/].to_i

  def versions(name) = @db[:"#{name}_schema_migrations"].select_order_map(:version)

  def with_conn(&) = @db.synchronize(&)

  def quietly(&) = capture_io(&).first
end
