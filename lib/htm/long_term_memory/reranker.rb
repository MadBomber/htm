# frozen_string_literal: true

class HTM
  class LongTermMemory
    # The stage hybrid search runs on its fused candidates before the limit
    # (rerank.enabled, recall(rerank: false) to skip it)
    #
    # 1. Relevance: each candidate's RRF score divided by the best one's, or
    #    with config.reranker set, the 0..1 score that callable gives it.
    # 2. Adjustment: relevance times one factor made of recency, restatement
    #    and confidence together (Adjustment).
    # 3. Collapse: a proposition and the node it is derived from become one
    #    row, the better-ranked of the two; the other is noted under 'collapsed'.
    # 4. Diversity: optionally, a candidate close to one already chosen is
    #    marked down (Diversity).
    #
    # What the stage cannot do. Let R be 1 + max_adjustment and d diversity.
    # A candidate whose relevance is more than R times another's is never
    # overtaken by the adjustments, whatever their values. Diversity can move
    # further, by design, but no further than 1 / (1 - d): with both, a
    # relevance more than R / (1 - d) times another's is never overtaken. At
    # d = 1 there is no such bound. Both hold for any relevance of 0 or more.
    #
    # @!attribute candidates [Integer] fused candidates considered (never fewer than the recall's limit)
    # @!attribute adjustment [Adjustment]
    # @!attribute diversity [Float] 0 (off) to 1
    # @!attribute scorer [#call, nil] config.reranker: takes (query, texts), returns one score from 0 to 1 per text
    #
    Reranker = Data.define(:candidates, :adjustment, :diversity, :scorer) do
      # @param config [HTM::Config]
      # @return [Reranker] as configured
      def self.configured(config = HTM.config)
        new(candidates: config.rerank_candidates, diversity: config.rerank_diversity, scorer: config.reranker,
            adjustment: Reranker::Adjustment.configured(config))
      end

      # @param option [Boolean, nil] recall's rerank: option
      # @return [Reranker, FusedOrder] what search_hybrid is to do with its
      #   candidates; nil follows rerank.enabled
      def self.for(option)
        wanted = option.nil? ? HTM.config.rerank_enabled : option
        wanted ? configured : Reranker::FusedOrder
      end

      # @param limit [Integer] results the recall asked for
      # @return [Integer] fused candidates to fetch for them
      def pool(limit) = [candidates, limit].max

      # @return [Array] what a cached result depends on
      def cache_key = [candidates, diversity, scorer.object_id, *adjustment.to_h.values]

      # @param query [String]
      # @param rows [Array<Hash>] fused rows, best first
      # @param limit [Integer] rows to return
      # @param now [Time] the moment ages are measured from
      # @return [Array<Hash>] copies of the best rows, with 'rerank_relevance',
      #   'rerank_factor' and 'rerank_score', best first
      def call(query, rows, limit:, now: Time.now)
        return [] if rows.empty?

        facts  = Reranker::Facts.of(rows)
        scored = rows.zip(scorer_relevances(query, rows) || fused_relevances(rows)).map do |row, relevance|
          factor = adjustment.factor({ **row, 'confidence' => facts.confidence(row) }, now)
          row.merge('rerank_relevance' => relevance, 'rerank_factor' => factor, 'rerank_score' => relevance * factor)
        end
        diversified(facts.collapse(Reranker.ordered(scored)), limit)
      end

      # @param rows [Array<Hash>] rows with 'rerank_score'
      # @return [Array<Hash>] highest score first; equal scores keep their order
      def self.ordered(rows) = rows.each_with_index.sort_by { |row, index| [-row['rerank_score'], index] }.map(&:first)

      # @param query [String]
      # @param rows [Array<Hash>] fused rows
      # @return [Array<Float>, nil] nil when there is no scorer or it failed (logged as a warning)
      def scorer_relevances(query, rows)
        return unless scorer

        Reranker.checked_scores(scorer.call(query, rows.map { Reranker.scored_text(it) }), rows.size)
      rescue StandardError => e
        HTM.logger.warn("Reranker failed, keeping the fused relevance: #{e.class}: #{e.message}")
        nil
      end

      # The RRF scores on a fixed range, their ratios kept
      #
      # @param rows [Array<Hash>] rows with 'rrf_score'
      # @return [Array<Float>] each score divided by the highest, so the best is 1.0
      def fused_relevances(rows)
        scores = rows.map { it['rrf_score'].to_f }
        best = scores.max
        scores.map { best.positive? ? it / best : 0.0 }
      end

      # @param row [Hash]
      # @return [String] what the scorer reads: the memory's date, then its content
      def self.scored_text(row)
        time = row['occurred_at']
        [time && Time.parse(time.to_s).strftime('%Y-%m-%d'), row['content']].compact.join(': ')
      end

      # @param scores [Object] what the scorer returned
      # @param count [Integer] texts it was given
      # @return [Array<Float>]
      # @raise [ArgumentError] unless it is one number from 0 to 1 per text
      def self.checked_scores(scores, count)
        valid = scores.is_a?(Array) && scores.size == count && scores.all? { it.is_a?(Numeric) && it.between?(0, 1) }
        raise ArgumentError, "expected #{count} scores from 0 to 1" unless valid

        scores.map(&:to_f)
      end

      # @param explanation [Module] SearchExplanation, or Unexplained
      # @param rows [Array<Hash>] rows this stage returned
      # @return [Array<Hash>] the rows, explained with this stage as an adjustment
      def explain(explanation, rows) = explanation.adjusted(explanation.hybrid(rows), 'rerank', 'rerank_score')

      private

      # Rows beyond the configured candidates (a recall with a larger limit)
      # keep their places, so the pairs to compare stay bounded
      def diversified(rows, limit)
        return rows.first(limit) unless diversity.positive?

        window = rows.first(candidates)
        similarities = Reranker::Diversity.similarities(window.map { it['id'] })
        chosen = Reranker::Diversity.new(strength: diversity, similarities:).choose(window, limit)
        (chosen + rows.drop(candidates)).first(limit)
      end
    end
  end
end

require_relative 'reranked_page'
require_relative 'reranker/fused_order'
require_relative 'reranker/adjustment'
require_relative 'reranker/facts'
require_relative 'reranker/diversity'
