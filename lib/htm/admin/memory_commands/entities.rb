# frozen_string_literal: true

class HTM
  module Admin
    module MemoryCommands
      # The entity commands (htm entities ...): list and describe the
      # entities memory mentions, find the memories about one, and correct
      # entities by hand (link, unlink, merge, unmerge, alias).
      #
      # An entity is named by its name, one of its aliases or its id; the
      # console's type (--type) picks one when entities of several types
      # share the name.
      #
      # @example
      #   HTM::Admin::MemoryCommands::Entities.new(json: true).show("Alice Chen")
      #   HTM::Admin::MemoryCommands::Entities.new(type: "product").show("Mercury")
      #
      class Entities < Base
        # @param type [String, nil] the entity type of the command (--type): the type of the
        #   entities it names, lists (list) or creates (add)
        #
        def initialize(type: nil, **)
          super(**)
          @type = type
        end

        # The entities memory mentions most (those of the console's type, when it has one)
        #
        # @param limit [Integer] entities at most
        # @param which [Hash] unmentioned: true lists the entities no memory mentions instead, by name
        # @return [Hash] { type:, unmentioned:, count:, entities: }
        # @raise [HTM::Admin::Error] for a type no entity has
        #
        def list(limit: 20, **which)
          entities = NodeView.entities_view(memory.entities(type: EntityCommands.known_type!(@type), limit:, **which))
          report({ type: @type, unmentioned: which[:unmentioned] == true, count: entities.length, entities: }) do
            out.puts EntityLines.table(entities)
          end
        end

        # Delete an entity that no memory mentions (HTM#delete_entity)
        #
        # @return [Hash] { entity: { id:, name:, type: }, deleted: true }
        # @raise [HTM::EntityError] when memories still mention it or entities are merged into it
        #
        def delete(name)
          entity = entity(name)
          about  = brief(entity)
          memory.delete_entity(entity)
          report({ entity: about, deleted: true }) { out.puts "Deleted #{EntityLines.full_label(about)}; no memory mentioned it" }
        end

        # One entity: its names, when memory mentions it and the entities named with it
        #
        # @return [Hash] the entity view (NodeView.entity_view) with related: [{ id:, name:, type:, weight: }]
        # @raise [HTM::NotFoundError, HTM::Admin::Error] for an unknown or shared name
        #
        def show(name)
          entity = entity(name)
          detail = { **NodeView.entity_view(memory.entity(entity)), related: related_to(entity) }
          report(detail) do
            print_pairs(EntityLines.full_label(detail), EntityLines.pairs(detail))
            out.puts '', 'Mentioned with:', EntityLines.related(detail[:related])
          end
        end

        # The memories that mention an entity, latest event first
        #
        # @param filters [Hash] as_of: (a moment the memories were true at), timeframe:, limit:
        # @return [Hash] { entity:, as_of:, timeframe:, count:, nodes: }
        #
        def nodes(name, as_of: nil, timeframe: nil, limit: 20)
          entity = entity(name)
          found  = memory.entity_nodes(entity, as_of:, timeframe: NodeView.timeframe_input(timeframe), limit:)
          nodes  = NodeView.node_summaries(NodeView.nodes_with_tags(found.map(&:id)))
          about  = brief(entity)
          count  = nodes.length
          report({ entity: about, as_of:, timeframe:, count:, nodes: }) do
            out.puts "#{EntityLines.memories(count)} mentioning #{EntityLines.label(about)}"
            print_entries(nodes, '')
          end
        end

        # The entities mentioned together with an entity, most shared memories first
        #
        # @return [Hash] { entity:, count:, related: }
        #
        def related(name, limit: 10)
          entity  = entity(name)
          related = related_to(entity, limit:)
          about   = brief(entity)
          report({ entity: about, count: related.length, related: }) do
            out.puts "Mentioned with #{EntityLines.label(about)}, by memories shared:", EntityLines.related(related)
          end
        end

        # Record that a node mentions an entity of the console's type (created when memory does not know it)
        #
        # @return [Hash] { node_id:, entity: { id:, name:, type: } }
        # @raise [HTM::Admin::Error] for a type that is not configured
        #
        def add(node_id, name)
          entity = memory.add_entity(node_id, name, type: EntityCommands.type!(@type))
          report({ node_id:, entity: }) { out.puts "Node #{node_id} mentions #{EntityLines.full_label(entity)}" }
        end

        # Remove an entity from a node: every mention of it there
        #
        # @return [Hash] { node_id:, entity:, removed: } with the number of mentions removed
        #
        def remove(node_id, name)
          entity  = entity(name)
          removed = memory.remove_entity(node_id, entity)
          about   = brief(entity)
          report({ node_id:, entity: about, removed: }) do
            label = EntityLines.label(about)
            out.puts removed.zero? ? "Node #{node_id} does not mention #{label}" : "Node #{node_id} no longer mentions #{label}"
          end
        end

        # Merge one entity into another; unmerge undoes it
        #
        # @param from [String] the duplicate
        # @param into [String] the entity that stays
        # @return [Hash] { merged: { id:, name:, type: }, into: { id:, name:, type: } }
        #
        def merge(from, into)
          source = entity(from)
          merged = brief(source)
          target = memory.merge_entities(source, into: entity(into))
          report({ merged:, into: target.slice(:id, :name, :type) }) do
            out.puts "Merged #{EntityLines.full_label(merged)} into #{EntityLines.full_label(target)}",
                     "  now in #{EntityLines.memories(target[:mention_count])}; undo with: htm entities unmerge #{merged[:id]}"
          end
        end

        # Undo a merge: the entity stands for itself again
        #
        # @param name [String] the merged entity's own name or id
        # @return [Hash] its entity view
        #
        def unmerge(name)
          entity = NodeView.entity_view(memory.unmerge_entity(merged(name)))
          report(entity) do
            out.puts "#{EntityLines.full_label(entity)} stands for itself again, in #{EntityLines.memories(entity[:mention_count])}"
          end
        end

        # Record another name for an entity
        #
        # @return [Hash] its entity view
        #
        def alias_entity(name, alias_text)
          entity = NodeView.entity_view(memory.alias_entity(entity(name), alias_text))
          report(entity) do
            out.puts "#{EntityLines.full_label(entity)} is also known as: #{EntityLines.list(entity[:aliases])}"
          end
        end

        # What memory holds about an entity: its names, counts, the entities
        # named with it and every active memory mentioning it, oldest first
        #
        # @return [Hash] NodeView.entity_report_view
        #
        def about(name)
          held = NodeView.entity_report_view(memory.entity_report(entity(name)))
          report(held) do
            print_pairs("What memory holds about #{EntityLines.full_label(held[:entity])}", EntityLines.report_pairs(held))
            out.puts '', 'Mentioned with:', EntityLines.related(held[:related]), '', 'Memories, oldest first:'
            print_entries(held[:nodes], '  None.')
          end
        end

        private

        # The entity +name+ stands for, among those of the console's type when it has one
        def entity(name) = entity_named(name, @type)

        def related_to(entity, **) = NodeView.related_entities_view(memory.related_entities(entity, **))

        # What names the merged entity +name+ (see EntityCommands.merged_reference)
        def merged(name)
          memory
          EntityCommands.merged_reference(name)
        end
      end
    end
  end
end
