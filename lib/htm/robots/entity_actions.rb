# frozen_string_literal: true

class HTM
  module Robots
    # The entity curator's changes (see actions.rb for the others). A merge
    # only sets merged_into_id, so HTM::Models::Entity#unmerge! undoes it.
    module Actions
      # The team whose reviews of entity pairs are stamped by default
      ENTITY_TEAM = 'entity_curator'

      # Two entities a team reviewed together. The review is a timestamp in
      # the metadata of the entity with the lower id, under
      # robot_review.<team>.<the other id>, written without touching
      # updated_at. A stamped pair stays reviewed until the stamp is removed.
      EntityPair = Data.define(:low, :high) do
        # @param entity_ids [Array<Integer>] the two entities, in any order
        # @return [EntityPair]
        # @raise [ArgumentError] unless there are two different ids
        def self.of(entity_ids)
          ids = Array(entity_ids).map(&:to_i).uniq.sort
          raise ArgumentError, 'an entity pair is exactly two different entities' unless ids.size == 2

          new(*ids)
        end

        # @return [Array<Integer>] the two ids, lower first
        def ids = [low, high]

        # Stamps the pair as reviewed by +team+
        #
        # @param team [String]
        # @return [EntityPair] self
        def stamp(team = ENTITY_TEAM)
          HTM.db[:entities].where(id: low).update(
            metadata: Sequel.lit(
              "jsonb_set(COALESCE(metadata, '{}'::jsonb), '{robot_review}', " \
              "COALESCE(metadata->'robot_review', '{}'::jsonb) || jsonb_build_object(?::text, " \
              "COALESCE(metadata->'robot_review'->?, '{}'::jsonb) || jsonb_build_object(?::text, ?::text)))",
              team, team, high.to_s, Time.now.utc.iso8601(6)
            )
          )
          self
        end

        # Whether +team+ has reviewed the pair
        #
        # @param team [String]
        # @return [Boolean]
        def reviewed?(team = ENTITY_TEAM)
          stamped = Sequel.lit("COALESCE(jsonb_exists(metadata->'robot_review'->?, ?), false)", team, high.to_s)
          HTM.db[:entities].where(id: low).get(stamped) == true
        end
      end

      module_function

      # Merges one entity into another: the merged entity's names, aliases
      # and mentions from now on stand for the target
      #
      # @param from_id [Integer] Entity to merge away (must stand for itself)
      # @param into_id [Integer] Entity that stands for it afterwards
      # @return [Hash] :merged and :into entity ids (:into is the target's canonical entity)
      # @raise [ArgumentError] for an unknown or already merged entity, a merge into itself, or entities of two types
      #
      def merge_entities(from_id:, into_id:)
        from   = canonical_entity!(from_id)
        target = from.merge_into!(active_entity!(into_id))
        { merged: from.id, into: target.id }
      rescue HTM::EntityError => e
        raise ArgumentError, e.message
      end

      # Records another spelling of an entity
      #
      # @param entity_id [Integer]
      # @param alias_text [String] the other spelling
      # @return [Hash] :entity id and its :aliases afterwards
      # @raise [ArgumentError] for an unknown entity, a blank alias, the entity's
      #   own name, or a spelling another entity of the type already goes by
      #
      def alias_entity(entity_id:, alias_text:)
        entity = active_entity!(entity_id).canonical
        text   = HTM::EntityText.normalize_name(alias_text)
        refuse_taken_alias!(entity, text)
        entity.add_alias(text) or raise ArgumentError, "#{text.inspect} is not another spelling of #{entity.name.inspect}"
        { entity: entity.id, aliases: entity.aliases }
      end

      # Records that two entities are different things, so the pair is not
      # examined again
      #
      # @param entity_ids [Array<Integer>] the two entities
      # @param team [String] the team the decision is recorded for
      # @return [Hash] :separate with the two entity ids, lower first
      # @raise [ArgumentError] unless there are two distinct known entities,
      #   neither of them merged (a merged pair is no longer two records)
      #
      def keep_entities_separate(entity_ids:, team: ENTITY_TEAM)
        pair = EntityPair.of(Array(entity_ids).map { canonical_entity!(it).id })
        { separate: pair.stamp(team).ids }
      end

      # -- helpers -------------------------------------------------------------

      # @return [HTM::Models::Entity]
      # @raise [ArgumentError] when there is no such entity
      def active_entity!(id)
        HTM::Models::Entity.first(id: id.to_i) || raise(ArgumentError, "no entity #{id}")
      end

      # @return [HTM::Models::Entity] an entity that stands for itself
      # @raise [ArgumentError] when it is unknown or already merged
      def canonical_entity!(id)
        entity = active_entity!(id)
        target = entity.merged_into_id
        raise ArgumentError, "entity #{entity.id} is already merged into entity #{target}" if target

        entity
      end

      # @raise [ArgumentError] when another entity of the type is named, or
      #   has an alias, +text+
      def refuse_taken_alias!(entity, text)
        model  = HTM::Models::Entity
        scope  = model.of_type(entity.entity_type)
        holder = model.standing_for(scope.named(text).all + scope.with_alias(text).all).find { it.id != entity.id }
        raise ArgumentError, "#{text.inspect} already names entity #{holder.id} (#{holder.name})" if holder
      end
    end
  end
end
