# frozen_string_literal: true

require_relative "pool"
require_relative "report"

class HTM
  module Bench
    # Two runs compared question by question: which evidence turns fell out of
    # the first k results, and which entered them. Averages hide this: recall@k
    # stays the same when one question loses its evidence and another finds it.
    module Paired
      DEFAULT_K = 5

      # How many questions a message names before it only counts the rest
      NAMED = 3

      # An evidence turn that is in the first k results of one run only
      #
      # @!attribute question [String] question id
      # @!attribute kind [String] the question's kind
      # @!attribute turn [String] the evidence turn
      # @!attribute before [Integer, nil] its rank in the first run; nil when
      #   recall did not return it
      # @!attribute after [Integer, nil] its rank in the second run
      Move = Data.define(:question, :kind, :turn, :before, :after) do
        # @return [Boolean] true when the turn fell out, false when it entered
        def fell_out? = after.nil? || (!before.nil? && before < after)
      end

      # What comparing two runs found
      #
      # @!attribute k [Integer]
      # @!attribute kinds [Hash{String => Integer}] kind => questions with evidence
      # @!attribute skipped [Integer] questions without evidence, which are not compared
      # @!attribute moves [Array<Move>] in question order
      Comparison = Data.define(:k, :kinds, :skipped, :moves) do
        # @return [Array<Move>] turns that fell out of the first k
        def fell_out = moves.select(&:fell_out?)

        # @return [Array<Move>] turns that entered the first k
        def entered = moves.reject(&:fell_out?)

        # @param kind [String, nil] nil for every kind
        # @return [Array<String>] questions that lost at least one evidence
        #   turn, whatever else they found
        def worse(kind = nil) = questions(fell_out, kind)

        # @param kind [String, nil] nil for every kind
        # @return [Array<String>] questions that found evidence and lost none
        def better(kind = nil) = questions(entered, kind) - worse(kind)

        private

        def questions(moves, kind) = moves.select { kind.nil? || it.kind == kind }.map(&:question).uniq
      end

      class << self
        # @param first [Hash] result: (see Result.build) and rows: (its log's
        #   questions, see Pool.rows)
        # @param second [Hash] the run compared with it
        # @param k [Integer]
        # @return [Comparison]
        # @raise [ArgumentError] naming why the runs cannot be compared
        def compare(first, second, k: DEFAULT_K)
          found = problems(first, second, k)
          raise ArgumentError, "cannot compare: #{found.join('; ')}" unless found.empty?

          after = by_id(second[:rows])
          scored, skipped = first[:rows].partition { it[:evidence].any? }
          Comparison.new(k:, kinds: scored.map { it[:kind] }.tally, skipped: skipped.size,
                         moves: scored.flat_map { moves(it, after.fetch(it[:id]), k) })
        end

        # @param first [Hash] see .compare
        # @param second [Hash]
        # @param k [Integer]
        # @return [Array<String>] why the runs cannot be compared; empty when they can
        def problems(first, second, k)
          runs = [first, second]
          data = runs.map { it[:result].dig("corpus", "sha256") }.uniq
          limit = runs.map { it[:result].dig("settings", "limit") }.min
          [*("the runs read different data" if data.size > 1),
           *("k must be from 1 to #{limit}, the results both runs asked for, not #{k}" unless k.between?(1, limit)),
           *runs.flat_map { log_problems(**it) },
           *question_problems(*runs.map { by_id(it[:rows]) })]
        end

        # @param result [Hash]
        # @param rows [Array<Hash>] its log's questions
        # @return [Array<String>] what is wrong with the log
        def log_problems(result:, rows:)
          expected = result.dig("metrics", "all", "questions")
          repeated = rows.size - by_id(rows).size
          [*("#{result['run_id']}'s log holds #{rows.size} of its #{expected} questions" unless rows.size == expected),
           *("#{result['run_id']}'s log asks #{repeated} questions more than once" if repeated.positive?)]
        end

        # @param first [Hash{String => Hash}] rows by question id
        # @param second [Hash{String => Hash}]
        # @return [Array<String>] how the questions, or their evidence, differ
        def question_problems(first, second)
          changed = (first.keys & second.keys).reject { first[it][:evidence].to_set == second[it][:evidence].to_set }
          { "asked in the first run only" => first.keys - second.keys, "asked in the second run only" => second.keys - first.keys,
            "with different evidence" => changed }
            .reject { |_what, ids| ids.empty? }.map { |what, ids| "questions #{what}: #{ids.size} (#{named(ids)})" }
        end

        # @param before [Hash] a question's row in the first run
        # @param after [Hash] its row in the second
        # @param cutoff [Integer]
        # @return [Array<Move>] its evidence turns that crossed the cutoff
        def moves(before, after, cutoff)
          before[:evidence].uniq.filter_map do |turn|
            ranks = [before, after].map { rank(it[:ranked], turn) }
            next if ranks.map { !it.nil? && it <= cutoff }.uniq.size == 1

            Move.new(question: before[:id], kind: before[:kind], turn:, before: ranks.first, after: ranks.last)
          end
        end

        # @param ranked [Array<String>] turn ids, best first
        # @param turn [String]
        # @return [Integer, nil] its rank, from 1; nil when it is not there
        def rank(ranked, turn) = ranked.index(turn)&.succ

        private

        def by_id(rows) = rows.to_h { [it[:id], it] }

        def named(ids) = [*ids.first(NAMED), *("..." if ids.size > NAMED)].join(", ")
      end

      # The comparison as text
      module Text
        KIND_HEADINGS = ["kind", "scored", "worse", "better", "no change", "turns out", "turns in"].freeze

        class << self
          # @param first [Hash] a result
          # @param second [Hash] a result
          # @param comparison [Comparison]
          # @return [String] what differs between the runs, the turns that
          #   crossed the cutoff, and the counts per kind
          def report(first, second, comparison)
            k = comparison.k
            <<~REPORT
              Question by question, #{first['run_id']} (A) and #{second['run_id']} (B): evidence turns in the first #{k} results

              #{[Report.settings_diff(first, second), *provenance(first, second)].join("\n")}

              #{moves("Fell out of the first #{k}", comparison.fell_out)}

              #{moves("Entered the first #{k}", comparison.entered)}

              By kind (questions; worse: lost an evidence turn, better: found one and lost none):
              #{Report.table(KIND_HEADINGS, kind_rows(comparison))}

              #{comparison.skipped} questions without evidence are not compared.
            REPORT
          end

          # @param first [Hash] a result
          # @param second [Hash] a result
          # @return [Array<String>] the commits and models that differ, which
          #   the settings do not name
          def provenance(first, second)
            commits = [first, second].map { commit(it["git"] || {}) }
            models = [first, second].map { it["models"] || {} }
            [*("  commit: #{commits.join(' -> ')}" if commits.uniq.size > 1),
             *models.flat_map(&:keys).uniq.filter_map do |role|
               names = models.map { it[role] }
               "  #{role} model: #{names.map(&:inspect).join(' -> ')}" if names.uniq.size > 1
             end]
          end

          # @param title [String]
          # @param moves [Array<Move>]
          # @return [String] one line per turn, its rank in A and in B ("-":
          #   recall did not return it)
          def moves(title, moves)
            return "#{title}: none" if moves.empty?

            rows = moves.map { [it.question, it.kind, it.turn, it.before, it.after] }
            "#{title} (turns: #{moves.size}):\n#{Report.table(['question', 'kind', 'turn', 'rank A', 'rank B'], rows)}"
          end

          # @param comparison [Comparison]
          # @return [Array<Array>] a row per kind, then one for all
          def kind_rows(comparison)
            rows = comparison.kinds.map { |kind, scored| [kind, *counts(comparison, scored, kind)] }
            [*rows, ["all", *counts(comparison, comparison.kinds.values.sum)]]
          end

          private

          def counts(comparison, scored, kind = nil)
            worse = comparison.worse(kind).size
            better = comparison.better(kind).size
            turns = [comparison.fell_out, comparison.entered].map { |moves| moves.count { kind.nil? || it.kind == kind } }
            [scored, worse, better, scored - worse - better, *turns]
          end

          def commit(git) = "#{git['commit'].to_s[0, 12]}#{' (uncommitted changes)' if git['dirty']}"
        end
      end
    end
  end
end
