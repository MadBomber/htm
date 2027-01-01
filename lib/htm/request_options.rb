# frozen_string_literal: true

class HTM
  # RecallQuery's fields: HTM#recall's topic and options (the class is below)
  RecallQuery = Data.define(
    :topic, :timeframe, :limit, :strategy, :with_relevance, :query_tags, :raw, :metadata, :time_axis, :as_of,
    :include_history, :status, :min_confidence, :entity, :entities, :entity_match, :entity_type, :explain,
    :rerank, :now, :namespace, :session, :tags, :tag_match, :sources, :observe, :offset, :distinct, :embedding_service, :node_ids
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
      now: nil, namespace: nil, session: nil, tags: [].freeze, tag_match: :any, sources: nil, observe: true, offset: 0,
      distinct: nil, embedding_service: nil, node_ids: nil
    }.freeze

    # The options that leave memories out, whatever the topic
    FILTERS = %i[timeframe metadata as_of status min_confidence entity entities entity_type session tags distinct node_ids].freeze

    # @param topic [String, nil] Topic to search for; nil or blank to let the filters alone decide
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
    #   entity_type:, rerank: (nil when not given), now: (a Time), tags:, tag_match:, sources:, offset:, distinct:,
    #   embedding_service:, node_ids:, explain:, and raw: (true with explain: only a node hash can carry the explanation)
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
        tags: given[:tags] || [], tag_match: HTM::EntityScope.match!(given[:tag_match], 'tag_match'),
        sources: given[:sources]&.then { InputValidator.search_sources!(it) },
        offset: InputValidator.offset!(given[:offset]), distinct: InputValidator.distinct!(given[:distinct]),
        embedding_service: InputValidator.embedding_service!(given[:embedding_service]),
        **checked_scope(given), explain:, raw: explain || given[:raw]
      }
    end

    # The part of .checked that says among which memories to look
    #
    # @param given [Hash] every recall option (see DEFAULTS)
    # @return [Hash] namespace:, session: and node_ids:
    # @raise [ValidationError] for an invalid value
    def self.checked_scope(given)
      { namespace: HTM::Namespace.reads!(given[:namespace]), session: InputValidator.sessions!(given[:session]),
        node_ids: InputValidator.chosen_nodes!(given[:node_ids]) }
    end

    # @raise [ValidationError] for an invalid option value
    def validate!
      InputValidator.timeframe!(timeframe)
      InputValidator.positive_integer!(limit, "limit")
      InputValidator.recall_strategy!(strategy)
      InputValidator.array!(query_tags, "query_tags")
      InputValidator.metadata_filter!(metadata)
      InputValidator.tags!(tags)
      InputValidator.boolean!(observe, 'observe')
      InputValidator.array!(Array(entities), "entities")
      validate_fusion!
      validate_topic_and_page!
    end

    # @raise [ValidationError] for timeframe: :auto without a topic, a page of results scored with_relevance, or
    #   earlier states beside documents: they would be more results than the limit, of documents already listed
    def validate_topic_and_page!
      raise ValidationError, 'timeframe: :auto reads the topic, so it needs one' if timeframe == :auto && topic.nil?
      raise ValidationError, 'offset does not work with with_relevance' if with_relevance && offset.positive?
      raise ValidationError, 'include_history does not work with distinct' if include_history && distinct
    end

    # @param text [String, nil]
    # @return [Boolean]
    def self.blank?(text) = text.to_s.strip.empty?

    # @raise [ValidationError] for an option of hybrid search given to another search
    def validate_fusion!
      return if fused?

      option = { 'rerank: true' => rerank, 'sources' => sources }.compact.reject { |_name, value| value == false }.keys.first
      raise ValidationError, "#{option} needs strategy: :hybrid, without with_relevance" if option
    end

    # Whether there is anything to look for. An empty search box (a blank
    # topic) without a filter finds nothing; without any topic it is a mistake.
    #
    # @return [Boolean]
    # @raise [ValidationError] for a recall that names neither a topic nor a filter
    def narrowed?
      return true unless wordless?

      kind  = self.class
      given = to_h.slice(*FILTERS)
      given = given.except(:timeframe) if kind.blank?(topic) && timeframe == :auto
      return true unless given.all? { |name, value| kind.unset?(name, value) }
      return false if topic

      raise ValidationError, "recall needs a topic or a filter (#{FILTERS.join(', ')})"
    end

    # @return [Boolean] true when there is nothing to search for but what the filters
    #   say: no topic, or one that held only the time phrase timeframe: :auto read out of it
    def wordless? = self.class.blank?(timeframe == :auto ? search_scope.last : topic)

    # @return [Boolean] true for strategies that need a query embedding
    def semantic? = %i[vector hybrid].include?(strategy)

    # @return [Boolean] true when hybrid search orders the results
    def fused? = strategy == :hybrid && !with_relevance

    # @return [Object, nil] the option as it was given
    alias given_embedding_service embedding_service

    # @return [Object, nil] what embeds the topic for semantic strategies: the
    #   caller's embedding_service, else HTM; otherwise nil
    def embedding_service = semantic? ? given_embedding_service || HTM : nil

    # @return [Symbol] LongTermMemory method that runs this query
    def search_method
      return :search_with_relevance if with_relevance
      return :browse if wordless?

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

      return [nil, topic] if self.class.blank?(topic)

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
      query, filters = scoped_filters
      base = { query:, limit:, filters:, **paging_kwargs, **explain_kwargs }
      return base.merge(query_tags:, embedding_service:) if with_relevance
      return base.except(:query) unless query

      base = base.merge(reranker: HTM::LongTermMemory::Reranker.for(rerank), **sources_kwargs) if fused?
      semantic? ? base.merge(embedding_service:) : base
    end

    # @return [Array(String, SearchFilters)] the text to search for (nil when wordless) and the filters
    def scoped_filters
      normalized_timeframe, query = search_scope
      filters = SearchFilters.build(timeframe: normalized_timeframe, metadata:, time_axis:, as_of:, statuses: status,
                                    min_confidence:, session:, tags:, tag_match:, distinct:, node_ids:,
                                    **clock_filters(normalized_timeframe), **entity_filters)
      [(query unless self.class.blank?(query)), filters]
    end

    # @return [Hash] sources: when the caller chose the searches hybrid search fuses, else nothing
    def sources_kwargs = sources ? { sources: } : {}

    # @return [Hash] offset: when there are results to skip, else nothing
    def paging_kwargs = offset.positive? ? { offset: } : {}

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
    # @raise [ValidationError] for neither a topic nor a filter
    def search(long_term_memory)
      return [] unless narrowed?

      in_scope { observing(long_term_memory) { long_term_memory.public_send(search_method, **search_kwargs) } }
    end

    # Runs the block, leaving the access counts alone when observe is false
    #
    # @param long_term_memory [HTM::LongTermMemory]
    # @return [Object] what the block returns
    def observing(long_term_memory, &) = observe ? yield : long_term_memory.unobserved(&)

    # The nodes as recall returns them: with the states they replaced and,
    # for raw results, how each is known (see #with_history and #annotate)
    #
    # @param nodes [Array<Hash>] Nodes found by {#search}
    # @return [Array<Hash>]
    def complete(nodes) = in_scope { annotate(with_history(nodes)) }

    # @param nodes [Array<Hash>] Nodes found by {#search}
    # @param robot_id [Integer] who asked, for the recall log
    # @return [Array<Hash>] what {#complete} gives, after logging it (see {#log})
    def complete_and_log(nodes, robot_id:) = complete(nodes).tap { log(it, robot_id:) }

    # @param nodes [Array<Hash>] Nodes found by {#search}
    # @return [Array<Hash>] the nodes with epistemic_status, confidence,
    #   evidence and conflicts (raw results only; see HTM::Epistemics.annotate),
    #   and with their namespace when another one than the caller's was read
    def annotate(nodes)
      return nodes unless raw

      annotated = HTM::Epistemics.annotate(nodes)
      namespace ? annotated : annotated.map { it.except('namespace') }
    end

    # @param nodes [Array<Hash>] Nodes found by {#search}
    # @return [Array<Hash>] the nodes, each followed by the states it
    #   replaced when include_history is set (see HTM::Timeline.with_history)
    def with_history(nodes) = include_history ? HTM::Timeline.with_history(nodes) : nodes

    # @param nodes [Array<Hash>] Nodes found by {#search} (and {#with_history})
    # @return [Array<Hash>, Array<String>] The nodes when raw, otherwise their
    #   content, an earlier state prefixed with its history note
    def present(nodes) = raw ? nodes : nodes.map { it.values_at('history_note', 'content').compact.join(' ') }

    # Options the recall log does not keep as filters: the topic and the
    # strategy have columns of their own, raw and explain only shape the
    # answer, and what embedded the topic does not change it
    UNLOGGED = %i[topic strategy raw explain embedding_service].freeze

    # @return [Hash] the options that narrowed or reordered this recall: those
    #   that were set (see .unset?). Of node_ids, which can be thousands, only the count.
    def log_filters
      set = to_h.except(*UNLOGGED).reject { |name, value| self.class.unset?(name, value) }
      node_ids ? set.merge(node_ids: { count: node_ids.size }) : set
    end

    # @param name [Symbol] a recall option
    # @param value [Object] its value in a query
    # @return [Boolean] true when the value is the option's default, nil or
    #   empty (a filter normalized to "none", like entity_type: []). An empty
    #   node_ids is a filter: it keeps no memory.
    def self.unset?(name, value) = value == DEFAULTS[name] || value.nil? || (name != :node_ids && [[], {}].include?(value))

    # Writes this recall to the recall log; nothing at all while the log is off
    # or when the recall only looks (observe: false)
    #
    # @param nodes [Array<Hash>] the nodes this recall returns (before {#present})
    # @param robot_id [Integer] the robot recalling
    # @return [HTM::Models::RecallLog, nil] the row written, if any (see HTM::RecallLog.record)
    def log(nodes, robot_id:)
      return unless observe && HTM::RecallLog.enabled?

      HTM::RecallLog.record(query: topic, strategy:, filters: log_filters, robot_id:, rows: nodes)
    end
  end
end
