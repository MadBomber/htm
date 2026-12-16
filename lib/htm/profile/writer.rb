# frozen_string_literal: true

class HTM
  class Profile
    # The one way a profile changes. Every write runs in a transaction that
    # locks the entity's row, reads the profile under the lock and checks
    # HTM::Profile::Rules, so two writers cannot fill the last place twice.
    # HTM#profile_add and its siblings and the profile_keeper robot team
    # both write through here.
    #
    # @example
    #   maria = HTM::EntityLookup.find!('Maria Okafor')
    #   entry = HTM::Profile::Writer.add(maria, kind: :instruction, content: 'Give measurements in metric units', sources: [42])
    #   HTM::Profile::Writer.edit(entry.id, content: 'Give measurements in SI units')
    #   HTM::Profile::Writer.remove(entry.id)
    #
    module Writer
      module_function

      # Add an entry to an entity's profile
      #
      # @param entity [HTM::Models::Entity] a canonical entity
      # @param kind [String, Symbol] one of HTM::Profile::KINDS
      # @param content [String] the statement
      # @param sources [Array<Integer>] ids of the nodes it comes from
      # @param robot_id [Integer, nil] the robot writing it
      # @return [Entry]
      # @raise [HTM::ProfileError] when a rule is broken (see Rules)
      def add(entity, kind:, content:, sources: [], robot_id: nil)
        locked(entity) do |profile|
          kind = Rules.kind!(kind)
          text = Rules.content!(content, profile.limits)
          Rules.room!(profile)
          Rules.unique!(profile, kind, text)
          ids = Rules.sources!(sources)
          Rules.cited!(kind, ids)
          model.create(entity_id: entity.id, kind:, content: text, source_node_ids: model.source_array(ids), robot_id:).id
        end
      end

      # Change an entry. What is not given stays as it is.
      #
      # @param entry_id [Integer]
      # @param content [String, nil] the new statement
      # @param kind [String, Symbol, nil] the new kind
      # @param sources [Array<Integer>, nil] the nodes it comes from, replacing the stored ones
      # @param cite [Array<Integer>] nodes added to the ones it comes from
      # @return [Entry]
      # @raise [HTM::NotFoundError] when no profile holds such an entry
      # @raise [HTM::ProfileError] when a rule is broken (see Rules)
      def edit(entry_id, content: nil, kind: nil, sources: nil, cite: [])
        record = find!(entry_id)
        locked(owner(record)) do |profile|
          kind = Rules.kind!(kind || record.kind)
          text = revised_content(record, content, profile.limits)
          id = record.id
          Rules.unique!(profile, kind, text, except: id)
          ids = revised_sources(record, sources, cite)
          Rules.cited!(kind, ids)
          record.update(kind:, content: text, source_node_ids: model.source_array(ids))
          id
        end
      end

      # Remove an entry from its profile: a soft delete, undone by .restore
      #
      # @param entry_id [Integer]
      # @return [Entry] the entry, with status :removed
      # @raise [HTM::NotFoundError] when no profile holds such an entry
      def remove(entry_id)
        record = find!(entry_id)
        record.soft_delete!
        Entry.of(record, status: :removed, live: Sources.live(record.source_ids))
      end

      # Put a removed entry back
      #
      # @param entry_id [Integer]
      # @return [Entry]
      # @raise [HTM::NotFoundError] when there is no such entry, or its entity is gone
      # @raise [HTM::ProfileError] when the profile is full or already says the same
      def restore(entry_id)
        record = model.with_deleted.first(id: entry_id.to_i) or raise HTM::NotFoundError, "Profile entry not found: #{entry_id}"
        locked(owner(record)) do |profile|
          if record.deleted?
            Rules.room!(profile)
            Rules.unique!(profile, record.kind, record.content)
            record.restore!
          end
          record.id
        end
      end

      # Remove every entry of an entity's profile (soft deletes), as HTM#forget_entity does
      #
      # @param entity [HTM::Models::Entity] a canonical entity
      # @return [Array<Integer>] ids of the entries removed
      def clear(entity)
        entries = model.for_entities(entity)
        ids = entries.select_order_map(:id)
        entries.update(deleted_at: Time.now) unless ids.empty?
        ids
      end

      # -- helpers -------------------------------------------------------------

      def model = HTM::Models::ProfileEntry

      # @param record [HTM::Models::ProfileEntry]
      # @param content [String, nil] the new statement; nil keeps the stored one
      # @param limits [Profile::Limits]
      # @return [String] the entry's content after an edit, checked
      # @raise [HTM::ProfileError] see Rules.content!
      def revised_content(record, content, limits)
        content.nil? ? record.content : Rules.content!(content, limits)
      end

      # @param record [HTM::Models::ProfileEntry]
      # @param sources [Array<Integer>, nil] replace the stored sources; nil keeps them
      # @param cite [Array<Integer>] added to them
      # @return [Array<Integer>] the entry's sources after an edit, checked
      # @raise [HTM::ProfileError] see Rules.sources!
      def revised_sources(record, sources, cite)
        (sources.nil? ? record.source_ids : Rules.sources!(sources)) | Rules.sources!(cite)
      end

      # @return [HTM::Models::ProfileEntry] an entry that is part of a profile
      # @raise [HTM::NotFoundError]
      def find!(entry_id)
        model.first(id: entry_id.to_i) or raise HTM::NotFoundError, "Profile entry not found: #{entry_id}"
      end

      # @param record [HTM::Models::ProfileEntry]
      # @return [HTM::Models::Entity] the canonical entity whose profile holds the entry
      # @raise [HTM::NotFoundError] when that entity was deleted
      def owner(record) = HTM::EntityLookup.find!(record.entity_id)

      # Runs the block with the entity's profile, read while the entity's
      # row is locked, and returns the entry whose id the block gives
      #
      # @param entity [HTM::Models::Entity] a canonical entity
      # @yieldparam profile [Profile]
      # @yieldreturn [Integer] id of the entry written
      # @return [Entry] the entry as the profile has it afterwards
      def locked(entity)
        HTM.db.transaction do
          HTM::Models::Entity.lock_for_merge([entity.id])
          id = yield Profile.of(entity)
          Profile.of(entity).entry(id)
        end
      end
    end
  end
end
