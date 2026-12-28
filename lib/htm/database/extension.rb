# frozen_string_literal: true

require_relative 'catalog'

class HTM
  class Database
    # Tables a gem or an application keeps in HTM's database, made by its own
    # migrations. The name gives the prefix of every table and the name of the
    # table recording which migrations have run.
    #
    # @see HTM::Database.register_extension
    Extension = Data.define(:name, :dir) do
      # @return [String] what the name of each of its tables begins with
      def prefix = "#{name}_"

      # @return [Symbol] the table recording its applied migrations
      def versions_table = :"#{name}#{Catalog::VERSION_TABLE_SUFFIX}"

      # @param kind [String] 'table', 'view', 'function', ...
      # @param relation [String] the object's name
      # @return [Boolean] whether the object is one of this extension's; nothing in another schema is
      def owns?(kind, relation) = Catalog::RELATION_KINDS.include?(kind) && relation.match?(/\A#{prefix}[^.]*\z/)

      # @param conn [PG::Connection]
      # @return [Array<String>] the names of its tables, views and sequences in the database
      def tables(conn) = Catalog.relations(conn, prefix).map(&:last)

      # Of two prefixes where one begins with the other, both would own the longer one's tables
      #
      # @param other [String] a prefix
      # @return [Boolean]
      def overlaps?(other) = prefix.start_with?(other) || other.start_with?(prefix)

      # @return [String] the name and where its migrations are
      def to_s = "#{name} (#{dir})"

      # Run the block, then raise if it changed anything that is not this
      # extension's. To be called in a transaction, which the error rolls back.
      #
      # @param db [Sequel::Database]
      # @param migration [String] the migration's name, for the error
      # @raise [HTM::MigrationError] naming each object and what changed
      def guard(db, migration)
        before = Catalog.snapshot(db)
        yield
        refuse(Catalog.changes_since(before, db).reject { owns?(it.kind, it.name) }, migration)
      end

      # @raise [HTM::MigrationError] unless +changes+ is empty
      def refuse(changes, migration)
        return if changes.empty?

        raise MigrationError, <<~MESSAGE.chomp
          #{name} migration #{migration} was rolled back. It may create and change only tables, views and sequences named #{prefix}*, but it left:
          #{changes.map { "  - #{it}" }.join("\n")}
        MESSAGE
      end
    end

    # The registered extensions, in the order they were registered
    class ExtensionRegistry
      include Enumerable

      NAME_FORMAT = /\A[a-z][a-z0-9]*(?:_[a-z0-9]+)*\z/

      # PostgreSQL cuts identifiers at 63 characters; this leaves room for table names
      MAX_NAME_LENGTH = 30

      # Why their tables cannot be passed over, by what can be done with them
      UNREGISTERED = {
        drop: "Without HTM's tables their rows would point at the wrong memories.",
        leave_out: "They would be written to HTM's db/schema.sql."
      }.freeze

      # @param reserved [Array<String>] table names no prefix may be the start of
      def initialize(reserved)
        @reserved   = reserved
        @extensions = []
      end

      def each(&) = @extensions.each(&)

      # @param name [String, Symbol]
      # @param dir [String] the directory of its migrations
      # @return [Extension] the one already registered when name and directory are the same
      # @raise [HTM::ValidationError] for a name that cannot be used or a directory that does not exist
      def register(name, dir)
        extension = Extension.new(name.to_s, File.expand_path(dir))
        known = find { it == extension }
        return known if known

        validate!(extension)
        @extensions << extension
        extension
      end

      # @return [Boolean] whether the object belongs to a registered extension
      def owns?(kind, relation) = any? { it.owns?(kind, relation) }

      # Extensions that have a versions table in the database but are not registered here
      #
      # @param conn [PG::Connection]
      # @return [Array<Extension>] without a directory
      def unregistered(conn)
        names = Catalog.extension_names(conn).map { Extension.new(it, nil) }
        names.reject { owns?('table', it.versions_table.to_s) }
      end

      # What to do about them, when the caller has said so; else refuse
      #
      # @param conn [PG::Connection]
      # @param remedy [Symbol] a key of UNREGISTERED: what the caller can do with their tables
      # @param chosen [Symbol] what it was told to do
      # @return [Array<Extension>] the unregistered extensions
      # @raise [HTM::DatabaseError] naming their tables, if there are any and +chosen+ is not +remedy+
      def unregistered!(conn, remedy, chosen)
        found = unregistered(conn)
        refused = { remedy => [] }.fetch(chosen, found)
        return found if refused.empty?

        raise DatabaseError, <<~MESSAGE.chomp
          The database has tables of extensions this process has not registered: #{refused.flat_map { it.tables(conn) }.uniq.join(', ')}.
          #{UNREGISTERED.fetch(remedy)} Register them first (HTM::Database.register_extension), or pass unregistered: :#{remedy}.
        MESSAGE
      end

      # @raise [HTM::ValidationError] saying why +extension+ cannot be registered
      def validate!(extension)
        name = extension.name
        problem = name_problem(name) || clash(extension.prefix) || missing_dir(extension.dir)
        raise ValidationError, "Cannot register the extension #{name.inspect}: #{problem}" if problem
      end

      private

      def name_problem(name)
        unless name.match?(NAME_FORMAT) && name.length <= MAX_NAME_LENGTH
          return "a name is at most #{MAX_NAME_LENGTH} lowercase letters, digits and single underscores, starting with a letter"
        end

        table = @reserved.find { it.start_with?(name) }
        "HTM's table #{table} begins with it" if table
      end

      def clash(prefix)
        other = find { it.overlaps?(prefix) }
        "its tables could not be told from those of #{other}" if other
      end

      def missing_dir(dir)
        "there is no directory #{dir}" unless Dir.exist?(dir)
      end
    end

    # HTM::Database's class methods for extensions
    module ExtensionMethods
      # Let a gem or an application keep tables of its own in HTM's database.
      # setup and migrate then run its migrations after HTM's, once each,
      # recorded in <name>_schema_migrations. Everything they create must be
      # named <name>_*; a migration that changes anything else is rolled back.
      #
      # Register in every process that sets up, migrates, dumps or drops the
      # database. Registering the same extension again changes nothing.
      #
      # @example
      #   HTM::Database.register_extension :xyzzy, migrations: File.expand_path("db/migrate", __dir__)
      #
      # @param name [Symbol, String] the prefix of its tables, without the final underscore
      # @param migrations [String] directory of its HTM::Migration files
      # @return [Extension]
      # @raise [HTM::ValidationError] for a name that cannot be used or a directory that does not exist
      #
      def register_extension(name, migrations:) = extensions.register(name, migrations)

      # @return [ExtensionRegistry] the registered extensions, in order
      def extensions = @extensions ||= ExtensionRegistry.new(self::TABLES)
    end
  end
end
