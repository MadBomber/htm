# frozen_string_literal: true

class HTM
  module Bench
    # The arithmetic of the benchmark. Nothing here knows about HTM.
    #
    # A question's retrieval is a ranked list: one entry per node recall
    # returned, best first, holding the id of the corpus turn the node came
    # from (nil for a node that came from no turn). Its evidence is the ids
    # of the turns that hold the answer.
    module Metrics
      # The k values reported unless a run asks for others
      DEFAULT_KS = [1, 3, 5, 10].freeze

      class << self
        # The share of the evidence found in the first k results
        #
        # @param ranked [Array<String, nil>] turn id of each result, best first
        # @param evidence [Array<String>] turn ids holding the answer
        # @param cutoff [Integer] how many results count
        # @return [Float, nil] 0.0 to 1.0; nil without evidence
        def recall_at(ranked, evidence, cutoff)
          wanted = evidence.uniq
          return nil if wanted.empty?

          (wanted & ranked.first(cutoff)).size.to_f / wanted.size
        end

        # One over the rank of the first result that is evidence
        #
        # @param ranked [Array<String, nil>] turn id of each result, best first
        # @param evidence [Array<String>] turn ids holding the answer
        # @return [Float, nil] 0.0 when no result is evidence; nil without evidence
        def reciprocal_rank(ranked, evidence)
          return nil if evidence.empty?

          position = ranked.index { evidence.include?(it) }
          position ? 1.0 / (position + 1) : 0.0
        end

        # @param values [Array<Numeric, nil>] nils are left out
        # @return [Float, nil] nil when nothing is left
        def mean(values)
          numbers = values.compact
          numbers.sum.to_f / numbers.size unless numbers.empty?
        end

        # The nearest-rank percentile: the smallest value with at least
        # +percent+ percent of the values at or below it
        #
        # @param values [Array<Numeric>]
        # @param percent [Numeric] 0 to 100
        # @return [Numeric, nil] nil for no values
        def percentile(values, percent)
          sorted = values.compact.sort
          return nil if sorted.empty?

          sorted[[(percent / 100.0 * sorted.size).ceil - 1, 0].max]
        end

        # @param rows [Array<Hash>] question rows, each with :ranked and :evidence
        # @param cutoffs [Array<Integer>] the k values
        # @return [Hash] "scored" (rows with evidence), "recall@k" for each k
        #   and "mrr", each the mean over the scored rows (nil when none is),
        #   and "found_by" (see .found_by)
        def retrieval(rows, cutoffs: DEFAULT_KS)
          scored = rows.reject { it[:evidence].empty? }
          recalls = cutoffs.to_h { |cutoff| ["recall@#{cutoff}", mean_recall_at(scored, cutoff)] }
          { "scored" => scored.size, **recalls,
            "mrr" => rounded(mean(scored.map { reciprocal_rank(it[:ranked], it[:evidence]) })),
            "found_by" => found_by(scored) }
        end

        # How often each search source found evidence: for each source, the
        # share of the rows in which it found at least one evidence turn
        # among the results
        #
        # @param rows [Array<Hash>] question rows with evidence; :found_by lists
        #   the sources that found evidence for the row (none when absent)
        # @return [Hash{String => Float}] source => share, sources sorted by name
        def found_by(rows)
          return {} if rows.empty?

          rows.flat_map { it[:found_by] || [] }.tally.sort.to_h { |source, count| [source, rounded(count.to_f / rows.size)] }
        end

        # @param rows [Array<Hash>] question rows with evidence
        # @param cutoff [Integer]
        # @return [Float, nil] recall@cutoff averaged over the rows
        def mean_recall_at(rows, cutoff) = rounded(mean(rows.map { recall_at(it[:ranked], it[:evidence], cutoff) }))

        # @param values [Array<Numeric>]
        # @return [Hash] "mean", "p50", "p95" and "max" (each nil for no values)
        def distribution(values)
          { "mean" => rounded(mean(values), 2), "p50" => rounded(percentile(values, 50), 2),
            "p95" => rounded(percentile(values, 95), 2), "max" => rounded(values.compact.max, 2) }
        end

        # Answer accuracy over the rows a judge gave a verdict
        #
        # @param rows [Array<Hash>] question rows; a judged one has :correct true or false
        # @return [Hash, nil] "judged", "correct" and "accuracy"; nil when no row was judged
        def accuracy(rows)
          judged = rows.reject { it[:correct].nil? }
          return nil if judged.empty?

          correct = judged.count { it[:correct] }
          { "judged" => judged.size, "correct" => correct, "accuracy" => rounded(correct.to_f / judged.size) }
        end

        # The three numbers of a set of questions, side by side and never
        # combined: accuracy (retrieval, and answers when judged), recall
        # latency, tokens of context returned
        #
        # @param rows [Array<Hash>] question rows (:kind, :ranked, :evidence, :latency_ms, :tokens, :correct)
        # @param cutoffs [Array<Integer>] the k values
        # @return [Hash] "questions", "retrieval" (with "by_kind"), "answers"
        #   (nil unless judged), "latency_ms", "tokens"
        def summary(rows, cutoffs: DEFAULT_KS)
          by_kind = rows.group_by { it[:kind] }
          { "questions" => rows.size,
            "retrieval" => retrieval(rows, cutoffs:).merge("by_kind" => by_kind.transform_values { retrieval(it, cutoffs:) }),
            "answers" => accuracy(rows)&.merge("by_kind" => by_kind.transform_values { accuracy(it) }.compact),
            "latency_ms" => distribution(rows.map { it[:latency_ms] }),
            "tokens" => distribution(rows.map { it[:tokens] }) }
        end

        # The summaries a result reports: every question, the tuning subset,
        # and every question outside it
        #
        # @param rows [Array<Hash>] question rows, each with :subset
        # @param tuning_subset [String, nil] the subset settings were tuned on
        # @param cutoffs [Array<Integer>] the k values
        # @return [Hash] "all", and with a tuning subset "tuning" and "held_out"
        def splits(rows, tuning_subset:, cutoffs: DEFAULT_KS)
          all = { "all" => summary(rows, cutoffs:) }
          return all unless tuning_subset

          tuning, held_out = rows.partition { it[:subset] == tuning_subset }
          all.merge("tuning" => summary(tuning, cutoffs:), "held_out" => summary(held_out, cutoffs:))
        end

        # @param value [Numeric, nil]
        # @param digits [Integer]
        # @return [Float, nil] nil stays nil
        def rounded(value, digits = 4) = value&.to_f&.round(digits)
      end
    end
  end
end
