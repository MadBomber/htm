# frozen_string_literal: true

require_relative 'tool'

class HTM
  module MCP
    # How the entity tools' arguments name an entity
    ENTITY_REFERENCE = "The entity's name, one of its aliases, or its id (use the id when several entities share a name)"

    # How the entity tools' type argument picks one of several entities
    ENTITY_TYPE = "The entity's type, for a name that entities of several types share"

    # Finds entities by a name that may be misspelled
    module EntitySearch
      private

      # Summaries of the entities whose name or an alias resembles +query+,
      # most similar first; a merged match gives the entity standing for it
      #
      # @param query [String]
      # @param type [String, nil] only entities of this type
      # @param limit [Integer]
      # @param min_similarity [Float] pg_trgm similarity to reach, 0.0-1.0
      # @return [Array<Hash>] see HTM#entity
      # @raise [HTM::ValidationError] for a limit that is not a positive Integer
      def matching_entities(query, type:, limit:, min_similarity:)
        HTM::InputValidator.positive_integer!(limit, "limit")
        model = HTM::Models::Entity
        found = of_type(model.standing_for(model.search(query, min_similarity:).all), type)

        HTM::EntityMemory::Facts.summaries(found.first(limit))
      end

      # +entities+ of the given type; all of them without one
      def of_type(entities, type)
        return entities unless type

        wanted = HTM::EntityText.normalize_type(type)
        entities.select { it.entity_type == wanted }
      end
    end

    # Tool: List or search the entities memory mentions
    class EntitiesTool < Tool
      include EntitySearch

      read_only!
      description "List the entities memory is about (people, organizations, locations, products, events), most " \
                  "mentioned first. With query, search entity names and aliases instead (typo-tolerant), most similar " \
                  "first. With unmentioned, list instead the entities no memory mentions (delete_entity removes one)."

      arguments do
        optional(:query).filled(:string).description("Name to search for - can contain typos (e.g., 'alice chenn' finds 'Alice Chen')")
        optional(:type).filled(:string).description("Only entities of this type (e.g., 'person', 'organization')")
        optional(:limit).filled(:integer).description("Maximum number of entities (default: 20)")
        optional(:min_similarity).filled(:float).description("Minimum similarity for query, 0.0-1.0 (default: 0.3, lower = more fuzzy)")
        optional(:unmentioned).filled(:bool).description(
          "List the entities no memory mentions, by name, instead of the mentioned ones (default: false; not with query)"
        )
      end

      def call(query: nil, type: nil, limit: 20, min_similarity: 0.3, unmentioned: false)
        log_info "EntitiesTool called: query=#{query.inspect}, type=#{type.inspect}, limit=#{limit}, unmentioned=#{unmentioned}"
        return failure("unmentioned lists entities; give it without a query") if query && unmentioned

        guarded do
          entity_type!(type)
          found    = query ? matching_entities(query, type:, limit:, min_similarity:) : session_htm.entities(type:, limit:, unmentioned:)
          entities = entities_view(found)

          success(query:, type:, unmentioned:, count: entities.length, entities:)
        end
      end
    end

    # Tool: One entity's names and how often and when memory mentions it
    class EntityTool < Tool
      read_only!
      description "Show one entity: its canonical name, type, aliases (every other name it answers to), how many " \
                  "memories mention it, and when it was first and last seen"

      arguments do
        required(:entity).filled(:string).description(ENTITY_REFERENCE)
        optional(:type).filled(:string).description(ENTITY_TYPE)
      end

      def call(entity:, type: nil)
        log_info "EntityTool called: entity=#{entity.inspect}, type=#{type.inspect}"

        guarded { success(entity: entity_view(session_htm.entity(entity_named(entity, type)))) }
      end
    end

    # Tool: Entities mentioned together with an entity
    class RelatedEntitiesTool < Tool
      read_only!
      description "Find the entities mentioned in the same memories as an entity, most shared memories first " \
                  "(weight is the number of memories mentioning both)"

      arguments do
        required(:entity).filled(:string).description(ENTITY_REFERENCE)
        optional(:type).filled(:string).description(ENTITY_TYPE)
        optional(:limit).filled(:integer).description("Maximum number of related entities (default: 10)")
      end

      def call(entity:, type: nil, limit: 10)
        log_info "RelatedEntitiesTool called: entity=#{entity.inspect}, limit=#{limit}"

        guarded do
          about   = entity_named(entity, type)
          related = related_entities_view(session_htm.related_entities(about, limit:))

          success(entity: entity_brief(about), count: related.length, related:)
        end
      end
    end

    # Tool: The memories mentioning an entity
    class EntityNodesTool < Tool
      read_only!
      description "List the memories that mention an entity (under any of its names), latest event first, " \
                  "optionally only those from a timeframe or whose state was true at a moment"

      arguments do
        required(:entity).filled(:string).description(ENTITY_REFERENCE)
        optional(:type).filled(:string).description(ENTITY_TYPE)
        optional(:limit).filled(:integer).description("Maximum number of memories (default: 20)")
        optional(:timeframe).filled(:string).description(
          "Only memories from this time: natural language ('last week') or ISO8601 'start..end'"
        )
        optional(:as_of).filled(:string).description(
          "Only memories whose state was true at this moment (ISO8601 or natural language)"
        )
      end

      def call(entity:, type: nil, limit: 20, timeframe: nil, as_of: nil)
        log_info "EntityNodesTool called: entity=#{entity.inspect}, limit=#{limit}, timeframe=#{timeframe.inspect}"

        guarded do
          about = entity_named(entity, type)
          found = session_htm.entity_nodes(about, limit:, as_of:, timeframe: timeframe_input(timeframe))
          nodes = node_summaries(nodes_with_tags(found.map(&:id)))

          success(entity: entity_brief(about), as_of:, timeframe:, count: nodes.length, nodes:)
        end
      end
    end

    # Tool: Everything memory holds about an entity
    class EntityReportTool < Tool
      read_only!
      description "Report everything memory holds about an entity: its names, counts (memories, soft-deleted " \
                  "memories still stored, mentions), the entities it appears with, and every memory mentioning it " \
                  "(oldest event first) with how each one writes its name"

      arguments do
        required(:entity).filled(:string).description(ENTITY_REFERENCE)
        optional(:type).filled(:string).description(ENTITY_TYPE)
      end

      def call(entity:, type: nil)
        log_info "EntityReportTool called: entity=#{entity.inspect}"

        guarded { success(**entity_report_view(session_htm.entity_report(entity_named(entity, type)))) }
      end
    end

    # Tool: Say that a node mentions an entity
    class AddEntityTool < Tool
      description "Record that a memory node mentions an entity. The entity is created when memory does not know " \
                  "it; the node's propositions that name it get the mention too."

      arguments do
        required(:node_id).filled(:integer).description("The ID of the node")
        required(:name).filled(:string).description("The entity's name or one of its aliases")
        required(:type).filled(:string).description("The entity's type: one of the configured types (e.g., 'person', 'organization')")
      end

      def call(node_id:, name:, type:)
        log_info "AddEntityTool called: node_id=#{node_id}, name=#{name.inspect}, type=#{type.inspect}"

        guarded do
          entity = session_htm.add_entity(node_id, name, type: configured_entity_type!(type))

          success(node_id:, entity:, entities: entities_of(node_id))
        end
      end
    end

    # Tool: Say that a node does not mention an entity
    class RemoveEntityTool < Tool
      description "Remove an entity from a memory node: every mention of it on that node (its propositions keep " \
                  "theirs). The entity and its other mentions are left alone."

      arguments do
        required(:node_id).filled(:integer).description("The ID of the node")
        required(:entity).filled(:string).description(ENTITY_REFERENCE)
        optional(:type).filled(:string).description(ENTITY_TYPE)
      end

      def call(node_id:, entity:, type: nil)
        log_info "RemoveEntityTool called: node_id=#{node_id}, entity=#{entity.inspect}"

        guarded do
          about   = entity_named(entity, type)
          removed = session_htm.remove_entity(node_id, about)

          success(node_id:, entity: entity_brief(about), removed:, entities: entities_of(node_id))
        end
      end
    end

    # Tool: Merge a duplicate entity into another
    class MergeEntitiesTool < Tool
      description "Merge a duplicate entity into the entity of the same type that stays: its name, aliases and " \
                  "mentions then answer to that one. Nothing is deleted; unmerge_entity undoes it."

      arguments do
        required(:entity).filled(:string).description("The duplicate: its name, one of its aliases, or its id")
        required(:into).filled(:string).description("The entity that stays: its name, one of its aliases, or its id")
        optional(:type).filled(:string).description("The type of both entities, for a name that entities of several types share")
      end

      def call(entity:, into:, type: nil)
        log_info "MergeEntitiesTool called: entity=#{entity.inspect}, into=#{into.inspect}"

        guarded do
          merged = entity_brief(entity_named(entity, type))
          kept   = session_htm.merge_entities(merged[:id], into: entity_named(into, type)).slice(:id, :name, :type)

          success(merged:, into: kept, message: "Merged into '#{kept[:name]}'. Use unmerge_entity to undo.")
        end
      end
    end

    # Tool: Undo an entity merge
    class UnmergeEntityTool < Tool
      description "Undo a merge: the merged entity stands for itself again, with the aliases and mentions it had"

      arguments do
        required(:entity).filled(:string).description("The merged entity's own name, or its id")
      end

      def call(entity:)
        log_info "UnmergeEntityTool called: entity=#{entity.inspect}"

        guarded { success(entity: entity_view(session_htm.unmerge_entity(entity))) }
      end
    end

    # Tool: Give an entity another name
    class AliasEntityTool < Tool
      description "Record another name for an entity (e.g., 'Dr. Chen' for 'Alice Chen'), so that name finds it " \
                  "too. To join two entities that both exist, use merge_entities."

      arguments do
        required(:entity).filled(:string).description(ENTITY_REFERENCE)
        required(:alias_text).filled(:string).description("The other name")
        optional(:type).filled(:string).description(ENTITY_TYPE)
      end

      def call(entity:, alias_text:, type: nil)
        log_info "AliasEntityTool called: entity=#{entity.inspect}, alias_text=#{alias_text.inspect}"

        guarded { success(entity: entity_view(session_htm.alias_entity(entity_named(entity, type), alias_text))) }
      end
    end

    # Tool: Forget every memory mentioning an entity
    class ForgetEntityTool < Tool
      destructive!
      description "Forget an entity: soft-delete every memory that mentions it (recoverable with restore, one " \
                  "node at a time). The entity's name and aliases stay. Requires confirm: 'confirmed'."

      arguments do
        required(:entity).filled(:string).description(ENTITY_REFERENCE)
        required(:confirm).filled(:string).description("Must be 'confirmed'")
        optional(:type).filled(:string).description(ENTITY_TYPE)
      end

      def call(entity:, confirm:, type: nil)
        log_info "ForgetEntityTool called: entity=#{entity.inspect}"

        guarded do
          about    = entity_named(entity, type)
          node_ids = session_htm.forget_entity(about, confirm: htm_confirmation(confirm))

          success(entity: entity_brief(about), count: node_ids.length, node_ids:,
                  message: "Memories soft-deleted. Use restore on each node_id to recover.")
        end
      end
    end

    # Tool: Delete an entity nothing mentions
    class DeleteEntityTool < Tool
      destructive!
      description "Delete an entity that no memory mentions (entities with unmentioned: true lists them), e.g. one " \
                  "created by mistake: its name is no longer looked up. An entity memories still mention is refused " \
                  "(remove_entity or forget_entity first), as is one other entities are merged into (unmerge_entity first)."

      arguments do
        required(:entity).filled(:string).description(ENTITY_REFERENCE)
        optional(:type).filled(:string).description(ENTITY_TYPE)
      end

      def call(entity:, type: nil)
        log_info "DeleteEntityTool called: entity=#{entity.inspect}, type=#{type.inspect}"

        guarded do
          about = entity_named(entity, type)
          session_htm.delete_entity(about)

          success(entity: entity_brief(about), message: "Entity deleted; no memory mentioned it.")
        end
      end
    end

    # Entity tools for registration
    ENTITY_TOOLS = [
      EntitiesTool,
      EntityTool,
      RelatedEntitiesTool,
      EntityNodesTool,
      EntityReportTool,
      AddEntityTool,
      RemoveEntityTool,
      MergeEntitiesTool,
      UnmergeEntityTool,
      AliasEntityTool,
      ForgetEntityTool,
      DeleteEntityTool
    ].freeze
  end
end
