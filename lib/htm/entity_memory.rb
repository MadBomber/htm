# frozen_string_literal: true

class HTM
  # HTM's entity API: who and what memory is about. Lists and describes the
  # entities nodes mention, corrects them by hand (link, unlink, merge,
  # alias), and answers "what do we hold about X" and "forget X". Mixed into
  # HTM; relies on the host's @long_term_memory, @working_memory,
  # #update_robot_activity and #enrich.
  #
  # An entity is named by its name, one of its aliases, its id or its
  # HTM::Models::Entity. A name that entities of several types share raises
  # HTM::EntityError: name the entity by its id (#entity takes type: to find
  # it). Every answer is about the canonical entity and covers everything
  # merged into it. Answers are plain Hashes (HTM::EntityMemory::Facts);
  # HTM::NodeView turns them into JSON-ready views.
  module EntityMemory
    # Latest nodes an entity's timeline starts from (HTM#timeline(entity:))
    TIMELINE_NODES = 200

    # The entities memory mentions most
    #
    # @param type [String, Symbol, Array, nil] only entities of these types
    # @param limit [Integer] entities at most
    # @param unmentioned [Boolean] list instead the entities no active node mentions
    #   (under any name merged into them), by name: the ones #delete_entity can remove
    # @return [Array<Hash>] entity summaries (see #entity), most mentioned first;
    #   entities no active node mentions are left out
    # @raise [ValidationError] for a limit that is not a positive Integer
    #
    # @example
    #   htm.entities(type: :person, limit: 5).map { [it[:name], it[:mention_count]] }
    #   htm.entities(unmentioned: true).map { it[:name] }
    #
    def entities(type: nil, limit: 20, unmentioned: false)
      InputValidator.positive_integer!(limit, "limit")
      update_robot_activity
      Facts.summaries(Facts.public_send(Facts::LISTS.fetch(unmentioned == true), type:, limit:))
    end

    # Delete an entity nothing mentions: a leftover of a correction, or a
    # mistake. A soft delete: its row, aliases and the mentions soft-deleted
    # nodes have of it stay stored, and no lookup finds it any more.
    #
    # @param name_or_id [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param type [String, Symbol, nil] entity type, for a name several types share
    # @return [Hash] the entity's summary (see #entity) as it was
    # @raise [NotFoundError, EntityError] as for #entity
    # @raise [EntityError] when active nodes still mention it (#forget_entity or
    #   #remove_entity first), other entities are merged into it (#unmerge_entity first),
    #   or it has a profile (#profile_remove its entries first)
    #
    # @example
    #   htm.delete_entity("Mercury", type: :person)
    #
    def delete_entity(name_or_id, type: nil)
      deleted = Facts.delete(HTM::EntityLookup.find!(name_or_id, type:))
      entities_changed
      deleted
    end

    # One entity: its names, how often and when memory mentions it
    #
    # @param name_or_id [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param type [String, Symbol, nil] entity type, for a name several types share
    # @return [Hash] { id:, name:, type:, description:, aliases:, mention_count:, first_seen_at:, last_seen_at: }
    #   where aliases are its other names (its aliases, and the names and aliases merged
    #   into it) and the two dates are Times (nil when no active node mentions it)
    # @raise [NotFoundError] when memory knows no such entity
    # @raise [EntityError] when the name stands for several entities
    #
    # @example
    #   htm.entity("Dr. Chen") # => { id: 7, name: "Alice Chen", type: "person", aliases: ["Dr. Chen"], ... }
    #
    def entity(name_or_id, type: nil) = Facts.summary(entity_named(name_or_id, type:))

    # The active nodes that mention an entity, latest event first
    #
    # @param name [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param as_of [Time, Date, String, nil] only nodes whose state was true at that moment
    # @param timeframe [nil, Range, Array<Range>, Date, Time, String] only nodes that happened then
    # @param limit [Integer] nodes at most
    # @return [Array<HTM::Models::Node>]
    # @raise [NotFoundError, EntityError] as for #entity
    # @raise [ValidationError] for an invalid limit, as_of or timeframe
    #
    # @example
    #   htm.entity_nodes("Alice Chen", as_of: "2025-01-01").map(&:content)
    #
    def entity_nodes(name, as_of: nil, timeframe: nil, limit: 20)
      InputValidator.positive_integer!(limit, "limit")
      nodes = Facts.node_filters(timeframe:, as_of:).apply(entity_named(name).nodes)
      nodes.reverse(:occurred_at, HTM::Models::Node::ID).limit(limit).all
    end

    # The entities mentioned together with an entity
    #
    # @param name [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param limit [Integer] entities at most
    # @return [Array<Hash>] { id:, name:, type:, weight: } with weight the number of
    #   active nodes mentioning both, heaviest first
    # @raise [NotFoundError, EntityError] as for #entity
    # @raise [ValidationError] for a limit that is not a positive Integer
    #
    # @example
    #   htm.related_entities("Alice Chen") # => [{ id: 9, name: "Globex", type: "organization", weight: 4 }]
    #
    def related_entities(name, limit: 10)
      InputValidator.positive_integer!(limit, "limit")
      Facts.related(entity_named(name), limit:)
    end

    # Record that a node mentions an entity (created when memory does not
    # know it). The link reaches the node's propositions that name it.
    #
    # @param node_id [Integer] the node
    # @param name [String] the entity's name or alias
    # @param type [String, Symbol] its type (one of HTM.config.entity_types)
    # @return [Hash] the entity as { id:, name:, type: }
    # @raise [ValidationError] for a node_id that is not a positive Integer
    # @raise [NotFoundError] when there is no such node
    # @raise [EntityError] for a blank name or a type that is not configured
    #
    # @example
    #   htm.add_entity(42, "Alice Chen", type: :person)
    #
    def add_entity(node_id, name, type:)
      InputValidator.positive_integer!(node_id, "node_id")
      linked = Facts.link(node_id, name:, type:)
      entities_changed
      linked
    end

    # Remove an entity from a node: every mention of it there, under any
    # name. The propositions extracted from the node lose the mentions they
    # inherited from it, unless another of their sources still mentions
    # the entity.
    #
    # @param node_id [Integer] the node
    # @param name [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param type [String, Symbol, nil] entity type, for a name several types share
    # @return [Integer] mentions removed (0 when the node did not mention it)
    # @raise [ValidationError] for a node_id that is not a positive Integer
    # @raise [NotFoundError, EntityError] as for #entity
    #
    # @example
    #   htm.remove_entity(42, "Alice Chen")
    #
    def remove_entity(node_id, name, type: nil)
      InputValidator.positive_integer!(node_id, "node_id")
      found   = HTM::EntityLookup.find!(name, type:)
      removed = HTM::Models::NodeEntity.for_node(node_id).for_entities(found).delete
      HTM::EntityPropagation.retract(node_id, found)
      entities_changed
      removed
    end

    # Merge one entity into another: its name, aliases, mentions and profile
    # entries count for the target from now on. Nothing is rewritten, so
    # #unmerge_entity undoes it. The target's profile lists its own entries
    # first; when the two profiles together hold more than
    # profile.max_entries, the entries past the limit are kept, marked
    # :over_limit and left out of contexts until some are removed (#profile).
    #
    # @param name [String, Integer, HTM::Models::Entity] the duplicate
    # @param into [String, Integer, HTM::Models::Entity] the entity that stays
    # @return [Hash] the target's summary (see #entity)
    # @raise [NotFoundError, EntityError] as for #entity, and when both are the same entity
    #
    # @example
    #   htm.merge_entities("A. Chen", into: "Alice Chen")
    #
    def merge_entities(name, into:)
      target = HTM::EntityLookup.find!(name).merge_into!(HTM::EntityLookup.find!(into))
      entities_changed
      Facts.summary(target)
    end

    # Undo a merge: the entity stands for itself again, with the aliases,
    # mentions and profile entries it had
    #
    # @param name [String, Integer, HTM::Models::Entity] the merged entity's own name, id or record
    # @return [Hash] its summary (see #entity)
    # @raise [NotFoundError] when no merged entity has that name or id
    # @raise [EntityError] when several do, or another entity took its name meanwhile
    #
    # @example
    #   htm.unmerge_entity("A. Chen")
    #
    def unmerge_entity(name)
      restored = Facts.merged!(name).unmerge!
      entities_changed
      Facts.summary(restored)
    end

    # Record another name for an entity
    #
    # @param name [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param alias_text [String] the other name
    # @return [Hash] the entity's summary (see #entity)
    # @raise [ValidationError] for a blank alias
    # @raise [NotFoundError, EntityError] as for #entity, and when the alias is
    #   another entity's name (merge the two instead)
    #
    # @example
    #   htm.alias_entity("Alice Chen", "Dr. Chen")
    #
    def alias_entity(name, alias_text)
      found = HTM::EntityLookup.find!(name)
      found.add_alias(Facts.free_alias!(found, alias_text))
      entities_changed
      Facts.summary(found)
    end

    # Forget an entity: soft-delete every active node that mentions it, with
    # the propositions extracted from those (as HTM#forget does), and every
    # entry of its profile. HTM#restore brings a node back, and its
    # mentions with it; #profile_restore brings a profile entry back. The
    # entity's own row (name and aliases) stays, with nothing active
    # mentioning it.
    #
    # @param name [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @param confirm [Symbol] must be :confirmed
    # @return [Array<Integer>] ids of the nodes soft-deleted
    # @raise [ArgumentError] without confirm: :confirmed
    # @raise [NotFoundError, EntityError] as for #entity
    #
    # @example
    #   ids = htm.forget_entity("Alice Chen", confirm: :confirmed)
    #   ids.each { htm.restore(it) }   # undo
    #
    def forget_entity(name, confirm: nil)
      HTM::Confirmation.new(confirm).require!("forget_entity requires confirm: :confirmed")
      forgotten = Facts.forget(HTM::EntityLookup.find!(name))
      node_ids  = forgotten.named
      @working_memory.remove_all(forgotten.all)
      entities_changed
      HTM.logger.info "Forgot #{node_ids.size} nodes mentioning entity #{name.inspect}"
      node_ids
    end

    # What memory holds about an entity
    #
    # @param name [String, Integer, HTM::Models::Entity] name, alias, id or record
    # @return [Hash] { entity:, counts:, related:, nodes: } (see Facts.report)
    # @raise [NotFoundError, EntityError] as for #entity
    #
    # @example
    #   report = htm.entity_report("Alice Chen")
    #   report[:counts] # => { nodes: 12, deleted_nodes: 1, mentions: 15 }
    #
    def entity_report(name) = Facts.report(entity_named(name))

    private

    # The entity a read is about
    #
    # @raise [NotFoundError, EntityError] see HTM::EntityLookup#entity!
    def entity_named(...)
      update_robot_activity
      HTM::EntityLookup.find!(...)
    end

    # Checks remember's entities:
    #
    # @return [Array<HTM::EntityResolver>] one per entity, each ready to link
    # @raise [ValidationError] unless entities is a list of { name:, type: }
    # @raise [EntityError] for a blank name or a type that is not configured
    def known_entities(entities)
      InputValidator.array!(entities, "entities")
      HTM::Domain::Assignments.keep { entities.map { Facts.resolver(it) } }
    end

    # Enriches remember's node (the host's #enrich, given +enrichment+) with
    # the entities the caller knows it mentions linked first, so enrichment's
    # jobs see them; then passes the links on to propositions that were
    # extracted earlier
    #
    # @param result [Hash] LongTermMemory#add's row
    # @param known [Array<HTM::EntityResolver>] see #known_entities
    def enrich_knowing(result, known, **enrichment)
      work = -> { enrich(result, **enrichment) }
      known.empty? ? work.call : linking_known(result[:node_id], known, &work)
    end

    # Links the known entities to node +node_id+, runs the block, then
    # passes the links on to the node's propositions
    def linking_known(node_id, known)
      node = HTM::EntityResolver.node_for(node_id)
      HTM::Domain::Assignments.keep { known.each { it.link_to(node) } }
      yield
      HTM::EntityPropagation.to_propositions(node)
      @long_term_memory.clear_cache!
    end

    # After a change to entities or mentions: cached searches may be stale
    def entities_changed
      @long_term_memory.clear_cache!
      update_robot_activity
    end

    # Entities as plain data
    module Facts
      # The entities mentioned on the nodes that mention a family, with the
      # number of such nodes; every entity counts as its canonical entity
      RELATED_SQL = <<~SQL
        WITH RECURSIVE roots(id, root_id) AS (
          SELECT id, id FROM entities WHERE merged_into_id IS NULL AND deleted_at IS NULL AND IN_NAMESPACE(entities)
          UNION ALL
          SELECT e.id, r.root_id FROM entities e JOIN roots r ON e.merged_into_id = r.id WHERE e.deleted_at IS NULL
        )
        SELECT e.id, e.name, e.entity_type AS type, COUNT(DISTINCT n.id) AS weight
        FROM node_entities mine
        JOIN nodes n ON n.id = mine.node_id AND n.deleted_at IS NULL AND IN_NAMESPACE(n)
        JOIN node_entities other ON other.node_id = n.id
        JOIN roots r ON r.id = other.entity_id
        JOIN entities e ON e.id = r.root_id
        WHERE mine.entity_id IN :family AND r.root_id <> :id
        GROUP BY e.id, e.name, e.entity_type
        ORDER BY weight DESC, e.name, e.id
        LIMIT :limit
      SQL

      # The names and aliases of everything merged into the entities bound
      # to it, and those entities' own aliases, by entity
      OTHER_NAMES_SQL = <<~SQL
        WITH RECURSIVE family(id, root_id) AS (
          SELECT id, id FROM entities WHERE id IN ? AND IN_NAMESPACE(entities)
          UNION ALL
          SELECT e.id, f.root_id FROM entities e JOIN family f ON e.merged_into_id = f.id WHERE e.deleted_at IS NULL
        )
        SELECT f.root_id, e.name FROM family f JOIN entities e ON e.id = f.id WHERE f.id <> f.root_id
        UNION
        SELECT f.root_id, a.alias FROM family f JOIN entity_aliases a ON a.entity_id = f.id
      SQL

      # The Facts method that finds what HTM#entities lists, by its unmentioned: flag
      LISTS = { false => :most_mentioned, true => :unmentioned }.freeze

      class << self
        # @param entity [HTM::Models::Entity]
        # @return [Hash] { id:, name:, type: }
        def brief(entity) = { id: entity.id, name: entity.name, type: entity.entity_type }

        # One of remember's entities, checked
        #
        # @param known [Hash] { name:, type: } (String or Symbol keys), optionally with
        #   surface_text: how the content writes the entity
        # @return [HTM::EntityResolver] ready to link
        # @raise [HTM::ValidationError] unless known is a Hash with a name and a type
        # @raise [HTM::EntityError] for a blank name or a type that is not configured
        def resolver(known)
          HTM::EntityResolver.new(**Hash(known).transform_keys(&:to_sym).slice(:name, :type, :surface_text))
        rescue ArgumentError, TypeError
          raise HTM::ValidationError, "an entity must be a { name:, type: } Hash (got #{known.inspect})"
        end

        # Links an entity to a node and to the node's propositions that name it
        #
        # @param node_id [Integer]
        # @param reference [Hash] name:, type: (see HTM::EntityResolver)
        # @return [Hash] the entity as { id:, name:, type: }
        # @raise [HTM::NotFoundError] when there is no such node
        # @raise [HTM::EntityError] for a blank name or a type that is not configured
        def link(node_id, **reference)
          node    = HTM::EntityResolver.node_for(node_id)
          mention = HTM::EntityResolver.link(node, **reference)
          HTM::EntityPropagation.to_propositions(node)
          brief(mention.entity.canonical)
        end

        # Canonical entities active nodes mention, most mentioned first (HTM::Models::Entity.most_mentioned)
        #
        # @return [Array<HTM::Models::Entity>]
        def most_mentioned(type: nil, limit: 20) = HTM::Models::Entity.most_mentioned(type:, limit:)

        # Canonical entities no active node mentions, by name, carrying the
        # zero counts a summary reads so it costs no further query
        #
        # @param type [String, Symbol, Array, nil] only entities of these types
        # @param limit [Integer]
        # @return [Array<HTM::Models::Entity>]
        def unmentioned(type: nil, limit: 20)
          model = HTM::Models::Entity
          never = Sequel.cast(nil, :timestamptz)
          found = model.unmentioned
          found = found.of_type(type) if type
          found.select_append(Sequel.as(0, :mention_count), never.as(:first_seen_at), never.as(:last_seen_at))
               .order(Sequel.function(:lower, model::NAME), model::ID).limit(limit.to_i).all
        end

        # Soft-deletes an entity that nothing mentions, nothing is merged into
        # and that has no profile
        #
        # @param entity [HTM::Models::Entity] a canonical entity
        # @return [Hash] its summary (see .summary) as it was
        # @raise [HTM::EntityError] when active nodes mention it, entities are merged into it
        #   or its profile has entries
        def delete(entity)
          was = summary(entity)
          in_use = use_of(entity, was[:mention_count])
          raise HTM::EntityError, "Entity #{entity.name.inspect} (#{entity.entity_type}, ##{entity.id}) #{in_use}" if in_use

          entity.soft_delete!
          was
        end

        # @param entity [HTM::Models::Entity] a canonical entity
        # @param mentions [Integer] active nodes mentioning it
        # @return [String, nil] why the entity cannot be deleted and what to do first; nil when it can
        def use_of(entity, mentions)
          if mentions.positive?
            return "is mentioned by #{counted(mentions, 'active node')}; " \
                   'forget its memories (forget_entity) or unlink it (remove_entity) first'
          end

          merged = HTM::Models::Entity.merged.where(merged_into_id: entity.id).select_order_map(:id)
          return profile_use(entity) if merged.empty?

          "stands for #{counted(merged.size, 'merged entity')} (#{merged.map { "##{it}" }.join(', ')}); " \
            "unmerge #{merged.one? ? 'it' : 'them'} first"
        end

        # @param entity [HTM::Models::Entity] a canonical entity
        # @return [String, nil] that the entity has a profile and what to do first; nil when it has none
        def profile_use(entity)
          entries = HTM::Models::ProfileEntry.for_entities(entity).select_order_map(:id)
          return if entries.empty?

          "has a profile of #{counted(entries.size, 'entry')} (#{entries.map { "##{it}" }.join(', ')}); " \
            "remove #{entries.one? ? 'it' : 'them'} (profile_remove) first"
        end

        # @return [String] "1 active node", "2 active nodes", "2 merged entities"
        def counted(count, noun) = "#{count} #{count == 1 ? noun : noun.sub(/y\z/, 'ie').concat('s')}"

        # Soft-deletes every active node mentioning an entity and every entry
        # of its profile, in one transaction
        #
        # @param entity [HTM::Models::Entity] a canonical entity
        # @return [HTM::Forgetting::Forgotten] the ids of the nodes, and of
        #   the propositions that went with them
        def forget(entity)
          HTM.db.transaction do
            forgotten = HTM::Forgetting.soft(entity.nodes.all.map(&:id))
            HTM::Profile::Writer.clear(entity)
            forgotten
          end
        end

        # @param entity [HTM::Models::Entity] a canonical entity
        # @param aliases [Array<String>] its other names (looked up when not given)
        # @return [Hash] { id:, name:, type:, description:, aliases:, mention_count:, first_seen_at:, last_seen_at: }
        #   with Time (or nil) for the two dates
        def summary(entity, aliases = other_names([entity]).fetch(entity.id, []))
          { **brief(entity), description: entity.description, aliases:, mention_count: entity.mention_count,
            first_seen_at: entity.first_seen_at, last_seen_at: entity.last_seen_at }
        end

        # @param entities [Array<HTM::Models::Entity>] canonical entities
        # @return [Array<Hash>] their summaries, the aliases read in one query
        def summaries(entities)
          names = other_names(entities)
          entities.map { summary(it, names.fetch(it.id, [])) }
        end

        # Every other name each entity answers to: its aliases, and the names
        # and aliases of what was merged into it
        #
        # @param entities [Array<HTM::Models::Entity>] canonical entities
        # @return [Hash{Integer => Array<String>}] entity id => names, sorted; entities with none are left out
        def other_names(entities)
          return {} if entities.empty?

          own = entities.to_h { [it.id, it.name] }
          HTM::Namespace.fetch(OTHER_NAMES_SQL, own.keys).all.group_by { it[:root_id] }.to_h do |id, rows|
            [id, distinct_names(rows.map { it[:name] }, except: own[id])]
          end
        end

        # @param names [Array<String>]
        # @param except [String] a name to leave out
        # @return [Array<String>] the names once each whatever the case, sorted
        def distinct_names(names, except:) = names.reject { it.casecmp?(except) }.uniq(&:downcase).sort_by(&:downcase)

        # @param entity [HTM::Models::Entity] a canonical entity
        # @param limit [Integer]
        # @return [Array<Hash>] { id:, name:, type:, weight: }, heaviest first
        def related(entity, limit:)
          HTM::Namespace.fetch(RELATED_SQL, family: entity.family_ids, id: entity.id, limit: limit.to_i).all
        end

        # The search filters for a list of an entity's nodes
        #
        # @param timeframe [Object, nil] as HTM#recall takes it, except :auto
        # @param as_of [Time, Date, String, nil]
        # @return [HTM::SearchFilters]
        # @raise [HTM::ValidationError] for an invalid timeframe or as_of
        def node_filters(timeframe: nil, as_of: nil)
          InputValidator.timeframe!(timeframe)
          raise HTM::ValidationError, "timeframe :auto needs a query; give a timeframe" if timeframe == :auto

          HTM::SearchFilters.build(timeframe: HTM::Timeframe.normalize(timeframe), as_of: InputValidator.time!(as_of, 'as_of'))
        end

        # The merged entity a name, id or record names: the entity itself,
        # not the one standing for it
        #
        # @param ref [HTM::Models::Entity, Integer, String]
        # @return [HTM::Models::Entity]
        # @raise [HTM::NotFoundError] when no merged entity matches
        # @raise [HTM::EntityError] when several do
        def merged!(ref)
          found, *others = merged_matches(ref)
          shown = ref.inspect
          raise HTM::NotFoundError, "No merged entity: #{shown}" unless found
          raise HTM::EntityError, "#{shown} names #{others.size + 1} merged entities; name one by its id" if others.any?

          found
        end

        # @return [Array<HTM::Models::Entity>] the merged entities +ref+ names
        def merged_matches(ref)
          merged = HTM::Models::Entity.merged
          case ref
          when HTM::Models::Entity then merged.with_ids([ref.id]).all
          when Integer then merged.with_ids([ref]).all
          else merged.named(ref).all
          end
        end

        # @param entity [HTM::Models::Entity] the entity getting the alias
        # @param text [String] the alias
        # @return [String] the alias, normalized
        # @raise [HTM::ValidationError] for a blank alias
        # @raise [HTM::EntityError] when another entity has it as its name, so it would never resolve to this one
        def free_alias!(entity, text)
          text = HTM::EntityText.normalize_name(text)
          raise HTM::ValidationError, "alias cannot be empty" if text.empty?

          holder = name_holder(entity, text)
          return text unless holder

          raise HTM::EntityError, "#{text.inspect} is the name of entity #{holder.id} (#{holder.entity_type}); merge the two instead"
        end

        # @param entity [HTM::Models::Entity]
        # @param name [String] normalized
        # @return [HTM::Models::Entity, nil] an entity other than +entity+ that +name+ is the name of
        #   (the canonical one, when it was merged)
        def name_holder(entity, name)
          HTM::Models::Entity.standing_for(HTM::Models::Entity.named(name).all).find { it.id != entity.id }
        end

        # What memory holds about an entity
        #
        # @param entity [HTM::Models::Entity] a canonical entity
        # @return [Hash] { entity: (see .summary), counts: { nodes:, deleted_nodes:, mentions: },
        #   related: (see .related), nodes: [(see .node_fact)] } with the active nodes oldest event first;
        #   deleted_nodes counts soft-deleted nodes still stored
        def report(entity)
          nodes    = entity.nodes.order(:occurred_at, HTM::Models::Node::ID).all
          mentions = entity.mentions.select_hash_groups(:node_id, :surface_text)
          {
            entity: summary(entity),
            counts: { nodes: nodes.size, deleted_nodes: deleted_nodes(entity), mentions: mentions.values.sum(&:size) },
            related: related(entity, limit: 10),
            nodes: nodes.map { node_fact(it, mentions.fetch(it.id, [])) }
          }
        end

        # @return [Integer] soft-deleted nodes that mention the entity
        def deleted_nodes(entity)
          HTM::Models::Node.deleted.where(id: HTM::Models::NodeEntity.for_entities(entity).select(:node_id)).count
        end

        # @param node [HTM::Models::Node]
        # @param surface_texts [Array<String>] how the node writes the entity
        # @return [Hash] { id:, content:, mentioned_as:, occurred_at:, occurred_until:, valid_from:,
        #   valid_until:, created_at:, epistemic_status:, confidence: } with Time (or nil) dates
        def node_fact(node, surface_texts)
          { id: node.id, content: node.content, mentioned_as: surface_texts.uniq.sort,
            **node.values.slice(:occurred_at, :occurred_until, :valid_from, :valid_until, :created_at,
                                :epistemic_status, :confidence) }
        end
      end
    end
  end
end
