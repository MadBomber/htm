# frozen_string_literal: true

class HTM
  module Robots
    # The profile keeper's changes (see actions.rb for the others). Each
    # writes through HTM::Profile::Writer, the path HTM#profile_add takes,
    # so a robot is held to the same limits as a person, and each is told
    # which memory it acts on: that memory becomes a source of what is
    # written, so nothing enters a profile without one. A removal is a soft
    # delete, undone by HTM#profile_restore.
    module Actions
      # The team whose reviews of (memory, entity) cases are stamped by default
      PROFILE_TEAM = 'profile_keeper'

      # How a memory must be known to change a profile: said or extracted
      # from what was said, never inferred or supposed
      DIRECT_STATUSES = %w[asserted extracted].freeze

      # A memory a team reviewed for the profile of one entity. The review
      # is a timestamp in the node's metadata under
      # robot_review.<team>.<entity id>, written without touching
      # updated_at, so the case comes back only when the memory changes.
      ProfileCase = Data.define(:node_id, :entity_id) do
        # Stamps the case as reviewed by +team+
        #
        # @param team [String]
        # @return [ProfileCase] self
        def stamp(team = PROFILE_TEAM)
          HTM.db[:nodes].where(id: node_id).update(
            metadata: Sequel.lit(
              "jsonb_set(COALESCE(metadata, '{}'::jsonb), '{robot_review}', " \
              "COALESCE(metadata->'robot_review', '{}'::jsonb) || jsonb_build_object(?::text, " \
              "COALESCE(metadata->'robot_review'->?, '{}'::jsonb) || jsonb_build_object(?::text, ?::text)))",
              team, team, entity_id.to_s, Time.now.utc.iso8601(6)
            )
          )
          self
        end

        # Whether +team+ has reviewed the case since the memory last changed
        #
        # @param team [String]
        # @return [Boolean]
        def reviewed?(team = PROFILE_TEAM)
          stamped = Sequel.lit("COALESCE((metadata->'robot_review'->?->>?)::timestamptz >= updated_at, false)", team, entity_id.to_s)
          HTM.db[:nodes].where(id: node_id).get(stamped) == true
        end
      end

      module_function

      # Adds an entry to an entity's profile, with the memory as its source
      #
      # @param entity_id [Integer] the entity the profile is about
      # @param node_id [Integer] the memory the entry comes from
      # @param kind [String] identity, attribute, relationship or instruction
      # @param content [String] the statement
      # @param robot_id [Integer, nil] the robot acting
      # @return [Hash] :added entry id, its :kind, :content and :sources
      # @raise [ArgumentError] for an unknown entity, a memory that is gone or not
      #   directly known, or a write the profile's rules refuse (with the reason)
      #
      def add_profile_entry(entity_id:, node_id:, kind:, content:, robot_id: nil)
        profile_write do
          source = direct_node!(node_id)
          entry  = HTM::Profile::Writer.add(profiled_entity!(entity_id), kind:, content:, sources: [source], robot_id:)
          { added: entry.id, kind: entry.kind, content: entry.content, sources: entry.source_node_ids }
        end
      end

      # Rewrites an entry of an entity's profile and adds the memory to its sources
      #
      # @param entity_id [Integer] the entity the profile is about
      # @param entry_id [Integer] the entry to rewrite
      # @param node_id [Integer] the memory that calls for the change
      # @param content [String] the new statement
      # @return [Hash] :edited entry id, its :content and :sources
      # @raise [ArgumentError] as for .add_profile_entry, and for an entry of another profile
      #
      def edit_profile_entry(entity_id:, entry_id:, node_id:, content:)
        profile_write do
          source = direct_node!(node_id)
          entry  = HTM::Profile::Writer.edit(profile_entry!(entity_id, entry_id).id, content:, cite: [source])
          { edited: entry.id, content: entry.content, sources: entry.source_node_ids }
        end
      end

      # Removes an entry from an entity's profile (a soft delete)
      #
      # @param entity_id [Integer] the entity the profile is about
      # @param entry_id [Integer] the entry to remove
      # @return [Hash] :removed entry id and its :content as it was
      # @raise [ArgumentError] for an unknown entity or an entry of another profile
      #
      def remove_profile_entry(entity_id:, entry_id:)
        profile_write do
          entry = HTM::Profile::Writer.remove(profile_entry!(entity_id, entry_id).id)
          { removed: entry.id, content: entry.content }
        end
      end

      # -- helpers -------------------------------------------------------------

      # Runs a profile change; what the profile's rules refuse comes back
      # as the ArgumentError a tool reports to its robot
      def profile_write
        yield
      rescue HTM::ProfileError, HTM::NotFoundError, HTM::EntityError => e
        raise ArgumentError, e.message
      end

      # @return [HTM::Models::Entity] the canonical entity of +entity_id+
      # @raise [HTM::NotFoundError] when there is no such entity
      def profiled_entity!(entity_id) = HTM::EntityLookup.find!(entity_id.to_i)

      # @return [Integer] the id of an active memory that is directly known
      # @raise [ArgumentError] when it is gone, or only inferred or supposed
      def direct_node!(node_id)
        node = HTM::Models::Node.first(id: node_id.to_i) or raise ArgumentError, "no memory #{node_id}"
        id = node.id
        status = node.epistemic_status
        return id if DIRECT_STATUSES.include?(status)

        raise ArgumentError, "memory #{id} is #{status}: a profile takes only what was stated"
      end

      # @return [HTM::Profile::Entry] the entry, when it is part of the entity's profile
      # @raise [ArgumentError] when the profile holds no such entry
      def profile_entry!(entity_id, entry_id)
        entity = profiled_entity!(entity_id)
        HTM::Profile.of(entity).entry(entry_id) or
          raise ArgumentError, "entry #{entry_id} is not part of the profile of #{entity.name}; act only on the entries shown"
      end
    end
  end
end
