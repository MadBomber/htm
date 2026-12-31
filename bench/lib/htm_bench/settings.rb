# frozen_string_literal: true

require_relative "metrics"

class HTM
  module Bench
    # What one run does. Two runs meant to be compared differ in exactly one
    # of these.
    #
    # @!attribute disabled_sources [Array<String>] Hybrid search sources left out
    #   (search.disabled_sources): fulltext, tags, vector, entities and any later one
    # @!attribute propositions [Boolean] Proposition extraction (proposition.enabled)
    # @!attribute proposition_tags [String] "each", "batch" or "inherit": how
    #   propositions get their tags (proposition.tag_mode)
    # @!attribute entities [Boolean] Entity extraction (entity.enabled)
    # @!attribute relationships [Boolean] The relationship walk (relationships.recall_enabled)
    # @!attribute rerank [Boolean] The rerank stage (rerank.enabled)
    # @!attribute diversity [Float] rerank.diversity
    # @!attribute embedding [String] "lexical" (deterministic, no model) or
    #   "configured" (the embedding model HTM is configured with)
    # @!attribute enrichment [String] "deterministic" (the corpus's keyword and
    #   name lists, sentences as propositions) or "configured" (the LLMs HTM is
    #   configured with)
    # @!attribute timeframe [String] "window" (a question's time phrase, as its
    #   dataset gives it, becomes recall's timeframe), "auto" (recall finds the time
    #   phrase in the question's text) or "bound" (only "up to the reference date")
    # @!attribute limit [Integer] How many results recall is asked for
    # @!attribute cutoffs [Array<Integer>] The k values of recall@k
    # @!attribute enrichment_model [String] "provider/model" that extracts tags,
    #   propositions and entities when enrichment is "configured"
    # @!attribute answer_model [String, nil] "provider/model" that answers (tier 2)
    # @!attribute judge_model [String, nil] "provider/model" that judges (tier 2)
    Settings = Data.define(:disabled_sources, :propositions, :proposition_tags, :entities, :relationships, :rerank, :diversity,
                           :embedding, :enrichment, :timeframe, :limit, :cutoffs, :enrichment_model, :answer_model, :judge_model) do
      # @param overrides [Hash] members that differ from DEFAULTS
      # @return [Settings] validated
      # @raise [ArgumentError] for a value that is not allowed
      def self.build(**overrides) = new(**SETTING_DEFAULTS, **overrides).validate!

      # @return [Settings] self
      # @raise [ArgumentError] naming every value that is not allowed
      def validate!
        wrong = { "embedding" => EMBEDDINGS.include?(embedding), "enrichment" => ENRICHMENTS.include?(enrichment),
                  "timeframe" => TIMEFRAMES.include?(timeframe), "diversity" => (0.0..1.0).cover?(diversity),
                  "proposition tags" => PROPOSITION_TAGS.include?(proposition_tags), "limit" => limit.is_a?(Integer) && limit.positive?,
                  "cutoffs" => cutoffs.any? && cutoffs.all? { it.is_a?(Integer) && it.positive? },
                  "answer and judge models (give both or neither)" => answer_model.nil? == judge_model.nil? }.reject { |_name, ok| ok }
        raise ArgumentError, "invalid bench settings: #{wrong.keys.join(', ')}" unless wrong.empty?

        self
      end

      # @return [Boolean] true when answers are generated and judged
      def tier2? = !answer_model.nil?

      # @return [Boolean] true when nothing in the run asks a model: the same numbers every time
      def deterministic? = embedding == "lexical" && enrichment == "deterministic" && !tier2?

      # @return [Hash{String => Object}] one flat entry per switch, as results
      #   store them: "source.NAME" for every known source and every disabled one
      def to_h
        sources = (KNOWN_SOURCES | disabled_sources).to_h { ["source.#{it}", !disabled_sources.include?(it)] }
        { **sources, "enrichment.propositions" => propositions, "proposition_tags" => proposition_tags,
          "enrichment.entities" => entities, "search.relationships" => relationships,
          "rerank" => rerank, "rerank.diversity" => diversity,
          "embedding" => embedding, "enrichment" => enrichment, "timeframe" => timeframe, "limit" => limit,
          "cutoffs" => cutoffs, "answer_model" => answer_model, "judge_model" => judge_model }
      end
    end

    # The hybrid search sources on by default. The relationship walk is off by
    # default and has a switch of its own; a later source is disabled by name
    # the same way
    KNOWN_SOURCES = %w[fulltext tags vector entities].freeze
    EMBEDDINGS = %w[lexical configured].freeze
    ENRICHMENTS = %w[deterministic configured].freeze
    PROPOSITION_TAGS = %w[each batch inherit].freeze
    TIMEFRAMES = %w[window auto bound].freeze

    # The model of --enrichment configured; --enrichment-model overrides it.
    # Set here, not in HTM's config, so a user config file cannot change it.
    DEFAULT_ENRICHMENT_MODEL = "claude_code/claude-haiku-5-5"

    # Tier-2 models used by --tier2; --answer-model and --judge-model override them
    DEFAULT_ANSWER_MODEL = "claude_code/claude-sonnet-5-5"
    DEFAULT_JUDGE_MODEL = "claude_code/claude-opus-5-5"

    # The baseline: every source on but the relationship walk, entities on, propositions off, nothing
    # that needs a model
    SETTING_DEFAULTS = {
      disabled_sources: [].freeze, propositions: false, proposition_tags: "each", entities: true, relationships: false,
      rerank: true, diversity: 0.0, embedding: "lexical", enrichment: "deterministic",
      timeframe: "window", limit: 10, cutoffs: Metrics::DEFAULT_KS,
      enrichment_model: DEFAULT_ENRICHMENT_MODEL,
      answer_model: nil, judge_model: nil
    }.freeze
  end
end
