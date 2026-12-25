# frozen_string_literal: true

class HTM
  # RecallQuery's fields: HTM#recall's topic and options (the class is below)
  RecallQuery = Data.define(
    :topic, :timeframe, :limit, :strategy, :with_relevance, :query_tags, :raw, :metadata, :time_axis, :as_of,
    :include_history, :status, :min_confidence, :entity, :entities, :entity_match, :entity_type, :explain,
    :rerank, :now, :namespace, :session
  )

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
    :working_memory_size, :robot_name, :db_config, :db_cache_size, :db_cache_ttl, :namespace, :session
  ) do
    def initialize(namespace: nil, session: nil, **settings) = super

    # @return [Settings] with a robot name and a valid namespace, the current one when none was given
    # @raise [HTM::ValidationError] for an invalid namespace or session
    def checked
      with(robot_name: robot_name_or_generated, namespace: HTM::Namespace.chosen(namespace), session: InputValidator.session!(session))
    end

    # @return [String] The given robot name, or a generated one
    def robot_name_or_generated = robot_name || "robot_#{SecureRandom.uuid[0..7]}"

    # @return [Hash] The given database config, or HTM::Database.default_config
    def db_config_or_default = db_config || HTM::Database.default_config

    # @return [HTM::LongTermMemory] Long-term memory built from these settings
    def build_long_term_memory
      HTM::LongTermMemory.new(db_config_or_default, cache_size: db_cache_size, cache_ttl: db_cache_ttl, namespace:)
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
  class RecallQuery
    # HTM#recall's options and their defaults
    DEFAULTS = {
      timeframe: nil, limit: 20, strategy: :fulltext, with_relevance: false, query_tags: [].freeze, raw: false,
      metadata: {}.freeze, time_axis: :event, as_of: nil, include_history: false, status: nil, min_confidence: nil,
      entity: nil, entities: nil, entity_match: :any, entity_type: nil, explain: false, rerank: nil,
      now: nil, namespace: nil, session: nil
    }.freeze

    # @param topic [String] Topic to search for
    # @param options [Hash] Keyword options given to HTM#recall (see DEFAULTS)
    # @return [RecallQuery]
    # @raise [ValidationError] for an invalid option value
    # @raise [ArgumentError] for an unknown option
    def self.build(topic, **options)
      unknown = options.keys - DEFAULTS.keys
      raise ArgumentError, "unknown recall option(s): #{unknown.join(', ')}" if unknown.any?

      given = DEFAULTS.merge(options)
      new(topic:, **given, **checked(given)).tap(&:validate!)
    end

    # The options whose values are normalized as they are checked
    #
    # @param given [Hash] every recall option (see DEFAULTS)
    # @return [Hash] time_axis:, as_of:, include_history:, status:, min_confidence:, entity_match:,
    #   entity_type:, rerank: (nil when not given), now: (a Time), explain:,
    #   and raw: (true with explain: only a node hash can carry the explanation)
    # @raise [ValidationError] for an invalid value
    def self.checked(given)
      explain = InputValidator.boolean!(given[:explain], 'explain')
      {
        time_axis: InputValidator.time_axis!(given[:time_axis]), as_of: InputValidator.time!(given[:as_of], 'as_of'),
        include_history: given[:include_history] == true, status: HTM::Epistemics.statuses!(given[:status]),
        min_confidence: HTM::Epistemics.confidence!(given[:min_confidence], 'min_confidence'),
        entity_match: HTM::EntityScope.match!(given[:entity_match]), entity_type: HTM::EntityScope.types!(given[:entity_type]),
        rerank: given[:rerank]&.then { InputValidator.boolean!(it, 'rerank') },
        now: InputValidator.time!(given[:now], 'now')&.to_time,
        namespace: HTM::Namespace.reads!(given[:namespace]), session: InputValidator.sessions!(given[:session]),
        explain:, raw: explain || given[:raw]
      }
    end

    # @raise [ValidationError] for an invalid option value
    def validate!
      InputValidator.timeframe!(timeframe)
      InputValidator.positive_integer!(limit, "limit")
      InputValidator.recall_strategy!(strategy)
      InputValidator.array!(query_tags, "query_tags")
      InputValidator.metadata!(metadata)
      InputValidator.array!(Array(entities), "entities")
      raise ValidationError, "rerank: true needs strategy: :hybrid, without with_relevance" if rerank && !fused?
    end

    # @return [Boolean] true for strategies that need a query embedding
    def semantic? = %i[vector hybrid].include?(strategy)

    # @return [Boolean] true when hybrid search orders the results
    def fused? = strategy == :hybrid && !with_relevance

    # @return [Module, nil] HTM for semantic strategies, otherwise nil
    def embedding_service = semantic? ? HTM : nil

    # @return [Symbol] LongTermMemory method that runs this query
    def search_method
      return :search_with_relevance if with_relevance

      { vector: :search, fulltext: :search_fulltext, hybrid: :search_hybrid }.fetch(strategy)
    end

    # Normalized timeframe and the text to search for. With timeframe: :auto
    # the timeframe is extracted from the topic and removed from the query.
    # Relative expressions are measured from +now+, else from the current time.
    #
    # @return [Array(Object, String)] [timeframe, query]
    def search_scope
      moment = now || Time.now
      return [HTM::Timeframe.normalize(timeframe, now: moment), topic] unless timeframe == :auto

      extracted = HTM::Timeframe.normalize(:auto, query: topic, now: moment)
      [extracted.timeframe, extracted.query]
    end

    # @param normalized_timeframe [Range, Array<Range>, nil] see {#search_scope}
    # @return [Hash] now: and not_after:, the latest time a node may have: +now+
    #   unless the caller gave a timeframe, which then decides alone
    def clock_filters(normalized_timeframe)
      { now:, not_after: (now if timeframe == :auto || normalized_timeframe.nil?) }
    end

    # @return [Hash] Keyword arguments for {#search_method}
    def search_kwargs
      normalized_timeframe, query = search_scope
      filters = SearchFilters.build(timeframe: normalized_timeframe, metadata:, time_axis:, as_of:, statuses: status,
                                    min_confidence:, session:, **clock_filters(normalized_timeframe), **entity_filters)
      base = { query:, limit:, filters:, **explain_kwargs }
      return base.merge(query_tags:, embedding_service:) if with_relevance

      base = base.merge(reranker: HTM::LongTermMemory::Reranker.for(rerank)) if fused?
      semantic? ? base.merge(embedding_service:) : base
    end

    # @return [Hash] explain: true when the results are to be explained, else
    #   nothing: a search that is not explained is called as it always was
    def explain_kwargs = explain ? { explain: true } : {}

    # @return [Hash] the entity filters: entity:, entities:, entity_match:, entity_type:
    def entity_filters = { entity:, entities:, entity_match:, entity_type: }

    # Runs the block with the namespaces this recall reads
    #
    # @return [Object] what the block returns
    def in_scope(&) = HTM::Namespace.reading(namespace, &)

    # Runs the search
    #
    # @param long_term_memory [HTM::LongTermMemory]
    # @return [Array<Hash>] Matching nodes
    def search(long_term_memory) = in_scope { long_term_memory.public_send(search_method, **search_kwargs) }

    # The nodes as recall returns them: with the states they replaced and,
    # for raw results, how each is known (see #with_history and #annotate)
    #
    # @param nodes [Array<Hash>] Nodes found by {#search}
    # @return [Array<Hash>]
    def complete(nodes) = in_scope { annotate(with_history(nodes)) }

    # @param nodes [Array<Hash>] Nodes found by {#search}
    # @return [Array<Hash>] the nodes with epistemic_status, confidence,
    #   evidence and conflicts (raw results only; see HTM::Epistemics.annotate),
    #   and with their namespace when another one than the caller's was read
    def annotate(nodes)
      return nodes unless raw

      annotated = HTM::Epistemics.annotate(nodes)
      namespace ? name_namespaces(annotated) : annotated
    end

    # @param nodes [Array<Hash>]
    # @return [Array<Hash>] the nodes, each with the 'namespace' it is in
    def name_namespaces(nodes)
      names = HTM::Models::Node.with_deleted.with_ids(nodes.map { node_id(it) }).select_hash(:id, :namespace)
      nodes.map { it.merge('namespace' => names[node_id(it)]) }
    end

    # @param row [Hash]
    # @return [Integer]
    def node_id(row) = row['id'].to_i

    # @param nodes [Array<Hash>] Nodes found by {#search}
    # @return [Array<Hash>] the nodes, each followed by the states it
    #   replaced when include_history is set (see HTM::Timeline.with_history)
    def with_history(nodes) = include_history ? HTM::Timeline.with_history(nodes) : nodes

    # @param nodes [Array<Hash>] Nodes found by {#search} (and {#with_history})
    # @return [Array<Hash>, Array<String>] The nodes when raw, otherwise their
    #   content, an earlier state prefixed with its history note
    def present(nodes) = raw ? nodes : nodes.map { [it['history_note'], it['content']].compact.join(' ') }

    # Options the recall log does not keep as filters: the topic and the
    # strategy have columns of their own, raw and explain only shape the answer
    UNLOGGED = %i[topic strategy raw explain].freeze

    # @return [Hash] the options that narrowed or reordered this recall: those
    #   that were set (see .unset?)
    def log_filters = to_h.except(*UNLOGGED).reject { |name, value| self.class.unset?(name, value) }

    # @param name [Symbol] a recall option
    # @param value [Object] its value in a query
    # @return [Boolean] true when the value is the option's default, nil or
    #   empty (a filter normalized to "none", like entity_type: [])
    def self.unset?(name, value) = value == DEFAULTS[name] || value.nil? || [[], {}].include?(value)

    # Writes this recall to the recall log; nothing at all while the log is off
    #
    # @param nodes [Array<Hash>] the nodes this recall returns (before {#present})
    # @param robot_id [Integer] the robot recalling
    # @return [HTM::Models::RecallLog, nil] the row written, if any (see HTM::RecallLog.record)
    def log(nodes, robot_id:)
      return unless HTM::RecallLog.enabled?

      HTM::RecallLog.record(query: topic, strategy:, filters: log_filters, robot_id:, rows: nodes)
    end
  end
end
