# frozen_string_literal: true

class HTM
  # Base class for Sequel migrations
  #
  # Provides a simple interface for writing migrations compatible with
  # HTM's migration runner.
  #
  # @example
  #   class CreateUsers < HTM::Migration
  #     def up
  #       create_table(:users) do
  #         primary_key :id
  #         String :name, null: false
  #         DateTime :created_at, default: Sequel::CURRENT_TIMESTAMP
  #       end
  #     end
  #
  #     def down
  #       drop_table(:users)
  #     end
  #   end
  #
  # A migration and the record that it ran are one transaction: when it fails,
  # nothing it did remains. So it cannot run what PostgreSQL refuses in a
  # transaction (CREATE INDEX CONCURRENTLY, VACUUM).
  #
  # What must be true beforehand is stated with assert. The assertions are
  # checked before up, and one that fails stops the run with its message.
  #
  # @example A migration that needs clean data
  #   class RequireUserNames < HTM::Migration
  #     assert("every user must have a name") { db[:users].where(name: nil).empty? }
  #
  #     def up
  #       alter_table(:users) { set_column_not_null :name }
  #     end
  #   end
  #
  class Migration
    class << self
      # State what must be true before up runs
      #
      # @param message [String] what is wrong when it is not
      # @yieldreturn [Boolean] evaluated in the migration, so it can use db
      def assert(message, &check) = own_assertions[message] = check

      # @return [Hash{String => Proc}] the checks by message, those of the
      #   migration it subclasses first, in the order stated
      def assertions = self == Migration ? own_assertions : superclass.assertions.merge(own_assertions)

      private

      def own_assertions = @own_assertions ||= {}
    end

    attr_reader :db

    def initialize(db)
      @db = db
    end

    # @return [Array<String>] the messages of the assertions that are not true
    def failed_assertions
      self.class.assertions.reject { |_message, check| instance_exec(&check) }.keys
    end

    # Override in subclass
    def up
      raise NotImplementedError, "#{self.class}#up must be implemented"
    end

    # Override in subclass (optional for irreversible migrations)
    def down
      raise NotImplementedError, "#{self.class}#down must be implemented"
    end

    private

    # Delegate common methods to db
    def create_table(name, **, &)
      db.create_table(name, **, &)
    end

    def drop_table(name, **)
      db.drop_table(name, **)
    end

    def alter_table(name, &)
      db.alter_table(name, &)
    end

    def add_index(table, columns, **)
      db.add_index(table, columns, **)
    end

    def drop_index(table, columns, **)
      db.drop_index(table, columns, **)
    end

    def run(sql)
      db.run(sql)
    end

    def execute(sql)
      db.run(sql)
    end
  end
end
