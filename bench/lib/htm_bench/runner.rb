# frozen_string_literal: true

require "htm"
require_relative "corpus"
require_relative "deterministic"
require_relative "lexical_embedding"
require_relative "reference_time"
require_relative "settings"

class HTM
  module Bench
    # The database a run uses. A run empties it, so only a database whose
    # name ends in _bench or _test is ever accepted.
    module Database
      SUFFIXES = %w[_bench _test].freeze

      # Tables a run never empties
      KEPT_TABLES = %i[schema_migrations schema_info].freeze

      class << self
        # @return [Sequel::Database] HTM's connection, opened when it is not yet
        def connection
          HTM::SequelConfig.establish_connection! unless HTM::SequelConfig.db
          HTM.db
        end

        # @return [String] the name of the connected database
        def name = connection.get(Sequel.function(:current_database))

        # @param database [String] a database name
        # @return [Boolean] true for a name a run may empty
        def benchable?(database) = database.end_with?(*SUFFIXES)

        # @return [String] the database's name
        # @raise [HTM::Error] when the run would empty a database it must not
        def require_benchable!
          database = name
          return database if benchable?(database)

          raise HTM::Error, "the benchmark empties its database and only runs against one named *_bench or *_test, not #{database}"
        end

        # @param tables [Array<Symbol>] every table of the database
        # @return [Array<Symbol>] the ones a run empties
        def tables_to_clear(tables) = tables - KEPT_TABLES

        # Empties every HTM table and restarts their ids
        #
        # @return [Array<Symbol>] the tables emptied
        def clear!
          require_benchable!
          tables = tables_to_clear(connection.tables)
          connection.run("TRUNCATE #{tables.map { connection.literal(it) }.join(', ')} RESTART IDENTITY CASCADE") if tables.any?
          HTM::LongTermMemory::TagOperations.popular_tag_names.clear
          tables
        end

        # Refreshes the planner statistics. Without it, whether autovacuum
        # has analyzed the new rows yet decides the query plans, and with them
        # the order near-equal fused scores come out in, so two runs of one
        # corpus could rank differently.
        def analyze! = connection.run("ANALYZE")

        # @return [Integer] nodes in the database, deleted ones included
        def node_count = connection[:nodes].count

        # @raise [HTM::Error] when the database already holds memories
        def require_empty!
          count = node_count
          raise HTM::Error, "the benchmark starts from an empty database; #{name} holds #{count} nodes" if count.positive?
        end
      end
    end

    # Puts a run's settings into HTM's configuration
    module Configurator
      # What the deterministic enrichment is, named as a model would be
      STAND_INS = { "tags" => "deterministic: corpus keyword list", "propositions" => "deterministic: sentences",
                    "entities" => "deterministic: corpus name list" }.freeze

      class << self
        # @param settings [Settings]
        # @param corpus [Corpus] gives the deterministic enrichment its lists
        # @return [Hash] the models the run uses (see .models)
        # @raise [ArgumentError] for a disabled source hybrid search does not have
        def apply(settings, corpus)
          check_sources!(settings.disabled_sources)
          HTM.configure do |config|
            config.job.backend = :inline
            config.search.disabled_sources = settings.disabled_sources
            config.proposition.enabled = settings.propositions
            config.entity.enabled = settings.entities
            lexical_embedding(config) if settings.embedding == "lexical"
            deterministic_enrichment(config, corpus) if settings.enrichment == "deterministic"
          end
          models(settings)
        end

        # @param names [Array<String>] sources to disable
        # @param known [Array<String>] the sources hybrid search has
        # @raise [ArgumentError] naming the ones it does not have
        def check_sources!(names, known: HTM::LongTermMemory::HybridSearch::RrfSql::SOURCES.keys.map(&:to_s))
          unknown = names - known
          raise ArgumentError, "unknown source(s) #{unknown.join(', ')}; hybrid search has #{known.join(', ')}" unless unknown.empty?
        end

        # @param config [HTM::Config]
        # @return [void]
        def lexical_embedding(config)
          config.embedding_generator = LexicalEmbedding.generator
          config.embedding.dimensions = LexicalEmbedding::DIMENSIONS
        end

        # @param config [HTM::Config]
        # @param corpus [Corpus]
        # @return [void]
        def deterministic_enrichment(config, corpus)
          config.tag_extractor = Deterministic::TagLexicon.new(corpus.taxonomy)
          config.entity_extractor = Deterministic::Gazetteer.new(corpus.entities)
          config.entity_disambiguator = ->(_mention, _context, _candidates) {}
          config.proposition_extractor = Deterministic::SentenceSplitter
        end

        # @param settings [Settings]
        # @param config [HTM::Config]
        # @return [Hash{String => String, nil}] "embedding", "tags",
        #   "propositions", "entities" (nil for an enrichment that is off),
        #   "answer" and "judge" (nil in a tier-1 run)
        def models(settings, config: HTM.config)
          enrichment = settings.enrichment == "deterministic" ? STAND_INS : configured_enrichment(config)
          { "embedding" => embedding_model(settings, config), "tags" => enrichment.fetch("tags"),
            "propositions" => (enrichment.fetch("propositions") if settings.propositions),
            "entities" => (enrichment.fetch("entities") if settings.entities),
            "answer" => settings.answer_model, "judge" => settings.judge_model }
        end

        # @param settings [Settings]
        # @param config [HTM::Config]
        # @return [String] the embedding a run uses
        def embedding_model(settings, config)
          settings.embedding == "lexical" ? LexicalEmbedding::NAME : "#{config.embedding_provider}/#{config.embedding_model}"
        end

        # @param config [HTM::Config]
        # @return [Hash{String => String}] "provider/model" of each LLM enrichment
        def configured_enrichment(config)
          { "tags" => "#{config.tag_provider}/#{config.tag_model}",
            "propositions" => "#{config.proposition_provider}/#{config.proposition_model}",
            "entities" => "#{config.entity_provider}/#{config.entity_model}" }
        end
      end
    end

    # Which corpus turn each node came from
    module TurnIndex
      class << self
        # @param node_turns [Hash{Integer => String}] node id => turn id, for the
        #   nodes ingest stored
        # @param links [Array<Array(Integer, Integer)>] [proposition node id,
        #   source node id] pairs (derived_from links)
        # @return [Hash{Integer => String}] node_turns, plus every proposition
        #   under the turn of its source
        def build(node_turns, links)
          links.each_with_object(node_turns.dup) do |(derived, source), index|
            index[derived] ||= node_turns[source] if node_turns[source]
          end
        end

        # @param database [Sequel::Database]
        # @return [Array<Array(Integer, Integer)>] the derived_from links: [from, to]
        def derived_links(database = HTM.db)
          database[:node_links].where(kind: "derived_from").select_map(%i[from_node_id to_node_id])
        end
      end
    end

    # One run of the protocol: empty database, ingest, ask, clear.
    #
    # With the inline job backend every background job of a turn has
    # finished when remember returns, so there is nothing to wait for
    # between ingest and the questions.
    class Runner
      # The runs of several corpora as one
      #
      # @param runs [Array<Hash>] what #call returned for each corpus
      # @return [Hash] rows: (every run's), models: (the first run's; every
      #   run has the same settings), ingest: ("nodes" and "seconds" summed)
      def self.pool(runs)
        { rows: runs.flat_map { it.fetch(:rows) }, models: runs.first.fetch(:models),
          ingest: { "nodes" => runs.sum { it.dig(:ingest, "nodes") },
                    "seconds" => runs.sum { it.dig(:ingest, "seconds") }.round(3) } }
      end

      # @param corpus [Corpus]
      # @param settings [Settings]
      # @param log [#call] given one Hash per event (see RunLog)
      # @param answering [#call, nil] tier 2 (see Answering); nil for a tier-1 run
      # @param clock [#call] monotonic seconds
      def initialize(corpus:, settings:, log: ->(_event) {}, answering: nil,
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @corpus = corpus
        @settings = settings
        @log = log
        @answering = answering
        @clock = clock
      end

      # @return [Hash] rows: (one per question, see #ask), models:, ingest:
      #   ({ "nodes", "seconds" })
      # @raise [HTM::Error] when the database is not one a run may empty
      def call
        Database.require_benchable!
        Database.clear!
        models = Configurator.apply(@settings, @corpus)
        @log.call(event: "start", database: Database.name, corpus: @corpus.name, settings: @settings.to_h, models:)
        htm = HTM.new(robot_name: "htm-bench")
        ingest = ingest(htm)
        index = TurnIndex.build(ingest[:node_turns], TurnIndex.derived_links)
        { rows: @corpus.questions.map { answered(ask(htm, it, index), it) }, models:,
          ingest: { "nodes" => Database.node_count, "seconds" => ingest[:seconds] } }
      ensure
        Database.clear! if Database.benchable?(Database.name)
      end

      # Remembers every turn, in order, at its own time
      #
      # @param htm [HTM]
      # @return [Hash] node_turns: (node id => turn id), seconds:
      def ingest(htm)
        started = @clock.call
        node_turns = @corpus.turns.to_h { [remember(htm, it), it.id] }
        seconds = (@clock.call - started).round(3)
        Database.analyze!
        @log.call(event: "ingested", turns: node_turns.size, seconds:)
        { node_turns:, seconds: }
      end

      # @param htm [HTM]
      # @param turn [Turn]
      # @return [Integer] the node's id
      def remember(htm, turn)
        htm.remember(turn.content, occurred_at: turn.time,
                                   metadata: { "speaker" => turn.speaker, "bench_turn" => turn.id, "bench_session" => turn.session_id })
      end

      # Asks one question as of its reference date. Only what recall
      # returned leaves this method.
      #
      # @param htm [HTM]
      # @param question [Question]
      # @param index [Hash{Integer => String}] node id => turn id
      # @return [Hash] id:, kind:, subset:, evidence:, ranked: (turn id of each
      #   result, best first), latency_ms:, tokens:, returned:, context:
      #   (what an answer may be made from: each result's date and content)
      def ask(htm, question, index)
        timeframe = ReferenceTime.timeframe(question.reference_date, phrase: question.time_phrase, mode: @settings.timeframe.to_sym)
        started = @clock.call
        results = htm.recall(question.text, strategy: :hybrid, limit: @settings.limit, raw: true, timeframe:)
        latency_ms = ((@clock.call - started) * 1000).round(2)
        row(question, results, index).merge(latency_ms:)
      end

      # @param question [Question]
      # @param results [Array<Hash>] recall's raw rows, best first
      # @param index [Hash{Integer => String}] node id => turn id
      # @return [Hash] the question's row, without its latency
      def row(question, results, index)
        { id: question.id, kind: question.kind, subset: question.subset, evidence: question.evidence,
          ranked: results.map { index[it["id"]] }, found_by: found_by(question, results, index),
          tokens: results.sum { it["token_count"].to_i }, returned: results.size,
          context: results.map { { "date" => it["occurred_at"]&.strftime("%Y-%m-%d"), "content" => it["content"] } } }
      end

      # @param question [Question]
      # @param results [Array<Hash>] recall's raw rows, best first
      # @param index [Hash{Integer => String}] node id => turn id
      # @return [Array<String>] the search sources that found an evidence turn
      #   among the results, sorted (a raw hybrid row names them in 'sources')
      def found_by(question, results, index)
        results.select { question.evidence.include?(index[it["id"]]) }.flat_map { Array(it["sources"]) }.uniq.sort
      end

      # @param row [Hash] a question's row
      # @param question [Question]
      # @return [Hash] the row, with answer:, verdict: and correct: in a tier-2
      #   run; logged without its context
      def answered(row, question)
        row = row.merge(@answering.call(question, row[:context])) if @answering
        @log.call(event: "question", **row.except(:context))
        row
      end
    end
  end
end
