# frozen_string_literal: true

require "thor"

class HTM
  class CLI < Thor
    # Helpers shared by the CLI's commands and the repository's own asgard
    # tasks (examples.loki, doc.loki). Requiring this file loads nothing of
    # HTM itself; the first command that needs HTM loads it.
    module Support
      private

      # Load HTM and its admin commands
      #
      # @return [Module] HTM::Admin
      #
      def htm_admin
        require_relative "../admin"
        HTM::Admin
      end

      # Yield HTM::Admin. An HTM::Admin::Error (a missing file, a failed
      # connection) ends the command with its message and exit status 1
      # instead of a backtrace; a database error also prints a fix-it hint.
      #
      # @return [Object] the block's value
      #
      def htm_task
        yield htm_admin
      rescue StandardError => e
        raise unless reportable?(e)

        # Not warn: it is silent once HTM sets $VERBOSE to nil
        $stderr.puts e.message # rubocop:disable Style/StderrPuts
        $stderr.puts "", *ErrorSuggestion.for_error(e.message) if database_error?(e) # rubocop:disable Style/StderrPuts
        exit 1
      end

      def reportable?(error) = (defined?(HTM::Admin::Error) && error.is_a?(HTM::Admin::Error)) || database_error?(error)

      def database_error?(error) = defined?(Sequel::DatabaseError) && error.is_a?(Sequel::DatabaseError)
    end
  end
end

require_relative "error_suggestion"
