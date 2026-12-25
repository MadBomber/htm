# frozen_string_literal: true

require "optparse"
require_relative "adapters"
require_relative "answering"
require_relative "dataset"
require_relative "locomo"
require_relative "paired"
require_relative "pool"
require_relative "progress"
require_relative "report"
require_relative "result"
require_relative "runner"
require_relative "settings"
require_relative "thresholds"

class HTM
  module Bench
    # What the scripts in bench/bin do
    module CommandLine
      REPO_ROOT = File.expand_path("../../..", __dir__)
      SWITCH_VALUES = { "on" => true, "off" => false }.freeze

      # What one invocation asks for
      #
      # @!attribute adapter [String] dataset adapter name
      # @!attribute corpus [String, nil] path the adapter reads; nil for the
      #   LoCoMo download (see Dataset), fetched when it is missing
      # @!attribute conversations [Array<String>] the LoCoMo conversations to
      #   run; empty for all of them
      # @!attribute label [String, nil] added to the run id
      # @!attribute settings [Settings]
      # @!attribute results_dir [String, nil] nil for bench/results
      # @!attribute check [Boolean] fail when the run is below the recorded thresholds
      # @!attribute record_thresholds [Boolean] record thresholds from this run
      # @!attribute margin [Float] for record_thresholds
      Options = Data.define(:adapter, :corpus, :conversations, :label, :settings, :results_dir, :check, :record_thresholds,
                            :margin) do
        # @return [String] what the adapter is given: the path, then "#" and
        #   the conversations when some are named
        def source
          path = corpus || Dataset.path
          conversations.empty? ? path : "#{path}##{conversations.join(',')}"
        end
      end

      class << self
        # @param argv [Array<String>]
        # @return [Options]
        # @raise [OptionParser::ParseError, ArgumentError] for options it cannot use
        def parse(argv)
          values = { adapter: "locomo", corpus: nil, conversations: [], label: nil, results_dir: nil, check: false,
                     record_thresholds: false, margin: 0.02 }
          overrides = {}
          parser(values, overrides).parse!(argv.dup)
          Options.new(**values, settings: Settings.build(**overrides))
        end

        # @return [String] the usage text
        def help = parser({}, {}).help

        # One run: ingest, ask, write result.json and run.log, print the
        # progress (see Progress) and the report; then, when asked, check or record the thresholds
        #
        # @param argv [Array<String>] see .help
        # @param out [IO] where the report goes
        # @return [Integer] the exit status: 0, or 1 when --check finds a regression
        def run(argv, out: $stdout)
          options = parse(argv)
          Dataset.fetch(out:) if options.corpus.nil? && !Dataset.present?
          result = execute(options, Adapters.load(options.adapter, options.source), out:)
          out.write(Report.run(result), "\nResult: #{Store.new(results_dir(options)).write(result)}\n")
          finish(options, result, out)
        end

        # Downloads LoCoMo unless it is already there (see Dataset)
        #
        # @param out [IO]
        # @return [Integer] the exit status
        def fetch(out: $stdout)
          Dataset.fetch(out:)
          0
        end

        # Prints one run's report, or the comparison of two
        #
        # @param names [Array<String>] none (the latest run), one, or two run
        #   ids (or starts of them, "latest", "previous", or result files)
        # @param out [IO]
        # @param store [Store]
        # @return [Integer] the exit status
        def report(names, out: $stdout, store: Store.new)
          results = (names.empty? ? ["latest"] : names).map { store.load(it) }
          raise ArgumentError, "report takes at most two runs" if results.size > 2

          out.write(results.one? ? Report.run(results.first) : Report.compare(*results))
          0
        end

        # Prints what changed between two runs, question by question (see Paired)
        #
        # @param argv [Array<String>] "--k N", "--fail-on-worse", "--results-dir PATH", then the two runs
        # @param out [IO]
        # @return [Integer] the exit status: 0, or 1 when --fail-on-worse finds a question that got worse
        # @raise [ArgumentError] unless two runs are named that can be compared
        def diff(argv, out: $stdout)
          values = { k: Paired::DEFAULT_K, fail_on_worse: false }
          names = diff_parser(values).parse(argv)
          raise ArgumentError, "diff takes two runs" unless names.size == 2

          runs = names.map { Store.new(results_dir(values)).load_with_rows(it) }
          comparison = Paired.compare(*runs, k: values[:k])
          out.write(Paired::Text.report(*runs.map { it[:result] }, comparison))
          values[:fail_on_worse] && comparison.worse.any? ? 1 : 0
        end

        # Pools runs over different conversations into one result (see
        # Pool), written like a run's and reported
        #
        # @param argv [Array<String>] "--label TEXT", "--results-dir PATH", then the runs
        # @param out [IO]
        # @param now [Time]
        # @return [Integer] the exit status
        # @raise [ArgumentError] for fewer than two runs, or runs that cannot be pooled
        def pool(argv, out: $stdout, now: Time.now)
          values = {}
          names = OptionParser.new do |opts|
            opts.banner = "Usage: bench/bin/pool [--label TEXT] [--results-dir PATH] RUN RUN ...   (asgard bench pool ...)"
            opts.on("--label TEXT", "Added to the pooled run's id") { values[:label] = it }
            opts.on("--results-dir PATH", "Where the results are (default bench/results)") { values[:results_dir] = it }
          end.parse(argv)
          raise ArgumentError, "pool takes at least two runs" if names.size < 2

          store = Store.new(results_dir(values))
          results = names.map { store.load(it) }
          logs = results.map { File.read(store.log_path(it.fetch("run_id"))) }
          result = Pool.result(results, logs, run_id: Result.run_id(now, values[:label]))
          File.write(store.log_path(result["run_id"]), logs.join) if store.start(result["run_id"])
          out.write(Report.run(result), "\nResult: #{store.write(result)}\n")
          0
        end

        # Runs each corpus on its own, one after another, and pools them
        #
        # @param options [Options]
        # @param corpora [Array<Corpus>]
        # @param now [Time]
        # @param out [IO] where the progress goes
        # @return [Hash] the result (see Result.build)
        def execute(options, corpora, now: Time.now, out: $stdout)
          run_id = Result.run_id(now, options.label)
          store = Store.new(results_dir(options))
          store.start(run_id)
          started = Time.now.utc
          answering = answering(options.settings)
          runs = File.open(store.log_path(run_id), "w") do |io|
            listeners = [RunLog.new(io), Progress.new(out, corpora: corpora.size)]
            log = ->(event) { listeners.each { it.call(event) } }
            corpora.map { Runner.new(corpus: it, settings: options.settings, log:, answering:).call }
          end
          Result.build(run_id:, corpora:, settings: options.settings, run: Runner.pool(runs), stamp: stamp(options, started))
        end

        # @param settings [Settings]
        # @return [Answering, nil] nil in a tier-1 run
        def answering(settings)
          Answering.new(answer: Chat.build(settings.answer_model), judge: Chat.build(settings.judge_model)) if settings.tier2?
        end

        # @param options [Options]
        # @param started [Time]
        # @return [Hash] what identifies the run besides its settings and corpus
        def stamp(options, started)
          { "htm_version" => HTM::VERSION, "git" => Git.describe(REPO_ROOT), "adapter" => options.adapter,
            "started_at" => started.iso8601, "finished_at" => Time.now.utc.iso8601,
            "judge_prompt_sha256" => (Prompts.judge_sha256 if options.settings.tier2?) }
        end

        private

        def results_dir(options) = options.to_h[:results_dir] || Store::DEFAULT_DIRECTORY

        def diff_parser(values)
          OptionParser.new do |opts|
            opts.banner = "Usage: bench/bin/diff [options] RUN_A RUN_B   (asgard bench diff ...)"
            opts.on("--k N", Integer, "Compare the first N results (default #{Paired::DEFAULT_K})") { values[:k] = it }
            opts.on("--fail-on-worse", "Exit 1 when a question lost an evidence turn") { values[:fail_on_worse] = true }
            opts.on("--results-dir PATH", "Where the results are (default bench/results)") { values[:results_dir] = it }
          end
        end

        def finish(options, result, out)
          if options.record_thresholds
            out.write("Thresholds recorded: #{Thresholds.write(Thresholds.record(result, margin: options.margin))}\n")
          end
          return 0 unless options.check

          failures = Thresholds.failures(result, Thresholds.load)
          out.write(failures.empty? ? "Check passed.\n" : "Check FAILED:\n#{failures.map { "  #{it}\n" }.join}")
          failures.empty? ? 0 : 1
        end

        def parser(values, overrides)
          OptionParser.new do |opts|
            opts.banner = "Usage: bench/bin/run [options]   (asgard bench run [options])"
            dataset_options(opts, values)
            switch_options(opts, overrides)
            model_options(opts, overrides)
            output_options(opts, values)
          end
        end

        def dataset_options(opts, values)
          opts.separator "\nDataset:"
          opts.on("--adapter NAME", "Dataset adapter (default locomo; known: #{Adapters.names.join(', ')})") { values[:adapter] = it }
          opts.on("--corpus PATH", "What the adapter reads (default the LoCoMo download, fetched when missing)") { values[:corpus] = it }
          opts.on("--conversations LIST", Array, "LoCoMo conversations to run, e.g. conv-26,conv-30 (default all)") do |ids|
            values[:conversations] = [*values[:conversations], *ids].uniq
          end
        end

        def switch_options(opts, overrides)
          opts.separator "\nSwitches (the baseline: every source on, entities on, propositions off):"
          opts.on("--without-source NAMES", Array, "Leave hybrid search sources out: #{KNOWN_SOURCES.join(', ')}") do |names|
            overrides[:disabled_sources] = [*overrides[:disabled_sources], *names].uniq
          end
          opts.on("--propositions on|off", SWITCH_VALUES, "Proposition extraction (default off)") { overrides[:propositions] = it }
          opts.on("--proposition-tags MODE", PROPOSITION_TAGS, "each (default), batch or inherit: how propositions are tagged") do |mode|
            overrides[:proposition_tags] = mode
          end
          opts.on("--entities on|off", SWITCH_VALUES, "Entity extraction (default on)") { overrides[:entities] = it }
          opts.on("--relationships on|off", SWITCH_VALUES, "The relationship walk (default off)") { overrides[:relationships] = it }
          opts.on("--rerank on|off", SWITCH_VALUES, "The rerank stage (default on)") { overrides[:rerank] = it }
          opts.on("--diversity X", Float, "rerank.diversity, 0 to 1 (default 0)") { overrides[:diversity] = it }
          opts.on("--embedding KIND", EMBEDDINGS, "lexical (default, no model) or configured") { overrides[:embedding] = it }
          opts.on("--enrichment KIND", ENRICHMENTS, "deterministic (default, no model) or configured") { overrides[:enrichment] = it }
          opts.on("--enrichment-model PROVIDER/MODEL", "Tags, propositions and entities with --enrichment configured " \
                                                       "(default #{DEFAULT_ENRICHMENT_MODEL})") { overrides[:enrichment_model] = it }
          opts.on("--timeframe MODE", TIMEFRAMES, "window (default: the dataset's time phrase), auto (recall finds it) or bound") do |mode|
            overrides[:timeframe] = mode
          end
          opts.on("--limit N", Integer, "Results asked of recall (default 10)") { overrides[:limit] = it }
          opts.on("--cutoffs LIST", Array, "k values of recall@k (default 1,3,5,10)") { overrides[:cutoffs] = it.map { Integer(it) } }
        end

        def model_options(opts, overrides)
          opts.separator "\nTier 2 (answers judged by a model; --tier2, or give both models):"
          opts.on("--tier2", "Answer with #{DEFAULT_ANSWER_MODEL} and judge with #{DEFAULT_JUDGE_MODEL}") do
            overrides[:answer_model] ||= DEFAULT_ANSWER_MODEL
            overrides[:judge_model] ||= DEFAULT_JUDGE_MODEL
          end
          opts.on("--answer-model PROVIDER/MODEL", "The model that answers from what recall returned") { overrides[:answer_model] = it }
          opts.on("--judge-model PROVIDER/MODEL", "The model that grades the answer") { overrides[:judge_model] = it }
        end

        def output_options(opts, values)
          opts.separator "\nOutput:"
          opts.on("--label TEXT", "Added to the run id") { values[:label] = it }
          opts.on("--results-dir PATH", "Where results go (default bench/results)") { values[:results_dir] = it }
          opts.on("--check", "Fail when tier-1 numbers fall below bench/thresholds.json") { values[:check] = true }
          opts.on("--record-thresholds", "Record bench/thresholds.json from this run") { values[:record_thresholds] = true }
          opts.on("--margin X", Float, "Below the measured value, for --record-thresholds (default 0.02)") { values[:margin] = it }
        end
      end
    end
  end
end
