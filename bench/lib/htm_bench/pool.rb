# frozen_string_literal: true

require "json"
require_relative "corpus"
require_relative "metrics"
require_relative "runner"

class HTM
  module Bench
    # Several runs' results as one: the runs of different conversations with
    # the same settings, pooled from the questions their logs hold. A long
    # run (real models take hours per conversation) can so be made one
    # conversation at a time, and a failure costs one conversation, not all.
    module Pool
      # What runs that are pooled must have in common
      SHARED = %w[adapter settings models tiers deterministic caveat judge_prompt_sha256].freeze

      class << self
        # @param results [Array<Hash>] the runs' results
        # @return [Array<String>] why they cannot be pooled; empty when they can
        def problems(results)
          differ = SHARED.reject { |key| results.map { it[key] }.uniq.size == 1 }.map { "the runs differ in #{it}" }
          data = results.map { it.dig("corpus", "sha256") }.uniq.size == 1 ? [] : ["the runs read different data"]
          twice = results.flat_map { it.dig("corpus", "subsets") }.tally.select { |_subset, count| count > 1 }.keys
          [*differ, *data, *twice.map { "#{it} is in more than one run" }]
        end

        # @param log [String] a run.log
        # @return [Array<Hash>] its question rows, Symbol-keyed as a run makes them
        def rows(log)
          questions = log.each_line.map { JSON.parse(it) }.select { it["event"] == "question" }
          questions.map { it.except("at", "event").transform_keys(&:to_sym) }
        end

        # @param results [Array<Hash>] the runs' results
        # @param logs [Array<String>] their run.logs, in the same order
        # @param run_id [String]
        # @return [Hash] the pooled result (see Result.build), with "pooled_from"
        # @raise [ArgumentError] naming why the runs cannot be pooled
        def result(results, logs, run_id:)
          found = problems(results)
          rows = logs.map { rows(it) }
          results.zip(rows).each do |result, its_rows|
            expected = result.dig("metrics", "all", "questions")
            found << "#{result['run_id']}'s log holds #{its_rows.size} of its #{expected} questions" unless its_rows.size == expected
          end
          raise ArgumentError, "cannot pool: #{found.join('; ')}" unless found.empty?

          pooled(results, rows.flatten(1), run_id)
        end

        private

        def pooled(results, rows, run_id)
          first = results.first
          { "run_id" => run_id, "pooled_from" => results.map { it["run_id"] }, "htm_version" => first["htm_version"],
            "git" => first["git"], "adapter" => first["adapter"], "started_at" => results.map { it["started_at"] }.min,
            "finished_at" => results.map { it["finished_at"] }.max, "judge_prompt_sha256" => first["judge_prompt_sha256"],
            "corpus" => Corpus.pool_stamps(results.map { it["corpus"] }),
            **first.slice("settings", "models", "tiers", "deterministic", "caveat"),
            "ingest" => Runner.sums(results.map { it["ingest"] }), "questions" => Runner.sums(results.map { it["questions"] || {} }),
            "metrics" => Metrics.splits(rows, cutoffs: first.dig("settings", "cutoffs")) }
        end
      end
    end
  end
end
