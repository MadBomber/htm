# frozen_string_literal: true

# Hierarchical Temporal Memory for LLM robots. This file reopens HTM only
# to point asgard at its task files; see lib/htm.rb for the class itself.
class HTM
  # The directory holding HTM's asgard task files (lib/htm/loki/*.loki).
  #
  # Requiring this file loads nothing else, so a host application's .loki
  # can find the task files without paying for HTM itself until a task runs:
  #
  #   require "htm/loki"
  #   import "#{Asgard.glob_escape(HTM.loki_dir)}/*.loki"
  #
  # @return [String] Absolute path of lib/htm/loki
  #
  def self.loki_dir = File.expand_path("loki", __dir__)

  # Helpers the task classes in lib/htm/loki/*.loki include. HTM itself is
  # loaded by the first task that needs it, never by `asgard help`.
  module LokiSupport
    private

    # Load HTM and its admin commands
    #
    # @return [Module] HTM::Admin
    #
    def htm_admin
      require_relative "admin"
      HTM::Admin
    end

    # Yield HTM::Admin. An HTM::Admin::Error (a missing file, a failed
    # connection) ends the task with its message and exit status 1 instead
    # of a backtrace.
    #
    # @return [Object] the block's value
    #
    def htm_task
      yield htm_admin
    rescue StandardError => e
      raise unless defined?(HTM::Admin::Error) && e.is_a?(HTM::Admin::Error)

      abort e.message
    end
  end
end
