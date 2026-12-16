# frozen_string_literal: true

require "json"

class HTM
  module Bench
    # The regression check: the lowest tier-1 numbers a run may show.
    #
    # Thresholds are recorded from an actual run (each measured value less
    # a margin) together with the corpus checksum and the settings of that
    # run. A run is checked only against thresholds recorded on the same
    # corpus with the same settings; anything else fails, because its
    # numbers say nothing about a regression.
    #
    # Only retrieval numbers are checked: recall@k and MRR over every
    # question, for each kind and for each subset (LoCoMo conversation).
    # A run of every subset the thresholds were recorded on is checked on
    # all three; a run of some of them (one conversation, as the Minitest
    # regression test does) only on its subsets. Latency depends on the
    # machine and is reported, never checked.
    module Thresholds
      PATH = File.expand_path("../../thresholds.json", __dir__)
      DEFAULT_MARGIN = 0.02

      class << self
        # @param path [String]
        # @return [Hash] the recorded thresholds
        def load(path = PATH) = JSON.parse(File.read(path))

        # @param thresholds [Hash]
        # @param path [String]
        # @return [String] the file written
        def write(thresholds, path = PATH)
          File.write(path, "#{JSON.pretty_generate(thresholds)}\n")
          path
        end

        # @param result [Hash] a tier-1 result (see Result.build)
        # @param margin [Float] how far below the measured value a threshold is set
        # @return [Hash] "recorded_from", "corpus_sha256", "subsets", "settings",
        #   "margin" and "minimums" ("all", "by_kind" and "by_subset", each
        #   metric => lowest value allowed)
        def record(result, margin: DEFAULT_MARGIN)
          retrieval = result.dig("metrics", "all", "retrieval")
          subsets = result.dig("metrics", "by_subset") || {}
          { "recorded_from" => result.fetch("run_id"), "corpus_sha256" => result.dig("corpus", "sha256"),
            "subsets" => subsets.keys, "settings" => result.fetch("settings"), "margin" => margin,
            "minimums" => { "all" => minimums(retrieval, margin),
                            "by_kind" => retrieval.fetch("by_kind").transform_values { minimums(it, margin) }.reject { _2.empty? },
                            "by_subset" => subsets.transform_values { minimums(it.fetch("retrieval"), margin) } } }
        end

        # @param result [Hash] a result
        # @param thresholds [Hash] see .record
        # @return [Array<String>] one message per failure; empty when the run passes
        def failures(result, thresholds)
          mismatch = comparability(result, thresholds)
          return mismatch unless mismatch.empty?

          subset_failures(result, thresholds) + (complete?(result, thresholds) ? overall_failures(result, thresholds) : [])
        end

        # @param result [Hash]
        # @param thresholds [Hash]
        # @return [Array<String>] why the result cannot be checked against the
        #   thresholds; empty when it can
        def comparability(result, thresholds)
          differing = thresholds.fetch("settings").keys.reject { result.dig("settings", it) == thresholds.dig("settings", it) }
          corpus_differs = result.dig("corpus", "sha256") != thresholds["corpus_sha256"]
          [*("the corpus differs from the one the thresholds were recorded on" if corpus_differs),
           *("settings differ from those the thresholds were recorded with: #{differing.join(', ')}" if differing.any?)]
        end

        # @param result [Hash]
        # @param thresholds [Hash]
        # @return [Boolean] true when the run has every subset the thresholds were recorded on
        def complete?(result, thresholds) = (thresholds.fetch("subsets", []) - subsets_of(result)).empty?

        private

        def subsets_of(result) = (result.dig("metrics", "by_subset") || {}).keys

        def overall_failures(result, thresholds)
          retrieval = result.dig("metrics", "all", "retrieval")
          below(retrieval, thresholds.dig("minimums", "all"), "all") +
            thresholds.dig("minimums", "by_kind").flat_map do |kind, minimums|
              below(retrieval.dig("by_kind", kind) || {}, minimums, kind)
            end
        end

        def subset_failures(result, thresholds)
          recorded = thresholds.dig("minimums", "by_subset") || {}
          subsets_of(result).flat_map do |subset|
            next ["#{subset}: no thresholds were recorded for it"] unless recorded.key?(subset)

            below(result.dig("metrics", "by_subset", subset, "retrieval"), recorded[subset], subset)
          end
        end

        def minimums(retrieval, margin)
          retrieval.select { |name, value| (name.start_with?("recall@") || name == "mrr") && value }
                   .transform_values { [(it - margin).round(4), 0.0].max }
        end

        def below(retrieval, minimums, scope)
          minimums.filter_map do |metric, minimum|
            value = retrieval[metric]
            "#{scope} #{metric}: #{value.inspect}, below the threshold #{minimum}" if value.nil? || value < minimum
          end
        end
      end
    end
  end
end
