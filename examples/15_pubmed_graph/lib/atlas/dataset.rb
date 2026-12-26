# frozen_string_literal: true

module Atlas
  # Everything the views show, read once and kept: articles, propositions,
  # entities, tags and topics, linked by id. Nothing here changes the database.
  #
  # Ids are database ids throughout, except a topic's, which is its position.
  class Dataset
    Article     = Data.define(:id, :pmid, :title, :abstract, :date, :journal, :authors, :doi, :pmcid, :url,
                              :topic, :entity_ids, :tag_ids, :proposition_ids) do
      def year = date&.year
    end
    Proposition = Data.define(:id, :text, :article_id, :entity_ids)
    Entity      = Data.define(:id, :name, :type, :aliases, :article_ids, :proposition_ids)
    # mesh: whether it is a MeSH heading; name is the whole path ("diseases:...:down-syndrome")
    Tag         = Data.define(:id, :name, :mesh, :article_ids) do
      def levels = name.split(':')
      def label = levels.last.tr('-', ' ')
    end
    Topic       = Data.define(:id, :name, :article_ids)

    @guard = Mutex.new

    class << self
      # @return [Dataset] read on first use
      def current = @guard.synchronize { @current ||= read }

      # Reads the database again
      # @return [Dataset]
      def reload!
        fresh = read
        @guard.synchronize { @current = fresh }
      end

      # @return [Dataset]
      def read(db = HTM.db) = new(PubmedGraph.rows(db))
    end

    attr_reader :rows, :graph, :read_at

    # @param rows [Hash{Symbol => Array<Hash>}] see PubmedGraph.rows
    def initialize(rows)
      @rows    = rows
      @read_at = Time.now
      @merged  = PubmedGraph.merges(rows[:entities])
      @graph   = PubmedGraph.build(rows).then { |graph| graph.merge(PubmedClusters.build(graph)) }.freeze
      index
    end

    def articles     = @articles.values
    def propositions = @propositions.values
    def entities     = @entities.values
    def tags         = @tags.values
    def topics       = @topics

    # @return [Article, nil]; the same goes for the others
    def article(id)     = @articles[id.to_i]
    def proposition(id) = @propositions[id.to_i]
    def tag(id)         = @tags[id.to_i]
    def topic(id)       = (id.to_i if id)&.then { it.negative? ? nil : @topics[it] }

    # @param id [Integer] one merged into another entity gives that one
    # @return [Entity, nil]
    def entity(id) = @entities[PubmedGraph.survivor(id.to_i, @merged)]

    # @param node_id [Integer] an article's or a proposition's
    # @return [Article, nil]
    def article_of(node_id) = article(node_id) || proposition(node_id)&.then { article(it.article_id) }

    private

    def index
      points   = @graph[:points]
      topic_of = points.each_index.to_h { [[points[it][:kind], points[it][:id]], @graph[:membership][it]] }
      own      = article_ids
      mentions = @rows[:mentions].map { [it[:node_id], PubmedGraph.survivor(it[:entity_id], @merged)] }.uniq

      @propositions = index_propositions(own, mentions)
      @articles     = index_articles(topic_of, own, mentions)
      @entities     = index_entities(own, mentions)
      @tags         = index_tags(own)
      @topics       = index_topics
    end

    def article?(row) = row[:metadata].to_h['source'] == 'pubmed'

    # @return [Hash{Integer => Integer}] article of each article and proposition
    def article_ids
      own = @rows[:memories].select { article?(it) }.to_h { [it[:id], it[:id]] }
      @rows[:links].each { |link| own[link[:from_node_id]] ||= link[:to_node_id] if own[link[:to_node_id]] == link[:to_node_id] }
      own
    end

    def index_propositions(own, mentions)
      entities = grouped(mentions)
      @rows[:memories].reject { article?(it) || !own[it[:id]] }.to_h do |row|
        id = row[:id]
        [id, Proposition.new(id:, text: row[:content], article_id: own[id], entity_ids: entities.fetch(id, []))]
      end
    end

    def index_articles(topic_of, own, mentions)
      facts    = @propositions.values.group_by(&:article_id)
      entities = grouped(mentions.filter_map { |node, entity| [own[node], entity] if own[node] })
      tags     = grouped(@rows[:taggings].filter_map { [own[it[:node_id]], it[:tag_id]] if own[it[:node_id]] })
      @rows[:memories].select { article?(it) }.to_h do |row|
        id   = row[:id]
        meta = row[:metadata].to_h
        [id, Article.new(id:, title: meta['title'].to_s, date: row[:occurred_at]&.to_date, journal: meta['journal'],
                         abstract: row[:content].delete_prefix(meta['title'].to_s).strip, authors: Array(meta['authors']),
                         **meta.slice('pmid', 'doi', 'pmcid', 'url').transform_keys(&:to_sym).then { { pmid: nil, doi: nil, pmcid: nil, url: nil }.merge(it) },
                         topic: topic_of.fetch(['article', id], -1), entity_ids: entities.fetch(id, []),
                         tag_ids: tags.fetch(id, []), proposition_ids: facts.fetch(id, []).map(&:id))]
      end
    end

    def index_entities(own, mentions)
      nodes   = grouped(mentions.map(&:reverse))
      aliases = @rows[:aliases].group_by { PubmedGraph.survivor(it[:entity_id], @merged) }
      @rows[:entities].reject { it[:merged_into_id] }.to_h do |row|
        id    = row[:id]
        found = nodes.fetch(id, [])
        [id, Entity.new(id:, name: row[:name], type: row[:entity_type], aliases: aliases.fetch(id, []).map { it[:alias] }.uniq,
                        article_ids: found.filter_map { own[it] }.uniq, proposition_ids: found.select { @propositions.key?(it) })]
      end
    end

    def index_tags(own)
      nodes = grouped(@rows[:taggings].map { [it[:tag_id], it[:node_id]] })
      @rows[:tags].to_h do |row|
        id = row[:id]
        [id, Tag.new(id:, name: row[:name], mesh: !row[:vocabulary_term_id].nil?,
                     article_ids: nodes.fetch(id, []).filter_map { own[it] }.uniq)]
      end
    end

    def index_topics
      by_topic = @articles.values.group_by(&:topic)
      @graph[:clusters].each_with_index.map { |cluster, id| Topic.new(id:, name: cluster[:name], article_ids: by_topic.fetch(id, []).map(&:id)) }
    end

    # @param pairs [Array<Array>] key and value
    # @return [Hash{Object => Array}] distinct values of each key
    def grouped(pairs) = pairs.group_by(&:first).transform_values { |list| list.map(&:last).uniq }
  end
end
