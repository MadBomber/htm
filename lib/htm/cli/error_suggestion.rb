# frozen_string_literal: true

require "thor"

class HTM
  class CLI < Thor
    # A fix-it hint for a database error. It applies to a (downcased) error
    # message that contains every `all` substring, at least one `any`
    # substring when any are given, and none of the `none` substrings.
    # A "{dbname}" token in its lines is replaced with the database name.
    ErrorSuggestion = Data.define(:lines, :all, :any, :none) do
      def initialize(lines:, all: [], any: [], none: [])
        super
      end

      def applies_to?(message)
        found = message.method(:include?)
        all.all?(&found) && (any.empty? || any.any?(&found)) && none.none?(&found)
      end

      def lines_for(dbname) = lines.map { it.sub("{dbname}", dbname.to_s) }

      # The fix-it lines for a database error message, naming the configured
      # database (HTM_DATABASE__URL or HTM_DATABASE__NAME)
      #
      # @param message [String]
      # @param database [String, nil] a database name or connection URL
      # @return [Array<String>]
      #
      def self.for_error(message, database = ENV["HTM_DATABASE__URL"] || ENV.fetch("HTM_DATABASE__NAME", nil))
        text = message.to_s.downcase
        suggestion = self::ALL.find { it.applies_to?(text) } || self::FALLBACK
        suggestion.lines_for(database_name(database))
      end

      # The database name in a connection URL, or the value itself when it is a name
      def self.database_name(url_or_name)
        return url_or_name unless url_or_name&.include?("://")

        url_or_name[%r{/([^/?]+)(?:\?|$)}, 1] || "htm_development"
      end
    end

    # Suggestions for database errors, most specific first
    ErrorSuggestion::ALL = [
      ErrorSuggestion.new(
        all:   ["does not exist"],
        none:  ["role"],
        lines: ["Suggestion: The database does not exist. Create it with:",
                "  createdb {dbname}",
                "Then initialize the schema with:", "  htm db setup"]
      ),
      ErrorSuggestion.new(
        any:   ["password authentication failed", "no password supplied"],
        lines: ["Suggestion: Check your database credentials.",
                "Verify HTM_DATABASE__URL has correct username and password:",
                "  postgresql://USER:PASSWORD@localhost:5432/DATABASE"]
      ),
      ErrorSuggestion.new(
        any:   ["connection refused", "could not connect"],
        lines: ["Suggestion: PostgreSQL server is not running or not accepting connections.",
                "Start PostgreSQL with:",
                "  brew services start postgresql@17  # macOS with Homebrew",
                "  sudo systemctl start postgresql    # Linux"]
      ),
      ErrorSuggestion.new(
        all:   ["role", "does not exist"],
        lines: ["Suggestion: The database user does not exist. Create it with:",
                "  createuser -s YOUR_USERNAME"]
      ),
      ErrorSuggestion.new(
        all:   ["permission denied"],
        lines: ["Suggestion: The user lacks permission to access this database.",
                "Grant access or use a different user with appropriate privileges."]
      ),
      ErrorSuggestion.new(
        any:   ["timeout", "timed out"],
        lines: ["Suggestion: Connection timed out. Check:",
                "  - PostgreSQL is running",
                "  - Firewall allows connections on port 5432",
                "  - Host address is correct"]
      ),
      ErrorSuggestion.new(
        all:   %w[extension vector],
        lines: ["Suggestion: pgvector extension is not installed. Install it with:",
                "  brew install pgvector  # macOS",
                "Then enable it in your database:",
                "  psql -d DATABASE -c 'CREATE EXTENSION vector;'"]
      )
    ].freeze

    # Shown when no suggestion applies
    ErrorSuggestion::FALLBACK = ErrorSuggestion.new(
      lines: ["Suggestion: Run 'htm env' for the configuration variables."]
    )
  end
end
