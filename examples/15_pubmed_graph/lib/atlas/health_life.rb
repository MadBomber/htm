# frozen_string_literal: true

module Atlas
  module Health
    # What happened to the memory: when it was filled, what was asked of it,
    # and what comes back. Reads only.
    module Life
      # Pauses longer than this are cut out of the timeline
      PAUSE = 45 * 60
      BIN   = 5 * 60

      # Kinds in the order the page draws them, and where their times are
      LANES = {
        article: ['Articles', "SELECT created_at AS at FROM nodes WHERE namespace = :default AND epistemic_status = 'asserted'"],
        proposition: ['Propositions', "SELECT created_at AS at FROM nodes WHERE namespace = :default AND epistemic_status = 'extracted'"],
        entity: ['Entities', 'SELECT created_at AS at FROM entities WHERE namespace = :default'],
        tag: ['Tags', 'SELECT created_at AS at FROM tags WHERE namespace = :default AND vocabulary_term_id IS NULL'],
        mesh: ['MeSH terms', 'SELECT created_at AS at FROM tags WHERE namespace = :default AND vocabulary_term_id IS NOT NULL'],
        note: ['Robot notes', 'SELECT created_at AS at FROM nodes WHERE namespace = :atlas'],
        recall: ['Recalls', 'SELECT created_at AS at FROM recall_logs WHERE namespace = :default']
      }.freeze

      module_function

      # @return [Hash] stretches: [{ from:, until: }], lanes: [{ kind:, name:, total:, bins: [{ at:, count: }] }]
      def timeline(db = HTM.db)
        lanes = LANES.map do |kind, (name, sql)|
          rows = db.fetch("SELECT floor(extract(epoch FROM at) / #{BIN})::bigint * #{BIN} AS at, count(*) AS count FROM (#{sql}) t GROUP BY 1 ORDER BY 1",
                          default: HTM.config.namespace, atlas: NAMESPACE).all
          { kind: kind.to_s, name:, total: rows.sum { it[:count] }, bins: rows.map { it.slice(:at, :count) } }
        end
        lanes.reject! { it[:total].zero? }
        { bin: BIN, stretches: stretches(lanes.flat_map { |lane| lane[:bins].map { it[:at] } }), lanes: }
      end

      # The times something happened, without the pauses
      #
      # @param times [Array<Integer>] starts of bins, in seconds
      # @return [Array<Hash>] { from:, until: }
      def stretches(times, pause: PAUSE, bin: BIN)
        times.uniq.sort.slice_when { |before, after| after - before > pause }.map { { from: it.first, until: it.last + bin } }
      end

      # The recall log
      #
      # @param dataset [Dataset]
      # @return [Hash] recalls: newest first, returned: the memories that came back most, total:
      def recalls(dataset, limit: 40)
        recent = HTM::RecallLog.recent(limit: 1000)
        counts = recent.flat_map { it[:node_ids].uniq }.tally
        { total: recent.size, recalls: recent.first(limit).map { recall(it, dataset) },
          strategies: recent.map { it[:strategy] }.tally, robots: recent.map { it[:robot] }.tally,
          returned: counts.max_by(8) { |id, count| [count, -id] }.filter_map { |id, count| memory(dataset, id)&.merge(count:) } }
      end

      def recall(entry, dataset)
        found = entry[:node_ids].filter_map { memory(dataset, it) }
        { id: entry[:id], query: entry[:query], strategy: entry[:strategy], robot: entry[:robot], at: entry[:created_at].iso8601, count: entry[:result_count],
          found: found.first(3), articles: found.map { it[:article_id] }.uniq }
      end

      # @return [Hash, nil] nil for a memory the page does not know, such as a note
      def memory(dataset, id)
        article = dataset.article_of(id) or return
        own     = dataset.proposition(id)
        { kind: own ? 'proposition' : 'article', id:, name: own ? own.text : article.title, article_id: article.id }
      end

      # How often memories were asked for
      #
      # @return [Hash] groups: [{ name:, count: }], most: [Hash], coldest_at:
      def heat(dataset, db = HTM.db)
        nodes  = db[:nodes].where(deleted_at: nil, namespace: HTM.config.namespace)
        counts = nodes.group_and_count(:access_count).to_hash(:access_count, :count)
        most   = nodes.where { access_count > 0 }.reverse(:access_count, :last_accessed).limit(8).select_map(%i[id access_count last_accessed])
        { groups: [['never', 0..0], ['once', 1..1], ['two or more times', 2..]].map { |name, range| { name:, count: counts.sum { |n, c| range.cover?(n) ? c : 0 } } },
          most: most.filter_map { |id, count, at| memory(dataset, id)&.merge(count:, at: at.iso8601) },
          cold_after_days: HTM::Robots.settings.dig(:archivist, :cold_after_days).to_i }
      end
    end
  end
end
