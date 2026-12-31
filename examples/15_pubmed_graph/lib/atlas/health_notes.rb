# frozen_string_literal: true

module Atlas
  module Health
    # What the robots wrote down: the memories in the Atlas's own namespace
    module Notes
      # Where a note's metadata may name what it rests on. Links between
      # memories stay within a namespace, and the articles are in another.
      EVIDENCE = %w[memory_ids evidence article_ids].freeze

      module_function

      # @param dataset [Dataset]
      # @return [Array<Hash>] newest first, forgotten ones included
      def all(dataset, db = HTM.db)
        rows  = db[:nodes].where(namespace: NAMESPACE).reverse(:created_at).limit(200)
                          .select(:id, :content, :metadata, :epistemic_status, :confidence, :created_at, :deleted_at).all
        links = db[:node_links].where(from_node_id: rows.map { it[:id] }, kind: 'derived_from').select_map(%i[from_node_id to_node_id])
                               .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
        rows.map { note(it, links.fetch(it[:id], []), dataset) }
      end

      # @param row [Hash] of nodes
      # @param linked [Array<Integer>] memories it is linked to as evidence
      # @return [Hash]
      def note(row, linked, dataset)
        meta     = row[:metadata].to_h
        evidence = (linked + named(meta)).uniq.filter_map { Life.memory(dataset, it) }.uniq { it[:id] }
        { id: row[:id], text: row[:content].delete_prefix(meta['question'].to_s).strip, question: meta['question'], why: meta['reasoning'], page: meta['page'], status: HTM::Epistemics::WORDS.fetch(row[:epistemic_status]), confidence: row[:confidence]&.round(2),
          at: row[:created_at].iso8601, forgotten: !row[:deleted_at].nil?, evidence: }
      end

      # @return [Array<Integer>] ids of memories the metadata names
      def named(meta) = meta.values_at(*EVIDENCE).flat_map { Array(it) }.filter_map { Integer(it, exception: false) }

      # A soft delete; .restore undoes it
      #
      # @raise [HTM::NotFoundError] when it is no note of the Atlas's
      def forget(id)  = own { it.forget(id) }
      def restore(id) = own { it.restore(id) }

      def own(&) = Memory.with(namespace: NAMESPACE, &)
    end
  end
end
