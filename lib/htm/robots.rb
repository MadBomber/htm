# frozen_string_literal: true

require 'time'
require 'robot_lab'

class HTM
  # Background robot teams (built on robot_lab) that keep long-term memory
  # in shape. They act directly; removals are soft deletes.
  #
  # - tag_curator:            merges duplicate tags in the hierarchy
  # - consolidator:           merges near-duplicate memories
  # - contradiction_detector: retires memories newer ones contradict
  # - archivist:              replaces cold memories with digests
  # - entity_curator:         merges duplicate entities (reversibly)
  # - profile_keeper:         keeps entity profiles current from new memories
  #
  # @example Constant attention in a long-running process
  #   supervisor = HTM::Robots.start   # background thread
  #   ...
  #   HTM::Robots.stop
  #
  # @example One pass, in the foreground
  #   HTM::Robots.supervisor.cycle
  #
  module Robots
    class << self
      # Robot settings from HTM.config.robots, as a symbol-keyed Hash with
      # the team sections nested; the robot model falls back to the tag model
      #
      # @param config [HTM::Config]
      # @return [Hash]
      def settings(config = HTM.config)
        raw = deep_symbolize(config.robots.to_h)
        raw[:provider] = (raw[:provider] || config.tag_provider)&.to_sym
        raw[:model]  ||= config.tag_model
        raw[:batch_size]   = raw[:batch_size].to_i
        raw[:idle_seconds] = raw[:idle_seconds].to_f
        raw[:teams] = Array(raw[:teams]).flat_map { it.to_s.split(/[\s,]+/) }.reject(&:empty?)
        raw
      end

      # Builds the named teams, or the configured ones when no names are given
      #
      # @param names [Array<String,Symbol>, nil]
      # @return [Array<Team>]
      def teams(names = nil, settings: self.settings)
        requested = Array(names)
        requested = Array(settings[:teams]) if requested.empty?
        requested.map { team_class(it).new(settings:) }
      end

      # The Team class for a slug
      #
      # @raise [ArgumentError] for an unknown team
      def team_class(name)
        classes = team_classes
        classes.fetch(name.to_s) do
          raise ArgumentError, "unknown robot team: #{name} (have: #{classes.keys.join(', ')})"
        end
      end

      # Every team class by its slug
      #
      # @return [Hash{String => Class}]
      def team_classes
        [Teams::TagCurator, Teams::Consolidator, Teams::ContradictionDetector, Teams::Archivist, Teams::EntityCurator,
         Teams::ProfileKeeper]
          .to_h { [it::SLUG, it] }
      end

      def supervisor(names = nil, settings: self.settings)
        Supervisor.new(teams: teams(names, settings: settings), idle_seconds: settings[:idle_seconds])
      end

      # Starts the process-wide supervisor in a background thread
      #
      # @return [Supervisor]
      def start(names = nil)
        return @running if @running

        @running = supervisor(names).tap(&:start)
      end

      def stop
        @running&.stop
        @running = nil
      end

      def running = @running

      # Runs the teams in the foreground until +stop+ returns true; the
      # supervisor works in its own thread so a signal handler only has to
      # flip a flag (Queue and Thread#join are not allowed in trap context)
      #
      # @param names [Array<String>, nil] teams to run (default: configured)
      # @param stop [#call] polled every +poll+ seconds
      # @return [Supervisor]
      def run_until(stop, names: nil, poll: 0.5)
        sup = supervisor(names).tap(&:start)
        sleep poll until stop.call
        sup.tap(&:stop)
      end

      # Cases waiting per team, found by SQL only (no LLM calls)
      #
      # @return [Hash{String => Integer}]
      def status(names = nil, limit: 1000)
        teams(names).to_h { [it.slug, it.pending_count(limit: limit)] }
      end

      def deep_symbolize(value)
        case value
        when Hash then value.transform_keys(&:to_sym).transform_values { deep_symbolize(it) }
        when MywayConfig::ConfigSection then deep_symbolize(value.to_h)
        else value
        end
      end
    end
  end
end

require_relative 'robots/actions'
require_relative 'robots/entity_actions'
require_relative 'robots/profile_actions'
require_relative 'robots/entity_names'
require_relative 'robots/entity_agreement'
require_relative 'robots/neighbors'
require_relative 'robots/tools'
require_relative 'robots/node_brief'
require_relative 'robots/entity_brief'
require_relative 'robots/profile_brief'
require_relative 'robots/node_reviews'
require_relative 'robots/team'
require_relative 'robots/teams/tag_curator'
require_relative 'robots/teams/consolidator'
require_relative 'robots/teams/contradiction_detector'
require_relative 'robots/teams/archivist'
require_relative 'robots/teams/entity_curator'
require_relative 'robots/teams/profile_keeper'
require_relative 'robots/supervisor'
