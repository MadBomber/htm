# frozen_string_literal: true

class HTM
  # A caller's confirmation of a destructive operation. Only the Symbol
  # :confirmed confirms; anything else (nil, false, true, "confirmed") does not.
  Confirmation = Data.define(:value) do
    # @return [Boolean] true when value is :confirmed
    def confirmed? = value == :confirmed

    # @param message [String] Error message when not confirmed
    # @raise [ArgumentError] unless confirmed
    def require!(message)
      raise ArgumentError, message unless confirmed?
    end
  end

  # The keyword arguments HTM.new was given
  Settings = Data.define(
    :working_memory_size, :robot_name, :db_config, :db_cache_size, :db_cache_ttl
  ) do
    # @return [String] The given robot name, or a generated one
    def robot_name_or_generated = robot_name || "robot_#{SecureRandom.uuid[0..7]}"

    # @return [Hash] The given database config, or HTM::Database.default_config
    def db_config_or_default = db_config || HTM::Database.default_config

    # @return [HTM::LongTermMemory] Long-term memory built from these settings
    def build_long_term_memory
      HTM::LongTermMemory.new(db_config_or_default, cache_size: db_cache_size, cache_ttl: db_cache_ttl)
    end
  end

  # How HTM#forget and HTM#forget_content remove a node: soft (recoverable)
  # by default, or permanently with soft: false and confirm: :confirmed.
  Deletion = Data.define(:soft, :confirm) do
    # @param soft [Boolean] Soft (recoverable) delete when true
    # @param confirm [Symbol, nil] :confirmed to allow a permanent delete
    # @return [Deletion]
    # @raise [ArgumentError] for a permanent deletion without confirm: :confirmed
    def self.build(soft:, confirm:) = new(soft:, confirm:).tap(&:authorize!)

    # @return [Boolean] true for a permanent deletion
    def permanent? = !soft

    # @raise [ArgumentError] for a permanent deletion without confirm: :confirmed
    def authorize!
      return unless permanent?

      Confirmation.new(confirm).require!("Permanent deletion requires confirm: :confirmed")
    end
  end

  # The topic and keyword arguments HTM#recall was given. Knows which
  # LongTermMemory search to run and with what.
  RecallQuery = Data.define(
    :topic, :timeframe, :limit, :strategy, :with_relevance, :query_tags, :raw, :metadata, :time_axis, :as_of
  ) do
    # @param topic [String] Topic to search for
    # @param options [Hash] Keyword options given to HTM#recall
    # @return [RecallQuery]
    # @raise [ValidationError] for an invalid option value
    # @raise [ArgumentError] for an unknown option
    def self.build(topic, time_axis: :event, as_of: nil, **)
      new(topic:, time_axis: InputValidator.time_axis!(time_axis), as_of: InputValidator.time!(as_of, 'as_of'), **)
        .tap(&:validate!)
    end

    # @raise [ValidationError] for an invalid option value
    def validate!
      InputValidator.timeframe!(timeframe)
      InputValidator.positive_integer!(limit, "limit")
      InputValidator.recall_strategy!(strategy)
      InputValidator.array!(query_tags, "query_tags")
      InputValidator.metadata!(metadata)
    end

    # @return [Boolean] true for strategies that need a query embedding
    def semantic? = %i[vector hybrid].include?(strategy)

    # @return [Module, nil] HTM for semantic strategies, otherwise nil
    def embedding_service = semantic? ? HTM : nil

    # @return [Symbol] LongTermMemory method that runs this query
    def search_method
      return :search_with_relevance if with_relevance

      { vector: :search, fulltext: :search_fulltext, hybrid: :search_hybrid }.fetch(strategy)
    end

    # Normalized timeframe and the text to search for. With timeframe: :auto
    # the timeframe is extracted from the topic and removed from the query.
    #
    # @return [Array(Object, String)] [timeframe, query]
    def search_scope
      return [HTM::Timeframe.normalize(timeframe), topic] unless timeframe == :auto

      extracted = HTM::Timeframe.normalize(:auto, query: topic)
      [extracted.timeframe, extracted.query]
    end

    # @return [Hash] Keyword arguments for {#search_method}
    def search_kwargs
      normalized_timeframe, query = search_scope
      base = { query:, limit:, filters: SearchFilters.build(timeframe: normalized_timeframe, metadata:, time_axis:, as_of:) }
      return base.merge(query_tags:, embedding_service:) if with_relevance

      semantic? ? base.merge(embedding_service:) : base
    end

    # Runs the search
    #
    # @param long_term_memory [HTM::LongTermMemory]
    # @return [Array<Hash>] Matching nodes
    def search(long_term_memory) = long_term_memory.public_send(search_method, **search_kwargs)

    # @param nodes [Array<Hash>] Nodes found by {#search}
    # @return [Array<Hash>, Array<String>] The nodes when raw, otherwise their content
    def present(nodes) = raw ? nodes : nodes.map { it['content'] }
  end
end
