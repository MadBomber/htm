# frozen_string_literal: true

require "date"
require "digest"
require "time"

class HTM
  module Bench
    # The kinds of question a corpus may hold (open_domain: an answer inferred
    # from what was said rather than stated, as LoCoMo has them)
    KINDS = %w[single_fact multi_session temporal knowledge_update entity abstention open_domain].freeze

    # What the harness runs: dated conversations and the questions asked
    # about them, ingested into one empty database. Every dataset adapter
    # (see Adapters) builds these; nothing else in the harness knows where
    # the data came from. A run of several corpora (LoCoMo's conversations)
    # runs each on its own and pools their questions.
    #
    # @!attribute name [String] Short name, stamped on results
    # @!attribute version [String] Version of the data
    # @!attribute description [String]
    # @!attribute sessions [Array<Session>] In the order they are ingested
    # @!attribute questions [Array<Question>]
    # @!attribute taxonomy [Hash{String => Array<String>}] tag => the words that
    #   mean it, for the deterministic tag extractor (may be empty)
    # @!attribute entities [Array<Hash>] { "name", "type", "aliases" } of the
    #   entities the conversations name, for the deterministic entity extractor
    #   (may be empty)
    # @!attribute fingerprint [String] SHA-256 of the data the corpus was built from
    # @!attribute left_out [Integer] Questions of the data the adapter could not use
    Corpus = Data.define(:name, :version, :description, :sessions, :questions, :taxonomy, :entities, :fingerprint,
                         :left_out) do
      # What a result says about corpora run one after another
      #
      # @param corpora [Array<Corpus>] at least one
      # @return [Hash] the one corpus's stamp, or the sums of several, with
      #   "subsets" (every subset their questions are in) and "sha256" (their
      #   common fingerprint, or one over all of them)
      def self.stamp(corpora) = pool_stamps(corpora.map(&:stamp))

      # What a result says about corpora whose results are pooled
      #
      # @param stamps [Array<Hash>] at least one (see #stamp), a pooled one among them
      # @return [Hash] see .stamp
      def self.pool_stamps(stamps)
        return stamps.first if stamps.one?

        prints = stamps.map { it["sha256"] }.uniq
        version = stamps.first["version"]
        { "name" => "#{version} (#{stamps.sum { it['subsets'].size }} corpora)", "version" => version,
          "description" => stamps.map { it["description"] }.uniq.join("; "),
          "sha256" => prints.one? ? prints.first : Digest::SHA256.hexdigest(prints.join),
          **%w[sessions turns questions left_out].to_h { |key| [key, stamps.sum { it[key] }] },
          "subsets" => stamps.flat_map { it["subsets"] },
          "kinds" => stamps.map { it["kinds"] }.reduce { |sum, kinds| sum.merge(kinds) { |_kind, a, b| a + b } } }
      end

      # @return [Array<Turn>] every turn, in ingest order
      def turns = sessions.flat_map(&:turns)

      # @return [Array<String>] the subsets its questions are in
      def subsets = questions.map(&:subset).uniq

      # @return [Hash] what a result says about the corpus
      def stamp
        { "name" => name, "version" => version, "description" => description, "sha256" => fingerprint, "sessions" => sessions.size,
          "turns" => turns.size, "questions" => questions.size, "left_out" => left_out, "subsets" => subsets,
          "kinds" => questions.map(&:kind).tally }
      end

      # @return [Array<String>] what is wrong with it; empty for a usable corpus
      def problems
        ids = turns.map(&:id)
        [*duplicates(ids, "turn id"), *duplicates(turns.map(&:content), "turn content"),
         *duplicates(questions.map(&:id), "question id"),
         *questions.flat_map { it.problems(ids) }]
      end

      # @return [Corpus] self
      # @raise [ArgumentError] naming every problem
      def validate!
        found = problems
        raise ArgumentError, "corpus #{name}: #{found.join('; ')}" unless found.empty?

        self
      end

      # @param values [Array]
      # @param what [String] what they are, for the message
      # @return [Array<String>] one problem per repeated value
      def duplicates(values, what) = values.tally.select { |_value, count| count > 1 }.keys.map { "duplicate #{what}: #{it}" }
    end

    # One conversation on one day
    #
    # @!attribute id [String]
    # @!attribute turns [Array<Turn>] In the order they were said
    Session = Data.define(:id, :turns)

    # One thing one speaker said
    #
    # @!attribute id [String] Unique in the corpus; what evidence names
    # @!attribute session_id [String]
    # @!attribute speaker [String]
    # @!attribute time [Time] When it was said: the node's occurred_at
    # @!attribute text [String]
    Turn = Data.define(:id, :session_id, :speaker, :time, :text) do
      # @return [String] what is remembered: the speaker, then what was said
      def content = "#{speaker}: #{text}"
    end

    # One question
    #
    # @!attribute id [String]
    # @!attribute kind [String] One of KINDS
    # @!attribute subset [String] The named subset it belongs to; results are
    #   also reported for each subset (a LoCoMo question's is its conversation)
    # @!attribute text [String] The question, as asked of recall
    # @!attribute reference_date [Date] The day it is asked: nothing later is visible
    # @!attribute time_phrase [String, nil] The relative time the question names
    #   ("last week"), when the dataset means it relative to reference_date; HTM resolves it
    # @!attribute answer [String] The expected answer; for an abstention question, that
    #   memory does not hold it
    # @!attribute evidence [Array<String>] Ids of the turns holding the answer; empty for abstention
    Question = Data.define(:id, :kind, :subset, :text, :reference_date, :time_phrase, :answer, :evidence) do
      # @return [Time] the last second of its reference date, UTC: recall's now:
      def asked_at = Time.utc(reference_date.year, reference_date.month, reference_date.day, 23, 59, 59)

      # @param mode [String] one of TIMEFRAMES (see Settings#timeframe)
      # @return [String, Symbol, nil] recall's timeframe: the time phrase, :auto, or
      #   nil, which leaves only what recall's now: excludes
      # @raise [KeyError] for an unknown mode
      def timeframe(mode) = { "window" => time_phrase, "auto" => :auto, "bound" => nil }.fetch(mode)

      # @return [Boolean] true when memory does not hold the answer
      def abstention? = kind == "abstention"

      # @param turn_ids [Array<String>] every turn id of the corpus
      # @return [Array<String>] what is wrong with the question
      def problems(turn_ids)
        unknown = evidence - turn_ids
        { "unknown kind #{kind.inspect}" => !KINDS.include?(kind),
          "evidence names unknown turns #{unknown.join(', ')}" => unknown.any?,
          "an abstention question has no evidence" => abstention? && evidence.any?,
          "needs evidence" => !abstention? && evidence.empty?,
          "needs an answer" => answer.to_s.strip.empty? }.filter_map { |message, wrong| "#{id}: #{message}" if wrong }
      end
    end
  end
end
