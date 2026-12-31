# frozen_string_literal: true

require_relative "call_meter"
require_relative "tag_spread"

class HTM
  module Bench
    # Text reports of results: one run, or two runs side by side. Accuracy,
    # latency and tokens are always separate columns; nothing here combines
    # them into one score.
    module Report
      # What ingest stored, beside the nodes, as the header names it
      INGEST_COUNTS = { "turns" => "turns", "propositions" => "propositions", "without_embedding" => "without an embedding",
                        "tags" => "tags", "node_tags" => "tag links", "entities" => "entities",
                        "node_entities" => "entity links" }.freeze

      class << self
        # @param result [Hash] a result (see Result.build)
        # @return [String] the run's report
        def run(result)
          <<~REPORT
            #{header(result)}

            #{table(['split', 'questions', 'scored', *retrieval_keys(result), 'accuracy', 'latency p50 ms', 'latency p95 ms', 'tokens mean'],
                    splits(result).map { |name, summary| split_row(name, summary) })}

            By kind (all questions):
            #{table(['kind', 'questions', 'scored', *retrieval_keys(result), 'accuracy'], kind_rows(result))}

            Evidence found by source (share of scored questions):
            #{found_by(result)}
          REPORT
        end

        # @param first [Hash] a result
        # @param second [Hash] the result compared with it
        # @return [String] the settings that differ, then each number of both
        #   runs and the change from the first to the second
        def compare(first, second)
          <<~REPORT
            Comparing #{first['run_id']} (A) with #{second['run_id']} (B)

            #{settings_diff(first, second)}

            #{table(%w[split metric A B change], comparison_rows(first, second) + ingest_rows(first, second))}

            The questions behind these numbers: asgard bench diff #{first['run_id']} #{second['run_id']}
          REPORT
        end

        # @param first [Hash] a result
        # @param second [Hash] a result
        # @return [Hash{String => Array}] setting => [value in first, value in second], for each that differs
        def differing_settings(first, second)
          a = first.fetch('settings')
          b = second.fetch('settings')
          (a.keys | b.keys).reject { a[it] == b[it] }.to_h { [it, [a[it], b[it]]] }
        end

        # @param first [Hash] a result
        # @param second [Hash] a result
        # @return [String] the settings that differ, with a warning unless
        #   exactly one does, and a warning when the corpora differ
        def settings_diff(first, second)
          differing = differing_settings(first, second)
          lines = differing.map { |name, (a, b)| "  #{name}: #{a.inspect} -> #{b.inspect}" }
          [differing_note(differing.size), *lines, *corpus_note(first, second)].join("\n")
        end

        # @param result [Hash]
        # @return [Array<String>] "recall@k" for each k of the run, then "mrr"
        def retrieval_keys(result) = [*result.dig('settings', 'cutoffs').map { "recall@#{it}" }, 'mrr']

        # @param headings [Array<String>]
        # @param rows [Array<Array>] one value per heading
        # @return [String] the rows under the headings, columns aligned; nil shows as "-"
        def table(headings, rows)
          cells = [headings, *rows].map { |row| row.map { cell(it) } }
          widths = headings.each_index.map { |column| cells.map { it[column].size }.max }
          cells.map { |row| row.each_with_index.map { |value, column| value.ljust(widths[column]) }.join('  ').rstrip }.join("\n")
        end

        # @param value [Object]
        # @return [String]
        def cell(value)
          case value
          when nil then '-'
          when Float then format('%.4g', value)
          else value.to_s
          end
        end

        private

        def header(result)
          git = result['git'] || {}
          corpus = result.fetch('corpus')
          <<~HEADER.chomp
            Run #{result['run_id']}
            HTM #{result['htm_version']}, commit #{git['commit'].to_s[0, 12]}#{' (uncommitted changes)' if git['dirty']}
            Corpus #{corpus['name']} v#{corpus['version']} (sha256 #{corpus['sha256'].to_s[0, 12]}): #{corpus['sessions']} sessions, #{corpus['turns']} turns, #{corpus['questions']} questions#{" (#{corpus['left_out']} left out for want of evidence)" if corpus['left_out'].to_i.positive?}
            Data: #{corpus['description']}
            #{stages(result)}
            Models: #{result.fetch('models').compact.map { |role, model| "#{role} #{model}" }.join('; ')}
            Tiers: #{result['tiers'].join(', ')}#{'; deterministic' if result['deterministic']}
            Settings: #{result.fetch('settings').map { |name, value| "#{name}=#{value.inspect}" }.join(' ')}#{"\nCaveat: #{result['caveat']}" if result['caveat']}
          HEADER
        end

        # @param ingest [Hash] the result's "ingest"
        # @return [String] what ingest stored and how long it took
        def ingest(ingest)
          stored = ingest.slice(*INGEST_COUNTS.keys).map { |key, count| "#{count} #{INGEST_COUNTS.fetch(key)}" }
          "Ingest: #{ingest['nodes']} nodes in #{ingest['seconds']} s#{" (#{stored.join(', ')})" if stored.any?}"
        end

        # @param result [Hash]
        # @return [String] what ingest stored, how its tags are spread, and how
        #   long ingest and the questions took
        def stages(result)
          stored = result.fetch('ingest')
          [ingest(stored), *TagSpread.line(stored), *calls(stored), *questions(result['questions'])].join("\n")
        end

        # @param ingest [Hash] the result's "ingest"
        # @return [String, nil] what each type of enrichment call cost; nil
        #   for a result that did not count them
        def calls(ingest)
          costs = CallMeter.costs(ingest)
          return if costs.empty?

          rows = costs.map { |type, cost| [type, *cost.values] }
          "Enrichment calls while storing the turns:\n#{table(['type', *costs.values.first.keys], rows)}\n"
        end

        # @param questions [Hash, nil] the result's "questions"
        # @return [String, nil] how long the questions took; nil for a result without it
        def questions(questions)
          return if questions.to_h.empty?

          judged = questions['answering_seconds'].to_f
          "Questions: #{questions['seconds']} s#{", answering and judging #{judged.round(3)} s of it" if judged.positive?}"
        end

        # "all", then each subset when there is more than one
        def splits(result)
          metrics = result.fetch('metrics')
          subsets = metrics.fetch('by_subset', {})
          { 'all' => metrics.fetch('all'), **(subsets.size > 1 ? subsets : {}) }
        end

        def split_row(name, summary)
          retrieval = summary.fetch('retrieval')
          [name, summary['questions'], retrieval['scored'], *retrieval.values_at(*retrieval_names(retrieval)),
           summary.dig('answers', 'accuracy'), summary.dig('latency_ms', 'p50'), summary.dig('latency_ms', 'p95'),
           summary.dig('tokens', 'mean')]
        end

        def kind_rows(result)
          all = result.dig('metrics', 'all')
          counts = result.dig('corpus', 'kinds') || {}
          all.dig('retrieval', 'by_kind').map do |kind, retrieval|
            [kind, counts[kind], retrieval['scored'], *retrieval.values_at(*retrieval_names(retrieval)),
             all.dig('answers', 'by_kind', kind, 'accuracy')]
          end
        end

        def retrieval_names(retrieval) = [*retrieval.keys.grep(/\Arecall@/), 'mrr']

        def found_by(result)
          shares = result.dig('metrics', 'all', 'retrieval', 'found_by') || {}
          return '(none)' if shares.empty?

          table(shares.keys, [shares.values])
        end

        def differing_note(count)
          case count
          when 0 then 'No setting differs.'
          when 1 then 'One setting differs:'
          else "#{count} settings differ: a change in the numbers cannot be put down to one of them."
          end
        end

        def corpus_note(first, second)
          return [] if first.dig('corpus', 'sha256') == second.dig('corpus', 'sha256')

          ["  The corpora differ (#{first.dig('corpus', 'name')} and #{second.dig('corpus', 'name')}): the runs are not comparable."]
        end

        def comparison_rows(first, second)
          a_splits = splits(first)
          b_splits = splits(second)
          (a_splits.keys & b_splits.keys).flat_map do |split|
            compared_numbers(a_splits[split], b_splits[split]).map { |metric, (x, y)| [split, metric, x, y, change(x, y)] }
          end
        end

        # The figures of what ingest stored that both runs have
        def ingest_rows(first, second)
          a, b = [first, second].map { ingest_figures(it.fetch('ingest')) }
          (a.keys & b.keys).map { ['ingest', it, a[it], b[it], change(a[it], b[it])] }
        end

        def ingest_figures(ingest)
          costs = CallMeter.costs(ingest).flat_map do |type, cost|
            cost.slice('per turn', 's per call').map { |name, value| ["#{type} calls: #{name}", value] }
          end
          { **TagSpread.figures(ingest), **costs.to_h }
        end

        def compared_numbers(first, second)
          retrieval = (retrieval_names(first['retrieval']) & retrieval_names(second['retrieval']))
                      .to_h { [it, [first.dig('retrieval', it), second.dig('retrieval', it)]] }
          { **retrieval, 'accuracy' => [first.dig('answers', 'accuracy'), second.dig('answers', 'accuracy')],
            'latency p50 ms' => [first.dig('latency_ms', 'p50'), second.dig('latency_ms', 'p50')],
            'latency p95 ms' => [first.dig('latency_ms', 'p95'), second.dig('latency_ms', 'p95')],
            'tokens mean' => [first.dig('tokens', 'mean'), second.dig('tokens', 'mean')] }
        end

        def change(first, second)
          return nil if first.nil? || second.nil?

          difference = (second - first).round(4)
          difference.positive? ? "+#{cell(difference)}" : cell(difference)
        end
      end
    end
  end
end
