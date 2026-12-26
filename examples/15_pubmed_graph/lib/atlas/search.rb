# frozen_string_literal: true

require_relative 'reader'

module Atlas
  # One question asked of HTM three ways, with the reason for each place in
  # the answers. The page draws the three side by side.
  class Search
    # The quick ones first: hybrid search has a model read the question for tags
    STRATEGIES = %i[fulltext vector hybrid].freeze
    SCOPES     = %w[everything articles propositions].freeze
    LIMITS     = (3..30)
    # recall has no filter for tags. To keep one branch, this many are asked for and the others left out.
    WIDE       = 100
    # Who asks. Hybrid search has an instance of its own, so that one still waiting for the tag model
    # does not hold up the quick searches of the next question.
    ROBOTS     = Hash.new('Atlas Search').merge(hybrid: 'Atlas Hybrid Search').freeze

    # A request that cannot be searched for. Its message is for the page.
    class Refused < StandardError; end

    # What the page asked for, checked
    Request = Data.define(:query, :scope, :limit, :timeframe, :now, :entity, :entity_type, :branch, :prefer, :status, :min_confidence, :rerank) do
      # @param given [Hash{String => Object}] the request's JSON
      # @return [Request]
      # @raise [Refused]
      def self.from(given)
        text  = given.transform_values { it.is_a?(String) ? it.strip : it }.reject { |_, value| value.nil? || value == '' }
        query = text['q'].to_s
        words = %w[timeframe now entity entity_type branch status].find { text.key?(it) && !text[it].is_a?(String) }
        raise Refused, "\"#{words}\" is not text." if words
        raise Refused, 'Type what to look for.' if query.empty?
        raise Refused, 'That is too long to search for. Shorten it to 1,000 characters.' if query.size > 1000

        new(query:, scope: SCOPES.include?(text['scope']) ? text['scope'] : 'everything', limit: Integer(text['limit'] || 10, exception: false).to_i.clamp(LIMITS),
            timeframe: text['timeframe'], now: text['now'], entity: text['entity'], entity_type: text['entity_type'],
            branch: text['branch'], prefer: text['branch_mode'] == 'prefer', status: text['status'],
            min_confidence: text['min_confidence'], rerank: { 'on' => true, 'off' => false }[text['rerank']])
      end

      # @param strategy [Symbol]
      # @param data [Dataset] knows the entity a name stands for
      # @return [Hash] options for HTM#recall, without those that say nothing
      def options(strategy, data)
        {
          strategy:, limit: narrow? ? WIDE : limit, timeframe: timeframe == 'auto' ? :auto : timeframe, now:,
          entity: entity && (Search.entity_named(entity, data)&.id || entity), entity_type:, min_confidence:,
          **scoped, **preferring, rerank: (rerank if strategy == :hybrid && !preferring?)
        }.compact
      end

      # @return [Boolean] whether only one branch's memories are kept
      def narrow? = !branch.nil? && !prefer
      def preferring? = !branch.nil? && prefer

      private

      # Articles say where they are from; propositions are the only memories HTM extracted
      def scoped
        case scope
        when 'articles'     then { metadata: { 'source' => 'pubmed' }, status: }
        when 'propositions' then { status: 'extracted' }
        else { status: }
        end
      end

      # query_tags count only where relevance is scored
      def preferring = preferring? ? { with_relevance: true, query_tags: [branch] } : {}
    end

    # @param name [String] an entity's name or alias, in any case
    # @return [Dataset::Entity, nil] of several, the one in the most articles
    def self.entity_named(name, data)
      wanted = name.downcase
      data.entities.select { |entity| [entity.name, *entity.aliases].any? { it.downcase == wanted } }.max_by { it.article_ids.size }
    end

    # @param given [Hash{String => Object}] see Request.from
    # @param data [Dataset]
    # @param memory [#call] gets a strategy, yields the HTM to ask
    # @raise [Refused] also for a time, a status or a type HTM does not know
    def initialize(given, data, memory: Search.method(:memory))
      @request = Request.from(given)
      @data    = data
      @memory  = memory
      STRATEGIES.each { build(it) }
    end

    # What will be asked, before it is
    #
    # @return [Hash] searched: the question without its time phrase; from:, to: the time HTM read
    def plan
      timeframe, searched = build(:fulltext).search_scope
      spans = [timeframe].flatten.compact
      {
        query: @request.query, searched:, from: spans.map(&:begin).compact.min&.iso8601, to: spans.map(&:end).compact.max&.iso8601,
        limit: @request.limit, relevance: @request.preferring?, narrowed: @request.narrow?, unknown_entity:, call: call_text
      }
    end

    # Asks HTM one way
    #
    # @param strategy [Symbol] one of STRATEGIES
    # @return [Hash] strategy:, ms:, found: the rows as the page needs them, or error:
    def column(strategy)
      @memory.call(strategy) do |htm|
        started = clock
        rows    = htm.recall(@request.query, explain: true, raw: true, **@request.options(strategy, @data))
        { strategy:, ms: elapsed(started), found: present(rows) }
      end
    rescue StandardError => e
      HTM.logger.warn "Atlas: #{strategy} search: #{e.class}: #{e.message}"
      { strategy:, ms: nil, found: [], error: self.class.trouble(e) }
    end

    # @param rows [Array<Hash>] raw explained rows of a recall, the best first
    # @return [Array<Hash>]
    def present(rows)
      rows = rows.select { in_branch?(it['id']) } if @request.narrow?
      rows.filter_map { found(it) }.first(@request.limit)
    end

    class << self
      # What a recall finds counts as accessed, and the recall is logged
      def memory(strategy, &) = Memory.with(ROBOTS[strategy], &)

      # @return [String] what is missing, in words the page can show
      def trouble(error, config = HTM.config)
        embedding, tag = config.embedding.model, config.tag.model
        case error
        when HTM::EmbeddingError          then "The embedding model does not answer, and this search needs it. Load #{embedding} in LM Studio, then search again."
        when HTM::TagError                then "The model that reads your question for tags does not answer. Load #{tag} in LM Studio, then search again."
        when HTM::CircuitBreakerOpenError then "A model this search needs did not answer several times, so HTM waits a minute before it asks again. It needs #{embedding} and, for the hybrid search, #{tag}."
        else "HTM could not search: #{error.message}"
        end
      end

      # What the filters offer
      #
      # @param labels [#call] gets paths, gives { path => { label: } } for those MeSH has a name for
      # @return [Hash]
      def choices(data, config: HTM.config, labels: Reader::Facts.method(:terms))
        {
          entity_types: data.entities.map(&:type).tally.sort_by { |type, count| [-count, type] }, branches: named(branches(data), labels),
          entities: data.entities.sort_by { [-it.article_ids.size, it.name] }.map(&:name),
          rerank: { on: config.rerank_enabled == true, scorer: !config.reranker.nil?, bound: config.rerank.max_adjustment },
          embedding: config.embedding.model, tag_model: config.tag.model
        }
      end

      # @return [Array<Hash>] the branches, called what MeSH calls them
      def named(branches, labels)
        terms = labels.call(branches.map { it[:path] })
        branches.map { it.merge(label: terms.dig(it[:path], :label) || it[:label]) }
      end

      # The first two levels of the MeSH tree, those that several articles are in
      #
      # @return [Array<Hash>] path:, label:, level:, articles:, in the order of the tree
      def branches(data, least: 3)
        found = Hash.new { |hash, key| hash[key] = [] }
        data.tags.select(&:mesh).each { |tag| (1..[2, tag.levels.size].min).each { found[tag.levels.first(it).join(':')] |= tag.article_ids } }
        found.select { |_, ids| ids.size >= least }.sort_by { |path, _| path.split(':') }
             .map { |path, ids| { path:, label: path[/[^:]+\z/].tr('-', ' ').capitalize, level: path.count(':') + 1, articles: ids.size } }
      end
    end

    private

    # HTM's own reading of the options: it says what is wrong with them
    def build(strategy)
      HTM::RecallQuery.build(@request.query, explain: true, **@request.options(strategy, @data)).tap(&:search_scope)
    rescue HTM::Error, ArgumentError => e
      raise Refused, "HTM cannot read this: #{e.message}"
    end

    def unknown_entity = (@request.entity if @request.entity && !self.class.entity_named(@request.entity, @data))

    # @return [String] the Ruby that asks the same
    def call_text
      options = @request.options(:hybrid, @data).map { |name, value| "#{name}: #{value.inspect}" }
      "htm.recall(#{[@request.query.inspect, *options, 'explain: true'].join(', ')})"
    end

    def in_branch?(id)
      article = @data.article_of(id) or return false
      article.tag_ids.any? { |tag| (name = @data.tag(tag).name) == @request.branch || name.start_with?("#{@request.branch}:") }
    end

    # @return [Hash, nil] nil for a memory that is no article's, or came after the articles were read
    def found(row)
      id      = row['id']
      article = @data.article_of(id) or return
      explain = row['explain'].to_h
      {
        id:, kind: @data.article(id) ? 'article' : 'proposition', text: @data.article(id)&.title || @data.proposition(id).text,
        article_id: article.id, title: article.title, year: article.year, journal: article.journal, match: row['match_type'],
        searches: explain['searches'].to_h.transform_values { |one| { rank: one['rank'], score: one['score']&.to_f&.round(4), points: one['rrf_term']&.*(1000)&.round(2) } },
        points: explain['rrf_score']&.*(1000)&.round(2), relevance: row['relevance']&.to_f&.round(2),
        adjusted: row['rerank_factor']&.then { ((it - 1) * 100).round(1) }, stands_for: Array(row['collapsed']).map { it['id'] }
      }
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    def elapsed(started) = ((clock - started) * 1000).round
  end
end
