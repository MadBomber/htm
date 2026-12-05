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

    # The Node with the given id, soft-deleted or not
    #
    # @raise [HTM::NotFoundError] when there is no such node
    def find_node!(id)
      HTM::Models::Node.with_deleted.eager(:tags).first(id:) or raise HTM::NotFoundError, "Node #{id} not found"
    end

    # A node as id/content/tags/occurred_at/created_at; content_limit truncates content
    def node_summary(node, content_limit: nil)
      content = node.content
      {
        id:          node.id,
        content:     content_limit ? content[0..content_limit] : content,
        tags:        node.tags.map(&:name),
        occurred_at: node.occurred_at&.iso8601,
        created_at:  node.created_at.iso8601
      }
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

    # Converts a timeframe argument to what HTM#recall accepts: "auto"
    # extracts it from the query, "start..end" is an ISO8601 range, an
    # ISO8601 date or time means since then, anything else is natural
    # language ("today", "last week", "few days ago", ...)
    #
    # @raise [ArgumentError] for an unparseable ISO8601 value
    def timeframe_input(text)
      text = text.to_s.strip
      return if text.empty?
      return :auto if text.casecmp?('auto')
      return iso_range(text) if text.include?('..')
      return Time.parse(text)..Time.now if text.match?(/\A\d{4}-\d{2}-\d{2}/)

      text
    end

    def iso_range(text)
      first, last = text.split('..', 2)
      Time.parse(first)..Time.parse(last)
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
    # or recorded), as_of: (ISO8601 or natural language), include_history:,
    # status: (epistemic statuses) and min_confidence:
    def recall_options(limit:, strategy:, **filters)
      {
        limit:, strategy: strategy.to_s.to_sym, raw: true,
        timeframe: timeframe_input(filters[:timeframe]), metadata: filters.fetch(:metadata, nil) || {},
        query_tags: filters.fetch(:query_tags, nil) || [], with_relevance: filters[:with_relevance] == true,
        time_axis: filters.fetch(:time_axis, nil) || :event, as_of: filters[:as_of],
        include_history: filters[:include_history] == true, status: filters[:status],
        min_confidence: filters[:min_confidence]
      }
    end

    # Raw recall rows as result entries with tags, metadata and how each is
    # known (epistemic_status, confidence, evidence); rows whose node is gone
    # are dropped. Earlier states from include_history keep their status and
    # history note.
    def recall_entries(rows)
      nodes = HTM::Models::Node.with_deleted.where(id: rows.map { it['id'] }).eager(:tags).all.to_h { [it.id, it] }
      rows.filter_map do |row|
        node = nodes[row['id']]
        recall_entry(row, node) if node
      end
    end

    # One recall result: +node+'s columns with +row+'s content, scores and history note
    def recall_entry(row, node)
      {
        id:               node.id,
        content:          row['content'],
        tags:             tag_names(node),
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
        conflicts:        row['conflicts'] || []
      }.compact
    end

    def recall_score(row) = row.values_at(*SCORE_KEYS).compact.first&.to_f&.round(4)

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
        relationships: { total: HTM::Models::NodeRelationship.count }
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
      HTM::Models::Node.deleted.eager(:tags).order(Sequel.desc(:deleted_at)).limit(limit).all
                       .map { { **node_summary(it, content_limit: 200), deleted_at: it.deleted_at&.iso8601 } }
    end

    # Nodes linked to +node_id+ in the relationship graph, strongest first
    def related_entries(node_id, limit:, min_weight:)
      edges = HTM::Models::NodeRelationship.neighbors_of(node_id).above_weight(min_weight).limit(limit).all
      nodes = HTM::Models::Node.where(id: edges.map(&:target_id)).eager(:tags).all.to_h { [it.id, it] }
      edges.filter_map do |edge|
        node = nodes[edge.target_id] or next
        { **node_summary(node, content_limit: 200), weight: edge.weight.to_f.round(4),
          rel_type: edge.rel_type, origin: edge.origin }
      end
    end

    # A robot's working memory entries, most recently remembered first
    def working_memory_entries(robot)
      robot.robot_nodes_dataset.in_working_memory.eager(node: :tags)
           .order(Sequel.desc(:last_remembered_at)).all
           .filter_map { working_memory_entry(it) }
    end

    def working_memory_entry(robot_node)
      node = robot_node.node or return
      {
        id:                 node.id,
        content:            node.content,
        tags:               tag_names(node),
        remember_count:     robot_node.remember_count,
        last_remembered_at: robot_node.last_remembered_at&.iso8601,
        created_at:         node.created_at.iso8601
      }
    end
  end
end
