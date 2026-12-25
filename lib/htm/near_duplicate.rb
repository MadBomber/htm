# frozen_string_literal: true

require_relative 'node_merge'
require_relative 'entity_agreement'
require_relative 'entity_propagation'
require_relative 'enrichment_stamp'

class HTM
  # Write-time merge of near-duplicate memories, without an LLM.
  #
  # When a node's embedding is stored (GenerateEmbeddingJob), its nearest
  # neighbors at or below dedup.max_distance (cosine) are looked at, nearest
  # first; the first one that passes the checks is merged with it through
  # HTM::NodeMerge.fold, the code the consolidator's merge uses. The richer
  # text survives (Wording.richer_first), the other is soft-deleted and
  # linked merged_into it, and the survivor's restated_count takes the
  # other's. Off unless dedup.enabled.
  #
  # It is conservative; whatever it leaves alone the consolidator team can
  # still judge with an LLM. A pair is merged only when
  #
  # - neither is a file chunk or a proposition of one (file re-sync owns those),
  # - both are propositions or neither is, and they are not propositions of
  #   one source (so a proposition never meets its own source, nor the node
  #   its source was merged into),
  # - both are known the same direct way (asserted or extracted) and
  #   neither has a closed validity (valid_until),
  # - their entities do not disagree (HTM::EntityAgreement); with entity
  #   extraction on, both must have had their entities examined first, and
  #   the check runs again when the entities job finishes (.after_entities),
  # - their texts do not differ in numbers, negation or weekday and month
  #   names (Wording.conflict?).
  #
  # The search and the merge run in one transaction under the merge lock
  # (HTM::NodeMerge.lock), and the nodes are read after the lock is taken:
  # two embedding jobs for near-identical nodes give one merge, because the
  # second finds its node already folded, or its neighbor gone.
  #
  # @example
  #   HTM::NearDuplicate.merge(node.id)  # => { kept: 12, dropped: 15, distance: 0.031 } or nil
  #
  module NearDuplicate
    # What the merged_into links of these merges name as their process
    PROCESS = 'dedup'

    # Neighbors within dedup.max_distance examined for one node
    CANDIDATES = 5

    # The lexical side of the merge: which of two texts is richer, and
    # whether they differ where an embedding hardly notices
    module Wording
      NUMBER    = /\d+(?:[.,:]\d+)*/
      WORD      = /[\p{L}\p{N}]+(?:['’]\p{L}+)?/
      NEGATIONS = %w[not no never none neither nor without cannot].freeze
      CALENDAR  = %w[monday tuesday wednesday thursday friday saturday sunday
                     january february march april may june july august september october november december].freeze

      module_function

      # @param text [String]
      # @return [Array<String>] the distinct words of +text+, lower case
      def distinct_words(text) = text.to_s.downcase.scan(WORD).uniq

      # How much +text+ says, for comparing two texts: more distinct words
      # first, then more characters
      #
      # @param text [String]
      # @return [Array(Integer, Integer)]
      def richness(text) = [distinct_words(text).size, text.to_s.strip.length]

      # The nodes, the one to keep first: the richer text (see .richness),
      # then the older node (created_at, then id)
      #
      # @param nodes [Array<#content, #created_at, #id>]
      # @return [Array] the same nodes, survivor first
      def richer_first(nodes)
        nodes.sort_by { [richness(it.content).map(&:-@), it.created_at.to_f, it.id] }
      end

      # The parts of +text+ two near-identical sentences may differ in while
      # saying different things: numbers, negations and weekday or month names
      #
      # @param text [String]
      # @return [Array<String>] sorted, distinct
      def critical_terms(text)
        lower = text.to_s.downcase
        words = lower.scan(WORD)
        negated = words.select { NEGATIONS.include?(it) || it.end_with?("n't", 'n’t') }.map { 'not' }
        (lower.scan(NUMBER) + negated + (words & CALENDAR)).uniq.sort
      end

      # Whether the texts differ in their critical terms ("PostgreSQL 16"
      # and "PostgreSQL 17", "on Tuesday" and "on Thursday", "is" and "is not")
      #
      # @param text [String]
      # @param other [String]
      # @return [Boolean]
      def conflict?(text, other) = critical_terms(text) != critical_terms(other)
    end

    module_function

    # Merges node +node_id+ with its nearest near-duplicate, if it has one
    #
    # @param node_id [Integer]
    # @param config [HTM::Config]
    # @return [Hash, nil] { kept:, dropped:, distance: }; nil when the
    #   feature is off, the node is not eligible or nothing passed the checks
    #
    def merge(node_id, config: HTM.config)
      return unless config.dedup_enabled

      HTM.db.transaction do
        HTM::NodeMerge.lock
        node = HTM::Models::Node.first(id: node_id.to_i) or next
        match = match_for(node, config:) or next
        fold_pair(node, match[:node], match[:distance])
      end
    end

    # .merge for a background job: a failure is logged, never raised, so a
    # node that could not be merged still gets the rest of its enrichment
    #
    # @param node_id [Integer]
    # @return [Hash, nil] as .merge; nil after a failure
    #
    def merge_safely(node_id, **)
      merge(node_id, **)
    rescue StandardError => e
      HTM.logger.error "NearDuplicate: merge failed for node #{node_id}: #{e.class}: #{e.message}"
      nil
    end

    # Tries the merge again for a source node and its propositions once the
    # source's entities are known. With entity extraction on, the merge at
    # embedding time waits for them (see .entities_settled?); this is where
    # it happens instead. Does nothing with extraction or dedup off.
    #
    # @param source [HTM::Models::Node] a node whose entities were just examined, or whose
    #   propositions were just stored
    # @param config [HTM::Config]
    # @return [Array<Hash>] the merges made (see .merge)
    #
    def after_entities(source, config: HTM.config)
      return [] unless config.dedup_enabled && config.extract_entities

      source_id = source.id
      ids = [source_id, *HTM::Models::NodeLink.proposition_ids.where(to_node_id: source_id).select_map(:from_node_id)]
      ids.filter_map { merge_safely(it, config:) }
    end

    # The nearest neighbor +node+ may be merged with
    #
    # @param node [HTM::Models::Node]
    # @param config [HTM::Config]
    # @return [Hash, nil] { node:, distance: }
    #
    def match_for(node, config: HTM.config)
      rows = neighbors(node.id, max_distance: config.dedup_max_distance)
      return if rows.empty?

      others = HTM::Models::Node.with_ids(rows.map { it[:id] }).all.to_h { [it.id, it] }
      rows.each do |row|
        other = others[row[:id]] or next
        return { node: other, distance: row[:distance].to_f } unless refusal(node, other, config:)
      end
      nil
    end

    # Why two nodes close enough to merge are left alone
    #
    # @param node [HTM::Models::Node]
    # @param other [HTM::Models::Node]
    # @param config [HTM::Config]
    # @return [Symbol, nil] :entities_pending, :entities_disagree, :wording; nil when they may merge
    #
    def refusal(node, other, config: HTM.config)
      return :wording if Wording.conflict?(node.content, other.content)
      return :entities_pending if config.extract_entities && ![node, other].all? { entities_settled?(it) }
      return :entities_disagree if HTM::EntityAgreement.nodes_disagree?(node.id, other.id)

      nil
    end

    # Whether +node+'s entity mentions are final, so EntityAgreement can
    # judge it: a plain node once the entities job has examined it, a
    # proposition once every source of it has been (it then takes the
    # entities it names from them, which needs no LLM call).
    #
    # @param node [HTM::Models::Node]
    # @return [Boolean]
    #
    def entities_settled?(node)
      node_id = node.id
      sources = HTM::Models::NodeLink.proposition_ids.where(from_node_id: node_id).select_map(:to_node_id)
      examined = sources.empty? ? [node_id] : sources
      return false unless examined?(examined)

      HTM::EntityPropagation.inherit(node) if sources.any?
      true
    end

    # @param node_ids [Array<Integer>] nodes, soft-deleted ones included
    # @return [Boolean] true when the entities job has stamped every one
    #
    def examined?(node_ids)
      stamp = HTM::EnrichmentStamp.stamped(HTM::Jobs::GenerateEntitiesJob::STAMP)
      HTM.db[:nodes].where(id: node_ids).where(stamp).count == node_ids.uniq.size
    end

    # Folds the poorer of two nodes into the richer one
    #
    # @param node [HTM::Models::Node]
    # @param other [HTM::Models::Node]
    # @param distance [Float] their cosine distance, recorded in the link's reason
    # @return [Hash] { kept:, dropped:, distance: }
    #
    def fold_pair(node, other, distance)
      keep, drop = Wording.richer_first([node, other])
      kept = keep.id
      dropped = drop.id
      rounded = distance.round(4)
      HTM::NodeMerge.fold(keep, [drop], process: PROCESS, reason: "near-duplicate at cosine distance #{rounded}")
      HTM.logger.info "NearDuplicate: merged node #{dropped} into #{kept} (distance #{rounded})"
      { kept:, dropped:, distance: }
    end

    # The nodes node +node_id+ may be merged with, nearest first
    #
    # Both the node and its neighbors must be eligible (see .eligible_sql),
    # of one kind (.same_kind_sql) and not propositions of one source.
    #
    # @param node_id [Integer]
    # @param max_distance [Float] cosine distance
    # @param limit [Integer] most neighbors returned
    # @return [Array<Hash>] :id and :distance of each; [] when the node is not eligible
    #
    def neighbors(node_id, max_distance:, limit: CANDIDATES)
      HTM::Namespace.fetch(<<~SQL, limit.to_i, node_id.to_i, max_distance.to_f).all
        SELECT nb.id, nb.distance
        FROM nodes n
        JOIN LATERAL (
          SELECT m.id, (n.embedding <=> m.embedding) AS distance
          FROM nodes m
          WHERE m.id <> n.id
            AND #{eligible_sql('m')}
            AND #{same_kind_sql('n', 'm')}
            AND #{HTM::Models::NodeLink.unrelated_by_derivation_sql('n.id', 'm.id')}
          ORDER BY n.embedding <=> m.embedding
          LIMIT ?
        ) nb ON true
        WHERE n.id = ?
          AND #{eligible_sql('n')}
          AND nb.distance <= ?
        ORDER BY nb.distance, nb.id
      SQL
    end

    # SQL condition: the node aliased +table+ may take part in a write-time
    # merge: active, embedded, directly known, with no closed validity, and
    # neither a file chunk nor a proposition of one
    #
    # @param table [String] alias of nodes
    # @return [String]
    #
    def eligible_sql(table)
      <<~SQL.chomp
        IN_NAMESPACE(#{table}) AND #{table}.deleted_at IS NULL
        AND #{table}.embedding IS NOT NULL
        AND #{table}.source_id IS NULL
        AND #{table}.valid_until IS NULL
        AND #{table}.epistemic_status IN ('asserted', 'extracted')
        AND NOT EXISTS (
          SELECT 1 FROM node_links fl
          JOIN nodes chunk ON chunk.id = fl.to_node_id
          WHERE fl.kind = 'derived_from' AND fl.from_node_id = #{table}.id AND chunk.source_id IS NOT NULL
        )
      SQL
    end

    # SQL condition: the nodes aliased +first+ and +second+ are known the
    # same way, have embeddings of one dimension, and are both propositions
    # (stored by the propositions job) or both not
    #
    # @param first [String] alias of nodes
    # @param second [String] alias of nodes
    # @return [String]
    #
    def same_kind_sql(first, second)
      proposition = lambda do |table|
        "EXISTS (SELECT 1 FROM node_links pl WHERE pl.kind = 'derived_from' " \
          "AND pl.process = 'proposition_job' AND pl.from_node_id = #{table}.id)"
      end
      <<~SQL.chomp
        #{second}.epistemic_status = #{first}.epistemic_status
        AND #{second}.embedding_dimension = #{first}.embedding_dimension
        AND #{proposition.call(second)} = #{proposition.call(first)}
      SQL
    end
  end
end
