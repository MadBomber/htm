# frozen_string_literal: true

require "htm"
require_relative "answering"
require_relative "call_meter"
require_relative "corpus"
require_relative "deterministic"
require_relative "lexical_embedding"
require_relative "settings"
require_relative "tag_spread"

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

        # Runs a block with plain index scans off, so vector search reads the
        # exact nearest neighbours. The HNSW index is approximate and built
        # with random levels. On tables this small the planner picks it for
        # some questions and not others, depending on when autovacuum last ran,
        # so without this two runs of one corpus could rank differently. (The indexes
        # full-text search uses are read by bitmap scans, which stay on.)
        #
        # @yield with the setting in force on this thread's connection
        # @return [Object] what the block returns
        def exact_neighbours
          connection.synchronize do
            connection.run("SET enable_indexscan = off")
            yield.tap { connection.run("RESET enable_indexscan") }
          end
        end

        # @return [Integer] nodes in the database, deleted ones included
        def node_count = connection[:nodes].count

        # What ingest stored, counted once every job has finished
        #
        # @return [Hash{String => Integer}] "nodes", "propositions" (nodes
        #   extracted from another), "without_embedding", "tags", "node_tags",
        #   "most_common_tag_nodes" (see TagSpread), "entities", "node_entities"
        def stored
          db = connection
          { "nodes" => node_count,
            "propositions" => db[:node_links].where(kind: "derived_from").distinct.select(:from_node_id).count,
            "without_embedding" => db[:nodes].where(embedding: nil).count,
            "tags" => db[:tags].count, "node_tags" => db[:node_tags].count,
            "most_common_tag_nodes" => TagSpread.most_common_nodes(db),
            "entities" => db[:entities].count, "node_entities" => db[:node_entities].count }
        end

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
        # @param preceding [PrecedingTurns, nil] given to the configured
        #   proposition extractor
        # @return [Hash] the models the run uses (see .models)
        # @raise [ArgumentError] for a disabled source hybrid search does not have
        def apply(settings, corpus, preceding: nil)
          check_sources!(settings.disabled_sources)
          HTM.configure do |config|
            config.job.backend = :inline
            config.proposition.enabled = settings.propositions
            config.proposition.tag_mode = settings.proposition_tags.to_sym
            config.entity.enabled = settings.entities
            search_stages(config, settings)
            lexical_embedding(config) if settings.embedding == "lexical"
            deterministic_enrichment(config, corpus) if settings.enrichment == "deterministic"
            enrichment_model(config, settings.enrichment_model) if settings.enrichment == "configured"
            if preceding && settings.enrichment == "configured"
              config.proposition_extractor = preceding.wrap(PrecedingTurns.unwrap(config.proposition_extractor))
            end
          end
          models(settings)
        end

        # @param config [HTM::Config]
        # @param settings [Settings]
        # @return [void]
        def search_stages(config, settings)
          config.search.disabled_sources = settings.disabled_sources
          config.relationships.recall_enabled = settings.relationships
          config.rerank.enabled = settings.rerank
          config.rerank.diversity = settings.diversity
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
        # @param spec [String] "provider/model" for tags, propositions and entities
        # @return [void]
        # @raise [ArgumentError] unless spec names both
        def enrichment_model(config, spec)
          provider, model = Chat.parse(spec)
          [config.tag, config.proposition, config.entity].each do |section|
            section.provider = provider
            section.model = model
          end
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
        # @return [String] the embedding a run uses, with the prefixes it sends
        def embedding_model(settings, config)
          return LexicalEmbedding::NAME if settings.embedding == "lexical"

          name = "#{config.embedding_provider}/#{config.embedding_model}"
          prefixes = %i[document query].map { config.embedding_prefix(it) }
          prefixes.all?(&:empty?) ? name : "#{name} (prefixes #{prefixes.map(&:inspect).join(', ')})"
        end

        # @param config [HTM::Config]
        # @return [Hash{String => String}] "provider/model" of each LLM enrichment
        def configured_enrichment(config)
          { "tags" => "#{config.tag_provider}/#{config.tag_model}",
            "propositions" => "#{config.proposition_provider}/#{config.proposition_model} #{PrecedingTurns::NAME}",
            "entities" => "#{config.entity_provider}/#{config.entity_model}" }
        end
      end
    end

    # The turns said before the one being stored, in its session: what a
    # caller that has the conversation gives the proposition extractor as
    # its preceding context (HTM finds a preceding context only for a file
    # chunk; see HTM::PropositionContext). Ingest is in order and inline, so
    # the turn being stored is the one #at was last given.
    class PrecedingTurns
      NAME = "(with the session's preceding turns)"

      # The extractor a wrapped one wraps
      #
      # @param extractor [#call]
      # @return [#call] the inner extractor, or +extractor+ when it is not wrapped
      def self.unwrap(extractor) = extractor.respond_to?(:inner) ? extractor.inner : extractor

      # @param limit [Integer] most characters of preceding context, the
      #   end kept (proposition.context_limit)
      def initialize(limit: HTM.config.proposition_context_limit)
        @limit = limit
        @session = nil
        @earlier = []
        @text = ""
      end

      # @return [String] the preceding context of the turn last given to #at
      attr_reader :text

      # @param turn [Turn] the turn about to be stored
      # @return [String] the turns before it in its session, one per line
      def at(turn)
        @earlier = [] unless turn.session_id == @session
        @session = turn.session_id
        @text = @limit.positive? ? HTM::PropositionContext.tail(@earlier.join("\n"), @limit) : ""
        @earlier << turn.content
        @text
      end

      # @param extractor [#call] takes (text, context)
      # @return [Proc] the extractor, given the preceding turns when the
      #   context HTM found has none
      def wrap(extractor)
        preceding = self
        wrapped = lambda do |text, context = {}|
          given = context.to_h
          blank = given[:preceding_context].to_s.strip.empty? && given["preceding_context"].to_s.strip.empty?
          extractor.call(text, blank ? given.merge(preceding_context: preceding.text) : given)
        end
        wrapped.define_singleton_method(:inner) { extractor }
        wrapped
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
      #   run has the same settings), ingest: and questions: (each count and
      #   time summed)
      def self.pool(runs)
        { rows: runs.flat_map { it.fetch(:rows) }, models: runs.first.fetch(:models),
          ingest: sums(runs.map { it.fetch(:ingest) }), questions: sums(runs.map { it.fetch(:questions, {}) }) }
      end

      # @param stages [Array<Hash{String => Numeric}>]
      # @return [Hash{String => Numeric}] each key's values summed
      def self.sums(stages)
        stages.flat_map(&:keys).uniq.to_h do |key|
          total = stages.sum { it.fetch(key, 0) }
          [key, total.is_a?(Float) ? total.round(3) : total]
        end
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
      #   ("turns", "seconds", what was stored, see Database.stored, and the
      #   calls it took, see CallMeter) and
      #   questions: ("seconds" in all, "answering_seconds" of them in tier 2)
      # @raise [HTM::Error] when the database is not one a run may empty
      def call
        Database.require_benchable!
        Database.clear!
        @preceding = PrecedingTurns.new
        models = Configurator.apply(@settings, @corpus, preceding: @preceding)
        @log.call(event: "start", database: Database.name, corpus: @corpus.name, turns: @corpus.turns.size,
                  questions: @corpus.questions.size, settings: @settings.to_h, models:)
        htm = HTM.new(robot_name: "htm-bench")
        meter = CallMeter.new(clock: @clock)
        ingest = meter.measuring { ingest(htm) }
        index = TurnIndex.build(ingest[:node_turns], TurnIndex.derived_links)
        { **questions(htm, index), models:,
          ingest: { "turns" => ingest[:node_turns].size, "seconds" => ingest[:seconds], **Database.stored,
                    **meter.to_h } }
      ensure
        Database.clear! if Database.benchable?(Database.name)
      end

      # Asks every question
      #
      # @param htm [HTM]
      # @param index [Hash{Integer => String}] node id => turn id
      # @return [Hash] rows:, questions: ("seconds", "answering_seconds")
      def questions(htm, index)
        @answering_seconds = 0.0
        started = @clock.call
        rows = Database.exact_neighbours { @corpus.questions.map { answered(ask(htm, it, index), it) } }
        seconds = (@clock.call - started).round(3)
        @log.call(event: "asked", questions: rows.size, seconds:)
        { rows:, questions: { "seconds" => seconds, "answering_seconds" => @answering_seconds.round(3) } }
      end

      # Remembers every turn, in order, at its own time. With the inline job
      # backend each turn's jobs (embedding, tags, entities, propositions and
      # theirs) have finished when remember returns.
      #
      # @param htm [HTM]
      # @return [Hash] node_turns: (node id => turn id), seconds:
      def ingest(htm)
        started = @clock.call
        node_turns = @corpus.turns.to_h do |turn|
          @preceding&.at(turn)
          [stored(htm, turn), turn.id]
        end
        seconds = (@clock.call - started).round(3)
        Database.analyze!
        @log.call(event: "ingested", turns: node_turns.size, seconds:)
        { node_turns:, seconds: }
      end

      # Remembers one turn and logs that it, and its jobs, are done
      #
      # @param htm [HTM]
      # @param turn [Turn]
      # @return [Integer] the node's id
      def stored(htm, turn)
        started = @clock.call
        id = remember(htm, turn)
        @log.call(event: "turn", id: turn.id, seconds: (@clock.call - started).round(3))
        id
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
        timeframe = question.timeframe(@settings.timeframe)
        started = @clock.call
        results = htm.recall(question.text, strategy: :hybrid, limit: @settings.limit, raw: true, timeframe:, now: question.asked_at)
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
        if @answering
          started = @clock.call
          row = row.merge(@answering.call(question, row[:context]))
          @answering_seconds = (@answering_seconds || 0.0) + (@clock.call - started)
        end
        @log.call(event: "question", **row.except(:context))
        row
      end
    end
  end
end
