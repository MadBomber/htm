# frozen_string_literal: true

class HTM
  class LongTermMemory
    class Reranker
      # One bounded factor for everything but relevance
      #
      # Recency, restatement and confidence are each put on a scale from -1
      # to 1 and averaged by weight, so their combination is on that scale
      # too. The factor is (1 + max_adjustment) ** (combined / 2): two
      # factors are never further apart than 1 + max_adjustment, however
      # many signals there are and however they are weighted.
      #
      # @!attribute max_adjustment [Float] 0.1: two factors differ by 10% at most
      # @!attribute recency_weight [Float]
      # @!attribute restated_weight [Float]
      # @!attribute confidence_weight [Float]
      # @!attribute decay_hours [Float] relevance.recency_half_life_hours
      #
      Adjustment = Data.define(:max_adjustment, :recency_weight, :restated_weight, :confidence_weight, :decay_hours) do
        # @param config [HTM::Config]
        # @return [Adjustment]
        def self.configured(config = HTM.config)
          new(max_adjustment: config.rerank_max_adjustment, recency_weight: config.rerank_recency_weight,
              restated_weight: config.rerank_restated_weight, confidence_weight: config.rerank_confidence_weight,
              decay_hours: config.relevance_recency_half_life_hours)
        end

        # @return [Float] the most one factor can be of another
        def max_ratio = 1.0 + max_adjustment

        # @param row [Hash] 'occurred_at' (else 'created_at'), 'restated_count', 'confidence'
        # @param now [Time]
        # @return [Float] from max_ratio ** -0.5 to max_ratio ** 0.5
        def factor(row, now) = max_ratio**(combined(row, now) / 2.0)

        # @return [Float] the weighted mean of the signals, from -1 to 1; 0 when no signal has a weight
        def combined(row, now)
          weighted = [[recency(row['occurred_at'] || row['created_at'], now), recency_weight],
                      [restatement(row['restated_count']), restated_weight],
                      [certainty(row['confidence']), confidence_weight]]
          total = weighted.sum(&:last)
          total.positive? ? weighted.sum { |signal, weight| signal * weight } / total : 0.0
        end

        # @param time [Time, String, nil] when the memory happened
        # @param now [Time]
        # @return [Float] 1 for now or later, toward -1 with age; -1 without a time
        def recency(time, now)
          return -1.0 unless time

          age_hours = [(now - Time.parse(time.to_s)) / 3600.0, 0.0].max
          (2.0 * Math.exp(-age_hours / decay_hours)) - 1.0
        end

        # @param count [Integer, nil] nodes.restated_count
        # @return [Float] -1 for a memory stated once, 1 from RelevanceScorer::RESTATED_SATURATION times on
        def restatement(count)
          stated = [count.to_i, 1].max
          (2.0 * [Math.log(stated) / Math.log(RelevanceScorer::RESTATED_SATURATION), 1.0].min) - 1.0
        end

        # @param confidence [Float] from 0.0 to 1.0
        # @return [Float] -1 for 0.0, 1 for 1.0
        def certainty(confidence) = (2.0 * confidence.to_f.clamp(0.0, 1.0)) - 1.0
      end
    end
  end
end
