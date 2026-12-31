# frozen_string_literal: true

require 'time'

class HTM
  # Plain-Hash views of memory (nodes, recall results, statistics) and the
  # conversion of user-supplied search arguments, shared by the MCP tools
  # and the htm command line so both report the same shapes.
  #
  # Every method is a module function: call it as HTM::NodeView.node_detail(node)
  # or include the module to get them as private instance methods.
  module NodeView
    # Score columns of a recall row, by strategy: hybrid, vector, fulltext
    SCORE_KEYS = %w[rrf_score similarity rank].freeze

    module_function

    # Names of a node's tags
    def tag_names(node) = node.tags.map(&:name)

    # A node's metadata as a plain Hash
    def metadata_of(node) = node.metadata.to_h

    # The Node (tags loaded) with the given id, or nil
    def node_with_tags(id) = HTM::Models::Node.eager(:tags).first(id:)

    # The active nodes with the given ids, their tags loaded in one query, in the order of the ids
    #
    # @param ids [Array<Integer>]
    # @return [Array<HTM::Models::Node>]
    def nodes_with_tags(ids)
      nodes = HTM::Models::Node.where(id: ids).eager(:tags).all.to_h { [it.id, it] }
      nodes.values_at(*ids).compact
    end

    # The Node with the given id, soft-deleted or not
    #
    # @raise [HTM::NotFoundError] when there is no such node
    def find_node!(id)
      HTM::Models::Node.with_deleted.eager(:tags).first(id:) or raise HTM::NotFoundError, "Node #{id} not found"
    end

    # A node as id/content/tags/entities/occurred_at/created_at; content_limit
    # truncates content. Reading the entities costs a query: for a list of
    # nodes use node_summaries.
    def node_summary(node, content_limit: nil) = node_summary_with(node, entities_of(node.id), content_limit:)

    # node_summary for a list of nodes, their entities read in one query
    def node_summaries(nodes, content_limit: nil)
      entities = entities_by_node(nodes.map(&:id))
      nodes.map { node_summary_with(it, entities[it.id], content_limit:) }
    end

    # node_summary with the node's entities ([{ id:, name:, type: }]) given
    def node_summary_with(node, entities, content_limit: nil)
      content = node.content
      {
        id:          node.id,
        content:     content_limit ? content[0..content_limit] : content,
        tags:        node.tags.map(&:name),
        entities:,
        occurred_at: node.occurred_at&.iso8601,
        created_at:  node.created_at.iso8601
      }
    end

    # The entities each node mentions, as [{ id:, name:, type: }] by name:
    # the canonical entity for every mention, whatever name the node uses
    #
    # @param node_ids [Array<Integer>]
    # @return [Hash{Integer => Array<Hash>}] node id => entities; [] for a node without any
    def entities_by_node(node_ids)
      found = HTM::EntityLookup.by_node(node_ids)
      found.default = [].freeze
      found
    end

    # The entities node +id+ mentions, as [{ id:, name:, type: }]
    def entities_of(id) = entities_by_node([id])[id]

    # An entity as every command and tool echoes the one it is about
    #
    # @param entity [HTM::Models::Entity]
    # @return [Hash] { id:, name:, type: }
    def entity_brief(entity) = HTM::EntityMemory::Facts.brief(entity)

    # @return [Array<String>] the entity types a caller may name when reading: the configured
    #   ones, then any other type a stored entity has
    def known_entity_types = (HTM.config.entity_types + HTM::Models::Entity.distinct.select_order_map(:entity_type)).uniq

    # Checks an entity type a caller filters or looks up by
    #
    # @param type [String, Symbol, Array, nil] one type, several in an Array or separated by commas
    # @return [String, Symbol, Array, nil] +type+
    # @raise [HTM::EntityError] listing the known types, for one that is neither configured nor stored
    def entity_type!(type)
      unlisted_entity_type!(entity_type_names(type), known_entity_types, 'known types') if type
      type
    end

    # Checks the type of an entity a caller creates
    #
    # @param type [String, Symbol]
    # @param types [Array<String>] the configured types
    # @return [String, Symbol] +type+
    # @raise [HTM::EntityError] listing the configured types, unless it is one of them
    def configured_entity_type!(type, types = HTM.config.entity_types)
      unlisted_entity_type!([type.to_s.strip], types, 'configured types', ' (entity.types and entity.custom_types)')
      type
    end

    # @param names [Array<String>] entity types a caller named
    # @param types [Array<String>] the types allowed, +list+ saying which those are
    # @raise [HTM::EntityError] naming the first of +names+ that is not among +types+
    def unlisted_entity_type!(names, types, list, hint = '')
      unknown = names.find { !types.include?(HTM::EntityText.normalize_type(it)) } or return

      raise HTM::EntityError, "unknown entity type #{unknown.inspect}; the #{list} are #{types.join(', ')}#{hint}"
    end

    # @return [Array<String>] the types in a type argument: "person,organization" => ["person", "organization"]
    def entity_type_names(type) = Array(type).flat_map { it.to_s.split(',') }.map(&:strip).reject(&:empty?)

    # An entity summary or report entry (HTM#entity, HTM#entities) with its
    # times as ISO8601 strings: { id:, name:, type:, description:, aliases:,
    # mention_count:, first_seen_at:, last_seen_at: }
    def entity_view(entity) = iso_values(entity)

    # HTM#entities' summaries, each as entity_view
    def entities_view(entities) = entities.map { entity_view(it) }

    # HTM#related_entities' rows: [{ id:, name:, type:, weight: }]
    def related_entities_view(related) = related.map { it.slice(:id, :name, :type, :weight) }

    # HTM#entity_report's answer with times as ISO8601 strings:
    # { entity: (entity_view), counts: { nodes:, deleted_nodes:, mentions: },
    #   related: (related_entities_view), nodes: [{ id:, content:, mentioned_as:,
    #   occurred_at:, occurred_until:, valid_from:, valid_until:, created_at:,
    #   epistemic_status:, confidence: }] }
    def entity_report_view(report)
      { entity: entity_view(report[:entity]), counts: report[:counts],
        related: related_entities_view(report[:related]), nodes: report[:nodes].map { iso_values(it) } }
    end

    # When a node's event happened and how long its state held
    def event_time(node)
      {
        occurred_until: node.occurred_until&.iso8601,
        valid_from:     node.valid_from&.iso8601,
        valid_until:    node.valid_until&.iso8601,
        time_source:    node.time_source
      }
    end

    # Everything about a node except its embedding vector
    def node_detail(node)
      {
        **node_summary(node),
        **event_time(node),
        metadata:            metadata_of(node),
        token_count:         node.token_count,
        access_count:        node.access_count,
        restated_count:      node.restated_count,
        updated_at:          node.updated_at&.iso8601,
        last_accessed:       node.last_accessed&.iso8601,
        deleted_at:          node.deleted_at&.iso8601,
        status:              node_status(node),
        **knowledge(node),
        **embedding_state(node.embedding_dimension),
        proposition:         node.proposition?,
        source_id:           node.source_id,
        chunk_position:      node.chunk_position,
        links:               link_entries(node.id)
      }
    end

    # How a node is known: its epistemic status, confidence, the nodes it
    # rests on (evidence) and the nodes it conflicts with
    def knowledge(node)
      id = node.id
      { epistemic_status: node.epistemic_status, confidence: node.confidence,
        evidence: HTM::Epistemics.evidence([id]).fetch(id, []), conflicts: HTM::Epistemics.conflicts([id]).fetch(id, []) }
    end

    # current, superseded, merged, archived or deleted (see HTM::Timeline)
    def node_status(node)
      id   = node.id
      link = node.deleted? ? HTM::Timeline.retirements([id])[id]&.first : nil
      HTM::Timeline.status(node, link)
    end

    # The node_links rows touching node +id+, oldest first
    def link_entries(id)
      HTM::Models::NodeLink.touching([id]).order(:id).all.map do |link|
        { kind: link.kind, from: link.from_node_id, to: link.to_node_id, transition: link.transition,
          reason: link.reason, process: link.process, prior_status: link.prior_status, robot_id: link.robot_id,
          created_at: link.created_at&.iso8601 }.compact
      end
    end

    # HTM#first_mention's answer with times as ISO8601 strings
    def first_mention_view(answer)
      answer.merge(earliest_direct: iso_values(answer[:earliest_direct]),
                   earlier_indirect: answer[:earlier_indirect].map { iso_values(it) },
                   earliest_known: answer[:earliest_known]&.iso8601)
    end

    # HTM#timeline's histories with times as ISO8601 strings
    def timeline_view(histories)
      histories.map { history_view(it) }
    end

    # One history with its entries' times as ISO8601 strings
    def history_view(history) = { node_ids: history[:node_ids], entries: history[:entries].map { iso_values(it) } }

    # +entry+ (a Hash, or nil) with its Time and Date values as ISO8601 strings
    def iso_values(entry) = entry&.transform_values { iso_time(it) }

    # @return [String, Object] a Time or Date as ISO8601, any other value as it is
    def iso_time(value)
      case value
      when Time, Date then value.iso8601
      else value
      end
    end

    def embedding_state(dimension) = { embedding_dimension: dimension, has_embedding: !dimension.nil? }

    # Converts a timeframe argument to what HTM#recall accepts: blank is
    # no filter, "auto" extracts it from the query, and anything else is
    # read by HTM::Timeframe as the Ruby API reads it ("last week", an
    # ISO8601 date for that whole day, "start..end" through the end day)
    #
    # @param text [String, nil]
    # @return [String, Symbol, nil]
    def timeframe_input(text)
      text = text.to_s.strip
      return if text.empty?
      return :auto if text.casecmp?('auto')

      text
    end

    # A timeframe argument for a search without a query, normalized to nil,
    # a Range or an Array of Ranges
    #
    # @raise [ArgumentError] for 'auto', which needs a query
    def normalized_timeframe(text)
      input = timeframe_input(text)
      raise ArgumentError, "timeframe 'auto' needs a query; use recall" if input == :auto

      HTM::Timeframe.normalize(input)
    end

    # A timeframe argument as a single Range spanning every window, or nil
    def timeframe_span(text)
      timeframe = normalized_timeframe(text)
      return timeframe unless timeframe.is_a?(Array)

      timeframe.map(&:begin).min..timeframe.map(&:end).max
    end

    # Keyword options for HTM#recall (raw rows); +filters+ are the optional
    # timeframe:, metadata:, query_tags:, with_relevance:, time_axis: (event
    # or recorded), as_of: and now: (ISO8601 or natural language), include_history:,
    # status: (epistemic statuses), min_confidence:, explain: (true to get each
    # row's 'explain' hash) and the entity filters entity:, entities:,
    # entity_match: and entity_type:, namespace: (a name, a list or :all), session:, and what
    # narrows a recall (see narrowing_options)
    def recall_options(limit:, strategy:, **filters)
      {
        limit:, strategy: strategy.to_s.to_sym, raw: true,
        timeframe: timeframe_input(filters[:timeframe]), metadata: filters.fetch(:metadata, nil) || {},
        query_tags: filters.fetch(:query_tags, nil) || [], with_relevance: filters[:with_relevance] == true,
        time_axis: filters.fetch(:time_axis, nil) || :event, as_of: filters[:as_of],
        include_history: filters[:include_history] == true, status: filters[:status],
        min_confidence: filters[:min_confidence], explain: filters[:explain] == true, rerank: filters[:rerank],
        now: filters[:now], namespace: filters[:namespace], session: filters[:session], **entity_options(filters),
        **narrowing_options(filters)
      }
    end

    # What narrows and pages a recall, among +filters+: tags: and tag_match: (any or all),
    # sources: (the searches a hybrid recall fuses; nil for the configured ones), observe:
    # (false to look without touching working memory, access counts or the recall log),
    # offset: and distinct: (the metadata key that tells documents apart)
    def narrowing_options(filters)
      {
        tags: filters[:tags] || [], tag_match: filters[:tag_match] || :any, sources: filters[:sources],
        observe: filters[:observe] != false, offset: filters[:offset] || 0, distinct: filters[:distinct]
      }
    end

    # The entity filters among +filters+, for HTM#recall: those given, a
    # blank one (nil, "", []) counting as not given
    def entity_options(filters)
      filters.slice(*HTM::SearchFilters::ENTITY_OPTIONS).reject { |_name, value| value.nil? || value.to_s.strip.empty? || value == [] }
    end

    # Raw recall rows as result entries with tags, entities, metadata and how
    # each is known (epistemic_status, confidence, evidence); rows whose node
    # is gone are dropped. Earlier states from include_history keep their
    # status and history note. Rows of a recall that read other namespaces name
    # theirs, and are looked up there.
    def recall_entries(rows)
      named = rows.filter_map { it['namespace'] }.uniq
      HTM::Namespace.reading(named.empty? ? nil : named) { recall_entries_here(rows) }
    end

    def recall_entries_here(rows)
      ids   = rows.map { it['id'] }
      nodes = HTM::Models::Node.with_deleted.where(id: ids).eager(:tags).all.to_h { [it.id, it] }
      entities = entities_by_node(ids)
      rows.filter_map do |row|
        node = nodes[row['id']]
        recall_entry(row, node, entities[node.id]) if node
      end
    end

    # One recall result: +node+'s columns and entities with +row+'s content,
    # scores and history note, and its explain hash (string keys, see
    # HTM::LongTermMemory::SearchExplanation) when the recall was explained
    def recall_entry(row, node, entities)
      {
        id:               node.id,
        content:          row['content'],
        namespace:        row['namespace'],
        tags:             tag_names(node),
        entities:,
        metadata:         metadata_of(node),
        occurred_at:      node.occurred_at&.iso8601,
        occurred_until:   node.occurred_until&.iso8601,
        created_at:       node.created_at.iso8601,
        score:            recall_score(row),
        relevance:        row['relevance']&.to_f&.round(4),
        status:           row['status'],
        history_note:     row['history_note'],
        epistemic_status: node.epistemic_status,
        confidence:       node.confidence,
        evidence:         row['evidence'] || [],
        conflicts:        row['conflicts'] || [],
        explain:          row['explain']
      }.compact
    end

    def recall_score(row) = row.values_at(*SCORE_KEYS).compact.first&.to_f&.round(4)

    # Recall log entries (HTM::RecallLog.recent, .for_node) with their times as
    # ISO8601 strings: { id:, query:, strategy:, filters:, robot_id:, robot:,
    # results: [{ 'id' =>, 'score' => }], node_ids:, result_count:, created_at: },
    # and rank: and score: for the entries of HTM::RecallLog.for_node
    def recall_log_entries(entries) = entries.map { iso_values(it) }

    # Node, tag, robot, file and relationship counts across all of memory
    # (Node's dataset excludes deleted nodes, so its count is the active ones)
    def memory_statistics
      nodes  = HTM::Models::Node
      active = nodes.count
      with_embeddings = nodes.with_embeddings.count
      with_tags       = nodes.with_tags.count
      {
        nodes:         {
          active:,
          deleted:            nodes.deleted.count,
          with_embeddings:,
          without_embeddings: active - with_embeddings,
          with_tags:,
          without_tags:       active - with_tags,
          propositions:       nodes.propositions.count
        },
        tags:          { total: HTM::Models::Tag.count },
        robots:        { total: HTM::Models::Robot.count },
        files:         { total: HTM::Models::FileSource.count, chunks: nodes.exclude(source_id: nil).count },
        relationships: { total: HTM::Models::NodeRelationship.where(source_id: nodes.with_deleted.select(:id)).count }
      }
    end

    # A robot as id/name/node_count/created_at/last_active
    def robot_entry(robot)
      {
        id:          robot.id,
        name:        robot.name,
        node_count:  robot.node_count,
        created_at:  robot.created_at&.iso8601,
        last_active: robot.last_active&.iso8601
      }
    end

    # The robots sharing memory, most recently active first
    def robot_entries(limit:)
      HTM::Models::Robot.order(Sequel.desc(:last_active)).limit(limit).all.map { robot_entry(it) }
    end

    # Soft-deleted nodes, newest deletions first, with truncated content
    def deleted_entries(limit:)
      nodes = HTM::Models::Node.deleted.eager(:tags).order(Sequel.desc(:deleted_at)).limit(limit).all
      nodes.zip(node_summaries(nodes, content_limit: 200)).map { |node, summary| { **summary, deleted_at: node.deleted_at&.iso8601 } }
    end

    # Nodes linked to +node_id+ in the relationship graph, strongest first
    def related_entries(node_id, limit:, min_weight:)
      edges = HTM::Models::NodeRelationship.neighbors_of(node_id).above_weight(min_weight).limit(limit).all
      nodes = HTM::Models::Node.where(id: edges.map(&:target_id)).eager(:tags).all
      summaries = node_summaries(nodes, content_limit: 200).to_h { [it[:id], it] }
      edges.filter_map do |edge|
        summary = summaries[edge.target_id] or next
        { **summary, weight: edge.weight.to_f.round(4), rel_type: edge.rel_type, origin: edge.origin }
      end
    end

    # A robot's working memory entries, most recently remembered first
    def working_memory_entries(robot)
      robot_nodes = robot.robot_nodes_dataset.in_working_memory.eager(node: :tags)
                         .order(Sequel.desc(:last_remembered_at)).all
      entities = entities_by_node(robot_nodes.map(&:node_id))
      robot_nodes.filter_map { working_memory_entry(it, entities[it.node_id]) }
    end

    def working_memory_entry(robot_node, entities)
      node = robot_node.node or return
      {
        id:                 node.id,
        content:            node.content,
        tags:               tag_names(node),
        entities:,
        remember_count:     robot_node.remember_count,
        last_remembered_at: robot_node.last_remembered_at&.iso8601,
        created_at:         node.created_at.iso8601
      }
    end
  end
end
