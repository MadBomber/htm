# frozen_string_literal: true

class HTM
  # HTM's profile API: the short list of durable statements kept about one
  # entity (see HTM::Profile), read, written and placed in a context. Mixed
  # into HTM; relies on the host's @robot_id and #update_robot_activity.
  #
  # An entity is named as everywhere else: by its name, one of its aliases,
  # its id or its HTM::Models::Entity, and always resolves to the canonical
  # entity. There is one profile per entity, shared by every robot. Answers
  # are plain Hashes.
  #
  # Every write goes through HTM::Profile::Writer, which refuses one that
  # breaks a rule with an HTM::ProfileError saying why.
  module ProfileMemory
    # An entity's profile
    #
    # @param entity [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param type [String, Symbol, nil] entity type, for a name several types share
    # @param removed [Boolean] also list the entries removed from the profile, under :removed
    # @return [Hash] { entity: { id:, name:, type: }, entries: [entry], limits: { max_entries:,
    #   max_entry_length: }, counts: { entries:, active:, unsupported:, over_limit:, room: } }; an
    #   entry is { id:, entity_id:, kind:, content:, source_node_ids:, forgotten_source_ids:,
    #   status:, robot_id:, created_at:, updated_at: } with status :active, :unsupported (none of
    #   its sources is an active node) or :over_limit (past max_entries); only :active entries
    #   go into a context. The entity's own entries come first, then those of entities merged into it.
    # @raise [NotFoundError, EntityError] as for #entity
    #
    # @example
    #   htm.profile("Maria Okafor")[:entries].map { [it[:kind], it[:content]] }
    #
    def profile(entity, type: nil, removed: false)
      found = profile_entity(entity, type:)
      view  = HTM::Profile.of(found).to_h
      removed ? view.merge(removed: HTM::Profile.removed(found).map(&:to_h)) : view
    end

    # Add an entry to an entity's profile
    #
    # @param entity [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param kind [String, Symbol] identity, attribute, relationship or instruction
    # @param content [String] the statement: true for months, stated and not guessed,
    #   written with names and not pronouns; stored on one line
    # @param sources [Array<Integer>] ids of the nodes it comes from; an instruction
    #   needs at least one (it is recorded only when it was explicitly given)
    # @param type [String, Symbol, nil] entity type, for a name several types share
    # @return [Hash] the entry (see #profile)
    # @raise [NotFoundError, EntityError] as for #entity
    # @raise [ProfileError] when the write breaks a rule: unknown kind, empty or too long
    #   content, full profile, duplicate, unknown source, instruction without a source
    #
    # @example
    #   node_id = htm.remember("Maria asked for measurements in metric units, always")
    #   htm.profile_add("Maria Okafor", kind: :instruction, content: "Give measurements in metric units", sources: [node_id])
    #
    def profile_add(entity, kind:, content:, sources: [], type: nil)
      found = profile_entity(entity, type:)
      HTM::Profile::Writer.add(found, kind:, content:, sources:, robot_id: @robot_id).to_h
    end

    # Change an entry of a profile. What is not given stays as it is.
    #
    # @param entry_id [Integer] the entry's id (see #profile)
    # @param content [String, nil] the new statement
    # @param kind [String, Symbol, nil] the new kind
    # @param sources [Array<Integer>, nil] the nodes it comes from, replacing the stored ones
    # @return [Hash] the entry (see #profile)
    # @raise [ValidationError] for an entry_id that is not a positive Integer
    # @raise [NotFoundError] when no profile holds such an entry
    # @raise [ProfileError] as for #profile_add
    #
    # @example
    #   htm.profile_edit(12, content: "Maria Okafor is a structural engineer in Abuja", sources: [88])
    #
    def profile_edit(entry_id, content: nil, kind: nil, sources: nil)
      InputValidator.positive_integer!(entry_id, "entry_id")
      update_robot_activity
      HTM::Profile::Writer.edit(entry_id, content:, kind:, sources:).to_h
    end

    # Remove an entry from its profile. A soft delete: #profile_restore undoes it.
    #
    # @param entry_id [Integer] the entry's id (see #profile)
    # @return [Hash] the entry as it was, with status :removed
    # @raise [ValidationError] for an entry_id that is not a positive Integer
    # @raise [NotFoundError] when no profile holds such an entry
    #
    # @example
    #   htm.profile_remove(12)
    #
    def profile_remove(entry_id)
      InputValidator.positive_integer!(entry_id, "entry_id")
      update_robot_activity
      HTM::Profile::Writer.remove(entry_id).to_h
    end

    # Put a removed entry back into its profile
    #
    # @param entry_id [Integer] the entry's id (see #profile with removed: true)
    # @return [Hash] the entry (see #profile)
    # @raise [ValidationError] for an entry_id that is not a positive Integer
    # @raise [NotFoundError] when there is no such entry, or its entity was deleted
    # @raise [ProfileError] when the profile is full or already says the same
    #
    # @example
    #   htm.profile_restore(12)
    #
    def profile_restore(entry_id)
      InputValidator.positive_integer!(entry_id, "entry_id")
      update_robot_activity
      HTM::Profile::Writer.restore(entry_id).to_h
    end

    # An entity's profile as the text that goes at the head of a context:
    # one header line, then one line per active entry, by kind. To get it
    # together with the memories in working memory, pass the entity to
    # WorkingMemory#assemble_context as profile:.
    #
    # @param entity [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param max_tokens [Integer, nil] cut to whole entries that fit; nil for no limit
    # @param type [String, Symbol, nil] entity type, for a name several types share
    # @return [String] empty when the profile has no active entry
    # @raise [NotFoundError, EntityError] as for #entity
    #
    # @example
    #   htm.profile_context("Maria Okafor")
    #   # => "Profile of Maria Okafor (person), recalled from memory:\n- IDENTITY: Maria Okafor is ..."
    #   htm.working_memory.assemble_context(strategy: :balanced, profile: "Maria Okafor")
    #
    def profile_context(entity, max_tokens: nil, type: nil)
      HTM::Profile.of(profile_entity(entity, type:)).to_context(max_tokens:)
    end

    private

    # The entity a profile call is about
    #
    # @raise [NotFoundError, EntityError] see HTM::EntityLookup#entity!
    def profile_entity(entity, type: nil)
      update_robot_activity
      HTM::EntityLookup.find!(entity, type:)
    end
  end
end
