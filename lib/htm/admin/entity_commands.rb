# frozen_string_literal: true

class HTM
  module Admin
    # What the entity commands share (`htm entities ...`, `htm enrich
    # process_entities`, the statistics): finding an entity from a command
    # line, counting entities, extracting a node's entities, and the
    # rebuild that asks first.
    #
    # The module functions print nothing; Console runs rebuild against a
    # given terminal.
    module EntityCommands
      module_function

      # The entity a command-line NAME stands for: a name, an alias or an id
      #
      # @param name [String]
      # @param type [String, nil] entity type, for a name several types share
      # @param option [String] the command's option that takes the type, for the error message
      # @return [HTM::Models::Entity] the canonical entity
      # @raise [HTM::NotFoundError] when memory knows no such entity
      # @raise [HTM::Admin::Error] when the name stands for several entities, or no entity has the type
      #
      def find(name, type = nil, option: '--type')
        HTM::EntityLookup.find!(name, type: known_type!(type))
      rescue HTM::EntityError => e
        raise Admin::Error, "#{e.message}#{", or pass #{option} TYPE" unless type}"
      end

      # What names a merged entity for `htm entities unmerge`: its own name,
      # or its id when +name+ is digits and no merged entity is called that
      #
      # @param name [String]
      # @return [String, Integer]
      #
      def merged_reference(name)
        name.match?(/\A\d+\z/) && HTM::Models::Entity.merged.named(name).empty? ? name.to_i : name
      end

      # Entities from NAME:TYPE arguments (`htm remember --entities`). The
      # type follows the last colon, so a name may contain colons.
      #
      # @param pairs [Array<String>, nil] e.g. ["Alice Chen:person", "Globex:organization"]
      # @return [Array<Hash>] [{ name:, type: }]
      # @raise [HTM::Admin::Error] for an argument without a name or a type
      #
      def parse_known(pairs) = Array(pairs).map { known_entity(it) }

      # @return [Hash] { name:, type: } from "NAME:TYPE"
      # @raise [HTM::Admin::Error] unless both are there and the type is configured
      def known_entity(pair)
        name, _colon, type = pair.to_s.rpartition(':').map(&:strip)
        raise Admin::Error, "Error: --entities takes NAME:TYPE (got #{pair.inspect})" if name.empty? || type.empty?

        { name:, type: type!(type) }
      end

      # @param type [String] an entity type from the command line
      # @param types [Array<String>] the configured types
      # @return [String] +type+
      # @raise [HTM::Admin::Error] naming the configured types, unless it is one of them
      def type!(type, types = HTM.config.entity_types) = type_error { HTM::NodeView.configured_entity_type!(type, types) }

      # @param type [String, nil] an entity type a command filters or looks up by; several separated by commas
      # @return [String, nil] +type+
      # @raise [HTM::Admin::Error] naming the known types (the configured ones and those stored
      #   entities have), unless it is one of them
      def known_type!(type) = type_error { HTM::NodeView.entity_type!(type) }

      # @param filters [Hash] search filters, maybe with entity_type:
      # @return [Hash] +filters+
      # @raise [HTM::Admin::Error] for an entity_type that is not known (see known_type!)
      def typed(filters)
        known_type!(filters[:entity_type])
        filters
      end

      # Runs the block, which checks an entity type (HTM::NodeView)
      #
      # @raise [HTM::Admin::Error] with the check's message as the command line prints it
      def type_error
        yield
      rescue HTM::EntityError => e
        raise Admin::Error, "Error: #{e.message}"
      end

      # Entity counts across memory
      #
      # @return [Hash] { total:, merged:, aliases:, mentions:, by_type: } where total counts the
      #   entities standing for themselves, merged those merged into another, mentions the
      #   node_entities rows on active nodes, and by_type the total per type, largest first
      #
      def counts
        standing = HTM::Models::Entity.canonical
        {
          total: standing.count, merged: HTM::Models::Entity.merged.count,
          aliases: HTM::Models::EntityAlias.count, mentions: HTM::Models::NodeEntity.on_active_nodes.count,
          by_type: by_type(standing.group_and_count(:entity_type).all)
        }
      end

      # @param rows [Array<#[]>] rows with :entity_type and :count
      # @return [Hash{String => Integer}] count per type, largest first (ties by name)
      def by_type(rows)
        rows.to_h { [it[:entity_type], it[:count]] }.sort_by { |type, count| [-count, type] }.to_h
      end

      # @return [String] "person 3, organization 2", or "none"
      def type_list(by_type) = by_type.empty? ? 'none' : by_type.map { |type, count| "#{type} #{count}" }.join(', ')

      # @return [Sequel::Dataset] active nodes with no entity mention that extraction has not
      #   examined yet, less the propositions the propositions job stored (they inherit theirs
      #   from their sources; a file chunk or a node remembered as extracted is extracted);
      #   an examined node carries HTM::EnrichmentStamp's entities stamp
      def nodes_awaiting_entities
        HTM::Models::Node.not_extracted_propositions
                         .exclude(HTM::Models::Node::ID => HTM::Models::NodeEntity.select(:node_id))
                         .exclude(HTM::EnrichmentStamp.stamped(HTM::Jobs::GenerateEntitiesJob::STAMP))
      end

      # @return [Integer] active nodes that mention an entity
      def nodes_with_entities
        HTM::Models::Node.where(HTM::Models::Node::ID => HTM::Models::NodeEntity.select(:node_id)).count
      end

      # Extract +node+'s entities with the LLM and store them in place of
      # the mentions it had; its propositions inherit them again
      # (HTM::Jobs::GenerateEntitiesJob.rebuild)
      #
      # @param node [HTM::Models::Node]
      # @return [Integer] mentions the node has afterwards
      # @raise [HTM::Admin::Error] when extraction failed (the node's mentions are unchanged)
      #
      def extract!(node)
        HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: node.id) or
          raise Admin::Error, 'entity extraction failed (the log says why)'
      end

      # What rebuild will do, for the confirmation prompt
      #
      # @param node_count [Integer] nodes to extract from
      # @param mentions [Integer] mentions stored now
      # @return [Array<String>]
      #
      def rebuild_plan(node_count, mentions)
        [
          "This will:",
          "  - Extract entities again for #{node_count} nodes: one LLM call per node",
          "  - Replace the #{mentions} entity mentions stored now, propositions' included",
          "  - Delete hand-linked mentions too (htm entities add, htm remember --entities)",
          "\nEntities, aliases and merges stay. A node whose extraction fails keeps its mentions.",
          DatabaseCommands::Console::LONG_RUNNING
        ]
      end

      # Extract every node's entities again, after confirmation (see Console#rebuild)
      #
      # @param confirm [Boolean, nil] skip the confirmation prompt (--yes)
      # @return [Hash, nil] { ok:, failed: }, nil when aborted
      #
      def rebuild(confirm: nil) = Console.new(assume_yes: confirm).rebuild

      # The entity commands that ask before they change anything
      #
      # @example
      #   HTM::Admin::EntityCommands::Console.new(input: StringIO.new("yes\n")).rebuild
      #
      class Console < Admin::Console
        # Extract entities again for every non-proposition node, replacing
        # the mentions stored now (hand-linked ones included); propositions
        # inherit again from their sources
        #
        # @return [Hash, nil] { ok:, failed: }, nil when aborted
        #
        def rebuild
          EnrichCommands.prepare!
          sources = HTM::Models::Node.not_extracted_propositions
          heading("HTM Entities Rebuild", 40)
          out.puts EntityCommands.rebuild_plan(sources.count, HTM::Models::NodeEntity.count)
          return aborted unless proceed?

          reextract(sources)
        end

        private

        # @return [Hash] { ok:, failed: }
        def reextract(sources)
          out.puts "\nExtracting entities..."
          counts = each_with_progress(sources, 'Entities') { |node, _bar| EntityCommands.extract!(node) }
          totals = EntityCommands.counts
          print_counts("\nRebuild complete!", {
            'Nodes processed' => counts[:ok],
            'Errors' => counts[:failed],
            'Entity mentions' => totals[:mentions],
            'Entities' => "#{totals[:total]} (#{EntityCommands.type_list(totals[:by_type])})"
          })
          counts
        end
      end
    end
  end
end
