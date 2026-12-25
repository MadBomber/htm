# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "time"
require_relative "corpus"
require_relative "lexical_embedding"
require_relative "metrics"

class HTM
  module Bench
    # The git state a result is stamped with
    module Git
      class << self
        # @param root [String] the repository
        # @return [Hash] "commit" (nil outside a repository) and "dirty"
        #   (true with uncommitted changes)
        def describe(root)
          commit = capture(root, "rev-parse", "HEAD")
          { "commit" => commit, "dirty" => commit ? !capture(root, "status", "--porcelain").to_s.empty? : nil }
        end

        # @param root [String]
        # @param * [Array<String>] the git command's arguments
        # @return [String, nil] its output; nil when it fails
        def capture(root, *)
          output, status = Open3.capture2e("git", "-C", root, *)
          status.success? ? output.strip : nil
        rescue Errno::ENOENT
          nil
        end
      end
    end

    # A run's result: what was measured and everything needed to know what
    # it was measured on
    module Result
      class << self
        # @param run_id [String]
        # @param corpora [Array<Corpus>] run one after another
        # @param settings [Settings]
        # @param run [Hash] what the runs gave, pooled (see Runner.pool)
        # @param stamp [Hash] "htm_version", "git", "started_at", "finished_at",
        #   "judge_prompt_sha256" (nil in a tier-1 run) and whatever else identifies the run
        # @return [Hash] the result, String-keyed, ready for JSON
        def build(run_id:, corpora:, settings:, run:, stamp:)
          lexical = settings.embedding == "lexical"
          { "run_id" => run_id, **stamp, "corpus" => Corpus.stamp(corpora), "settings" => settings.to_h, "models" => run.fetch(:models),
            "tiers" => settings.tier2? ? [1, 2] : [1], "deterministic" => settings.deterministic?,
            "caveat" => (LexicalEmbedding::CAVEAT if lexical), "ingest" => run.fetch(:ingest), "questions" => run.fetch(:questions, {}),
            "metrics" => Metrics.splits(run.fetch(:rows), cutoffs: settings.cutoffs) }
        end

        # @param time [Time]
        # @param label [String, nil]
        # @return [String] "20261215-101500" and "-label" (letters, digits, "-" and "_" only)
        def run_id(time, label = nil)
          [time.utc.strftime("%Y%m%d-%H%M%S"), label.to_s.gsub(/[^A-Za-z0-9_-]+/, "-")[/[A-Za-z0-9_](?:.*[A-Za-z0-9_])?/]].compact.join("-")
        end
      end
    end

    # A run's log: one JSON object per line, written as the run goes
    class RunLog
      # @param io [IO]
      # @param clock [#call] gives the time of an event
      def initialize(io, clock: -> { Time.now.utc })
        @io = io
        @clock = clock
      end

      # @param event [Hash]
      # @return [void]
      def call(event)
        @io.puts(JSON.generate({ "at" => @clock.call.iso8601(3), **event.transform_keys(&:to_s) }))
        @io.flush
      end
    end

    # The results directory: one directory per run, holding result.json and run.log
    class Store
      DEFAULT_DIRECTORY = File.expand_path("../../results", __dir__)

      # @param directory [String]
      def initialize(directory = DEFAULT_DIRECTORY)
        @directory = directory
      end

      # @param run_id [String]
      # @return [String] the run's directory, created
      def start(run_id) = FileUtils.mkdir_p(File.join(@directory, run_id)).first

      # @param run_id [String]
      # @return [String] where the run's log goes
      def log_path(run_id) = File.join(@directory, run_id, "run.log")

      # @param result [Hash] with "run_id"
      # @return [String] the file written
      def write(result)
        path = File.join(start(result.fetch("run_id")), "result.json")
        File.write(path, "#{JSON.pretty_generate(result)}\n")
        path
      end

      # @return [Array<String>] the ids of the runs that have a result, oldest first
      def run_ids
        Dir.glob(File.join(@directory, "*", "result.json")).map { File.basename(File.dirname(it)) }.sort
      end

      # @param name [String] a run id, the start of one, its label, a path to a result
      #   file, or "latest" / "previous"
      # @return [Hash] the result
      # @raise [ArgumentError] when no run, or more than one, matches
      def load(name)
        JSON.parse(File.read(path_for(name)))
      end

      # @param name [String] see #load
      # @return [Hash] result:, and rows: (the questions its log holds, see Pool.rows)
      # @raise [ArgumentError, Errno::ENOENT] when there is no such run, or it has no log
      def load_with_rows(name)
        log = File.join(File.dirname(path_for(name)), "run.log")
        { result: load(name), rows: Pool.rows(File.read(log)) }
      end

      # @param name [String] see #load
      # @return [String] the result file
      # @raise [ArgumentError] when no run, or more than one, matches
      def path_for(name)
        return name if File.file?(name)

        ids = run_ids
        matches = { "latest" => ids.last(1), "previous" => ids.last(2).first(ids.size - 1).first(1) }
                  .fetch(name) { ids.select { it.start_with?(name) || it.end_with?("-#{name}") } }
        raise ArgumentError, "#{matches.empty? ? 'no' : 'more than one'} run matches #{name.inspect} in #{@directory}" unless matches.one?

        File.join(@directory, matches.first, "result.json")
      end
    end
  end
end
