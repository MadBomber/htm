# frozen_string_literal: true

require 'stringio'
require_relative 'tool'
require_relative '../admin'

class HTM
  module MCP
    # Validates the team names a robot-team tool was given
    module TeamNames
      private

      # @return [Array<String>, nil] the requested teams, nil for the configured ones
      # @raise [ArgumentError] for an unknown team
      def team_names(teams)
        return nil if teams.nil? || teams.empty?

        known   = HTM::Robots.team_classes.keys
        unknown = teams - known
        raise ArgumentError, "Unknown team(s): #{unknown.join(', ')}. Known teams: #{known.join(', ')}" if unknown.any?

        teams
      end
    end

    # Tool: Cases waiting for each robot team
    class RobotTeamsStatusTool < Tool
      include TeamNames

      read_only!
      description "Count the cases waiting for HTM's memory-maintenance robot teams " \
                  "(tag_curator, consolidator, contradiction_detector, archivist, entity_curator). SQL only, no LLM calls."

      arguments do
        optional(:teams).array(:string).description("Teams to check (default: the configured teams)")
      end

      def call(teams: nil)
        log_info "RobotTeamsStatusTool called: teams=#{teams.inspect}"

        guarded do
          pending = HTM::Robots.status(team_names(teams))

          success(teams: pending, total: pending.values.sum)
        end
      end
    end

    # Tool: Run one batch of each robot team
    class RunRobotTeamsTool < Tool
      include TeamNames

      destructive!
      description "Run one batch of each memory-maintenance robot team. Teams merge duplicate tags and " \
                  "near-duplicate memories, retire contradicted memories and archive cold ones (all soft " \
                  "deletes, undone with restore), and merge duplicate entities (undone by unmerging). " \
                  "Uses the configured LLM; may take a while."

      arguments do
        optional(:teams).array(:string).description("Teams to run (default: the configured teams)")
      end

      def call(teams: nil)
        log_info "RunRobotTeamsTool called: teams=#{teams.inspect}"

        guarded do
          names   = team_names(teams)
          handled = quietly { HTM::Robots.supervisor(names).cycle }

          success(teams: names || HTM::Robots.teams.map(&:slug), cases_handled: handled,
                  pending: HTM::Robots.status(names))
        end
      end
    end

    # Tool: Generate missing embeddings, tags, entities and propositions
    class EnrichPendingTool < Tool
      description "Generate what background jobs missed: embeddings and tags for nodes without them, " \
                  "entities for nodes that mention none and were never examined for them, and propositions " \
                  "for nodes not yet decomposed. By default entities are skipped while entity.enabled is off; " \
                  "naming 'entities' in kinds extracts them anyway. Uses the configured LLM; may take a while."

      # What can be asked for by name, in the order processed
      KINDS = %w[embeddings tags entities propositions].freeze

      arguments do
        optional(:kinds).array(:string).description("What to process: any of 'embeddings', 'tags', 'entities', 'propositions' " \
                                                    "(default: all; entities only while entity.enabled is on)")
      end

      def call(kinds: nil)
        log_info "EnrichPendingTool called: kinds=#{kinds.inspect}"

        guarded do
          kinds ||= default_kinds
          unknown = kinds - KINDS
          raise ArgumentError, "Unknown kind(s): #{unknown.join(', ')}. Known kinds: #{KINDS.join(', ')}" if unknown.any?

          results = kinds.to_h { [it, process(it)] }

          success(results:, pending: pending_counts)
        end
      end

      private

      # Every kind, less entities while entity.enabled is off (as `htm enrich process_all` does)
      def default_kinds = HTM.config.extract_entities ? KINDS : KINDS - ['entities']

      def process(kind)
        counts = quietly { HTM::Admin::EnrichCommands.public_send(:"process_#{kind}", out: StringIO.new) }
        counts || { ok: 0, failed: 0 }
      end

      def pending_counts
        enrich = HTM::Admin::EnrichCommands
        { embeddings: enrich.nodes_without_embeddings.count, tags: enrich.nodes_without_tags.count,
          entities: HTM::Admin::EntityCommands.nodes_awaiting_entities.count }
      end
    end

    # Robot team and enrichment tools for registration
    ROBOT_TEAM_TOOLS = [
      RobotTeamsStatusTool,
      RunRobotTeamsTool,
      EnrichPendingTool
    ].freeze
  end
end
