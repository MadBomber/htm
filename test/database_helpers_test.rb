# frozen_string_literal: true

require "test_helper"
require "stringio"
require "minitest/mock"

# The modules behind HTM::Database's class methods; none needs a database
class DatabaseConnectionTest < Minitest::Test
  Connection = HTM::Database::Connection

  def test_from_url_decodes_credentials_and_defaults_port_and_sslmode
    config = Connection.from_url("postgresql://us%40er:p%23ss@db.example/htm_test")

    assert_equal({ host: 'db.example', port: 5432, dbname: 'htm_test', user: 'us@er', password: 'p#ss', sslmode: 'prefer' },
                 config)
    assert_nil Connection.from_url(nil)
  end

  def test_validate_uri_rejects_bad_scheme_host_and_name
    assert_raises(ArgumentError) { Connection.validate_uri!(URI.parse("mysql://h/db")) }
    assert_raises(ArgumentError) { Connection.validate_uri!(URI.parse("postgresql:///db")) }
    assert_raises(ArgumentError) { Connection.validate_uri!(URI.parse("postgres://h/")) }
    assert_nil Connection.validate_uri!(URI.parse("postgres://h/db"))
  end

  def test_from_htm_config_uses_pg_style_keys
    config = Connection.from_htm_config({ host: 'h', port: 1, database: 'd', username: 'u', password: 'p' })

    assert_equal({ host: 'h', port: 1, dbname: 'd', user: 'u', password: 'p', sslmode: 'prefer' }, config)
  end
end

class DatabaseSchemaFileTest < Minitest::Test
  SchemaFile = HTM::Database::SchemaFile
  CONFIG = { host: 'h', port: 5433, user: 'u', dbname: 'htm_test', password: 'secret' }.freeze

  def test_clean_drops_preamble_and_noise
    raw = "\\restrict abc\n-- dump\nSET a = 1;\nCREATE TABLE t ();\nSET b = 2;\n\n\n\n" \
          "COMMENT ON EXTENSION v IS 'x';\nALTER TABLE t;\n\\unrestrict abc"

    assert_equal "#{SchemaFile::HEADER.join("\n")}\nCREATE TABLE t ();\n\nALTER TABLE t;", SchemaFile.clean(raw)
  end

  def test_commands_target_the_configured_database
    args = %w[-h h -p 5433 -U u -d htm_test]

    assert_equal ['psql', *args, '-v', 'ON_ERROR_STOP=1', '-f', SchemaFile::PATH, '--quiet'],
                 SchemaFile.load_command(CONFIG)
    assert_equal args, SchemaFile.dump_command(CONFIG).last(8)
    assert_equal({ 'PGPASSWORD' => 'secret' }, SchemaFile.password_env(CONFIG))
  end
end

class DatabaseMigrationsReportTest < Minitest::Test
  def test_print_status_marks_applied_migrations
    available = [{ version: 1, name: '00001_create_robots' }, { version: 2, name: '00002_create_nodes' }]
    out, = capture_io { HTM::Database::Migrations.print_status(available, [1]) }

    assert_includes out, "[x] 00001_create_robots"
    assert_includes out, "[ ] 00002_create_nodes"
    assert_includes out, "Summary: 1 applied, 1 pending"
  end
end

class DatabaseTeardownTest < Minitest::Test
  def test_drop_all_reports_a_failing_step_and_carries_on
    statements = []
    conn = Object.new
    conn.define_singleton_method(:exec) do |sql|
      statements << sql
      raise PG::Error, "boom" if sql.include?(" #{HTM::Database::TABLES.first} ")
    end

    out, = capture_io { HTM::Database::Teardown.drop_all(conn) }

    assert_equal HTM::Database::TABLES.size + HTM::Database::FUNCTIONS.size, statements.size
    assert_includes out, "  Error dropping #{HTM::Database::TABLES.first}: boom"
    assert_includes out, "  Dropped #{HTM::Database::TABLES.last}"
  end
end

class DatabaseSetupTest < Minitest::Test
  def test_setup_dumps_the_schema_only_when_asked
    dumped = []
    HTM::Database.stub(:connect_for_migrations, nil) do
      HTM::Database::Migrations.stub(:run_all, nil) do
        HTM::SequelConfig.stub(:ensure_models_loaded!, nil) do
          HTM::Database.stub(:dump_schema, ->(url) { dumped << url }) do
            capture_io do
              HTM::Database.setup('postgres://h/a')
              HTM::Database.setup('postgres://h/b', dump_schema: false)
              HTM::Database.setup('postgres://h/c', dump_schema: true)
            end
          end
        end
      end
    end

    assert_equal ['postgres://h/c'], dumped
  end
end

# HTM::Config::Database's URL helpers
class ConfigDatabaseUrlTest < Minitest::Test
  def test_url_components_leave_out_missing_parts
    uri = URI.parse("postgresql://a%20b@db:6000/htm_test?sslmode=require")

    assert_equal({ host: 'db', port: 6000, name: 'htm_test', user: 'a b', sslmode: 'require' },
                 HTM::Config::Database.url_components(uri))
  end

  def test_connection_config_adds_the_settings_and_defaults_the_port
    uri = URI.parse("postgresql://u:p@db/htm_test")
    config = HTM::Config::Database.connection_config(uri, pool: 5, timeout: 30, sslmode: nil)

    assert_equal({ adapter: 'postgresql', host: 'db', port: 5432, database: 'htm_test', username: 'u', password: 'p',
                   pool: 5, timeout: 30, encoding: 'unicode', prepared_statements: false, advisory_locks: false }, config)
  end
end

# HTM::SequelConfig's connection string
class SequelConnectionStringTest < Minitest::Test
  def build(config) = HTM::SequelConfig.build_connection_string(config)

  def test_userinfo_variants
    assert_equal "postgres://u%40x:p%23w@h:1/d", build({ username: 'u@x', password: 'p#w', host: 'h', port: 1, database: 'd' })
    assert_equal "postgres://u@localhost:5432/d", build({ user: 'u', password: '', database: 'd' })
    assert_equal "postgres://localhost:5432/d", build({ database: 'd' })
    assert_equal "postgres://given", build({ url: 'postgres://given', database: 'd' })
  end
end

# HTM::SequelConfig's per-connection session settings (issue #39)
class SequelSessionSettingsTest < Minitest::Test
  Config = HTM::SequelConfig

  def test_session_sqls_set_search_path_and_statement_timeout
    assert_equal ["SET search_path TO public", "SET statement_timeout = 1234"],
                 Config.session_sqls({ statement_timeout: 1234 })
  end

  def test_session_sqls_default_timeout
    assert_includes Config.session_sqls({}), "SET statement_timeout = #{Config::DEFAULT_STATEMENT_TIMEOUT}"
  end

  def test_session_sqls_reject_a_non_integer_timeout
    assert_raises(ArgumentError) { Config.session_sqls({ statement_timeout: "5; DROP TABLE nodes" }) }
  end

  def test_pool_timeout_converts_milliseconds_to_seconds
    assert_in_delta 2.5, Config.pool_timeout({ timeout: 2500 })
    assert_in_delta 5.0, Config.pool_timeout({})
  end

  def test_database_config_carries_statement_timeout
    assert_equal HTM.config.database.statement_timeout, HTM.config.database_config[:statement_timeout]
  end
end

# Every pooled connection gets the session settings, not just one (issue #39)
class SequelPooledSessionSettingsTest < Minitest::Test
  def setup
    skip_without_database
  end

  def test_every_pooled_connection_has_the_session_settings
    db = HTM.db
    settings = on_every_connection(db) do |conn|
      [conn.exec("SHOW statement_timeout").getvalue(0, 0), conn.exec("SHOW search_path").getvalue(0, 0)]
    end

    assert_equal db.pool.max_size, settings.size
    expected = "#{HTM.config.database.statement_timeout / 1000}s"
    assert_equal [[expected, "public"]], settings.uniq
  end

  private

  # Hold every connection in the pool at once, run the block on each one,
  # and return the results (one per connection)
  def on_every_connection(db)
    size = db.pool.max_size
    checked_out = Queue.new
    release = Queue.new
    threads = Array.new(size) do
      Thread.new do
        db.synchronize do |conn|
          checked_out << true
          result = yield(conn)
          release.pop
          result
        end
      end
    end
    size.times { checked_out.pop }
    size.times { release << true }
    threads.map(&:value)
  end
end
