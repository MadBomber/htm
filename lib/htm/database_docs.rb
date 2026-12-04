# frozen_string_literal: true

require 'fileutils'

class HTM
  # As-built database documentation for HTM, written by the pgdd gem.
  #
  # pgdd is built for Rails applications: its CLI boots one and documents its
  # ActiveRecord models. HTM is a Sequel gem with no models pgdd can read, so
  # this drives pgdd's library directly: a throwaway ActiveRecord connection
  # for pgdd's DatabaseInspector, then its Report (Markdown pages) and
  # ErdWriter (Graphviz diagrams). Only the database is read.
  #
  # pgdd and activerecord are development dependencies (see Gemfile), loaded
  # only when docs are generated. Diagrams need Graphviz `dot` on the PATH.
  #
  # @example
  #   HTM::DatabaseDocs.new(HTM::Database.default_config).call
  #
  class DatabaseDocs
    DEFAULT_OUTPUT = 'docs/database'
    DATABASE_NAME  = 'primary'
    ERD_FORMAT     = 'svg'
    COMMAND        = 'asgard doc db'

    # Pages left alone when stale pages are removed; written by hand
    HAND_WRITTEN = %w[naming-convention.md].freeze

    # @param config [Hash] PG-style connection config (HTM::Database.default_config)
    # @param output_dir [String] Where the pages and diagrams are written
    # @param root [String] Project root; migration links are relative to it
    #
    def initialize(config, output_dir: DEFAULT_OUTPUT, root: Dir.pwd)
      raise ArgumentError, "Database configuration not found. Set HTM_DATABASE__URL." unless config

      @config     = config
      @root       = File.expand_path(root)
      @output_dir = File.expand_path(output_dir, @root)
    end

    # Reads the database and writes the documentation
    #
    # @return [Array<String>] Paths of the files written
    #
    def call
      load_pgdd
      db     = inspect_database
      report = Pgdd::Report.new(app(db), erd_format: ERD_FORMAT, output_dir: @output_dir, command: COMMAND)
      write(report.pages, db, report)
    end

    # ActiveRecord connection spec for a PG-style HTM config
    #
    # @param config [Hash] host, port, dbname, user, password, sslmode
    # @return [Hash]
    #
    def self.active_record_config(config)
      {
        adapter:  'postgresql',
        host:     config[:host],
        port:     config[:port],
        database: config[:dbname],
        username: config[:user],
        password: config[:password],
        sslmode:  config[:sslmode]
      }.compact
    end

    # Generated files in dir that the new run will not overwrite
    #
    # @param dir [String] Output directory
    # @param keep [Array<String>] Basenames about to be written
    # @return [Array<String>] Paths to delete
    #
    def self.stale_files(dir, keep)
      Dir.glob(File.join(dir, '*.{md,svg,json}')).reject do |path|
        name = File.basename(path)
        keep.include?(name) || HAND_WRITTEN.include?(name)
      end
    end

    # The pgdd App for one database; HTM has no ActiveRecord models
    #
    # @param db [Pgdd::Database]
    # @return [Pgdd::App]
    #
    def app(db)
      Pgdd::App.new(
        name:          'HTM',
        root:          @root,
        environment:   HTM.env,
        rails_version: 'n/a (Sequel)',
        ruby_version:  RUBY_VERSION,
        databases:     [db],
        models:        []
      )
    end

    private

    def load_pgdd
      require 'active_record'
      require 'pgdd'
    rescue LoadError => e
      raise HTM::Error, "#{e.message}: pgdd and activerecord are development dependencies; run `bundle install`"
    end

    # Reads the schema through a connection class of our own, so nothing
    # else in the process sees an ActiveRecord connection
    def inspect_database
      klass = connection_class
      klass.establish_connection(self.class.active_record_config(@config))
      ActiveRecord::Base.logger = nil

      klass.with_connection do |connection|
        Pgdd::DatabaseInspector.new(connection, name: DATABASE_NAME, root: @root, include_internal: true).call
      end
    ensure
      klass&.remove_connection
    end

    # ActiveRecord refuses to connect an anonymous class, and ActiveRecord is
    # loaded only here, so the abstract class is defined on first use
    def connection_class
      owner = self.class
      return owner.const_get(:SchemaConnection, false) if owner.const_defined?(:SchemaConnection, false)

      owner.const_set(:SchemaConnection, Class.new(ActiveRecord::Base) { self.abstract_class = true })
    end

    def write(pages, db, report)
      FileUtils.mkdir_p(@output_dir)
      remove_stale_files(pages.keys, db)

      written = pages.map do |name, markdown|
        File.join(@output_dir, name).tap { File.write(it, markdown) }
      end
      erds = Pgdd::ErdWriter.new(db, models: [], name_for: ->(table) { report.basename(db.name, table) })
      written + erds.write(@output_dir, format: ERD_FORMAT)
    end

    # Delete the generated files this run will not write again: neither one
    # of +page_names+ nor a diagram of one of +db+'s tables
    def remove_stale_files(page_names, db)
      diagrams = (db.tables.map(&:name) << 'schema').map { "#{it}.#{ERD_FORMAT}" }
      self.class.stale_files(@output_dir, page_names + diagrams).each { File.delete(it) }
    end
  end
end
