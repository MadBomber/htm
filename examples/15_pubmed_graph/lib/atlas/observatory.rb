# frozen_string_literal: true

require_relative 'observatory/change'
require_relative 'observatory/headings'
require_relative 'observatory/layout'
require_relative 'observatory/people'

module Atlas
  # The numbers behind the charts of the Observatory view. All of them are about
  # one slice of the articles: those of some years, of one topic, and that name
  # an entity of one type. A row of every chart says which articles it counts,
  # so the page can light up the same articles in all of them.
  class Observatory
    ENTITY_ROWS  = 26  # entities in the entity and topic grid
    RING_SIZE    = 54  # entities around the ring
    EVERYWHERE   = 1 / 3r # an entity in more of the articles than this joins everything to everything
    CHANGE_ROWS  = 8   # terms shown for each direction of change
    JOURNAL_ROWS = 12
    TEAM_SIZE    = 3   # articles that make a team worth a row
    BANDS        = { '1 article' => 1..1, '2 articles' => 2..2, '3 or more' => 3.. }.freeze

    # What the embeddings say, worked out once for each reading of the database
    #
    # @return [Observatory::Layout::Field]
    def self.field(dataset, db = HTM.db)
      @guard.synchronize do
        @fields.delete_if { |known, _field| !known.equal?(dataset) }
        @fields[dataset] ||= Layout.field(Layout.vectors(db, dataset.articles.map(&:id)))
      end
    end
    @guard  = Mutex.new
    @fields = {}.compare_by_identity

    # @param from [Integer, nil] first year
    # @param to [Integer, nil] last year
    # @param topic [Integer, nil]
    # @param type [String, nil] an entity type: articles that name one of it,
    #   and in the charts of entities only those
    def initialize(dataset, from: nil, to: nil, topic: nil, type: nil)
      @dataset = dataset
      @type    = type
      @from    = from
      @to      = to
      @topic   = topic
    end

    # @return [Array<Dataset::Article>]
    def articles = @articles ||= @dataset.articles.select { kept?(it) }

    # @return [Hash] all charts that need no embeddings
    def charts
      { slice:, topics:, time:, entities:, ring:, mesh: Headings.tree(headings), change:, journals:, teams:, facts:, names: }
    end

    # @param field [Layout::Field] see .field
    # @return [Hash] the map, and how alike the topics are
    def meaning(field) = { map: map(field), likeness: likeness(field) }

    # What the filters can be set to, whatever they are set to now
    def slice
      years = @dataset.articles.filter_map(&:year)
      { articles: articles.size, of: @dataset.articles.size, years: years.minmax,
        types: @dataset.entities.map(&:type).tally.sort_by { |type, count| [-count, type] }.map(&:first) }
    end

    # @return [Array<Hash>] the topics that have an article here
    def topics
      grouped = articles.group_by(&:topic)
      @dataset.topics.filter_map { |topic| { id: topic.id, name: topic.name, short: short(topic.name), articles: ids(grouped[topic.id]) } if grouped[topic.id] }
    end

    # Topics with the oldest articles on average come first
    #
    # @return [Hash] years: each year from first to last; topics: ids in order;
    #   cells: one for each topic and year that has an article
    def time
      dated = articles.select(&:year)
      means = dated.group_by(&:topic).transform_values { |own| own.sum(&:year).fdiv(own.size) }
      first, last = dated.map(&:year).minmax
      {
        years: first ? (first..last).map { |year| { year:, articles: ids(dated.select { it.year == year }) } } : [],
        topics: means.sort_by { |topic, mean| [mean, topic] }.map { |topic, mean| { topic:, mean: mean.round(1) } },
        cells: dated.group_by { [it.topic, it.year] }.map { |(topic, year), own| { topic:, year:, articles: ids(own) } }
      }
    end

    # The entities most articles name, each beside the topic that names it most
    #
    # @return [Hash] rows: the entities in order; cells: one for each entity and topic
    def entities(limit: ENTITY_ROWS)
      order = topics.map { it[:id] }
      rows  = named.max_by(limit) { |entity, own| [own.size, -entity.id] }.map do |entity, own|
        by_topic = own.group_by(&:topic).transform_values { ids(it) }
        home     = by_topic.max_by { |topic, found| [found.size, -topic] }
        { id: entity.id, name: entity.name, type: entity.type, articles: ids(own), home: home.first, spread: by_topic.size, by_topic: }
      end
      # One without a home, in many topics and most often in none of them, leads
      rows = rows.sort_by { |row| [homeless?(row) ? -1 : order.index(row[:home]), -row[:articles].size, row[:name]] }
      { rows: rows.map { it.except(:by_topic) },
        cells: rows.flat_map { |row| row[:by_topic].map { |topic, found| { entity: row[:id], topic:, articles: found } } } }
    end

    # Entities that articles name together, for a ring grouped by type
    #
    # @return [Hash] nodes:, links: { a:, b:, articles: }, everywhere: those left out
    def ring(limit: RING_SIZE, shared: 2)
      everywhere, others = named.partition { |_entity, own| own.size > EVERYWHERE * articles.size && articles.size > 5 }
      chosen = others.select { |_entity, own| own.size >= shared }
      pairs  = chosen.combination(2).filter_map do |(one, its), (other, others_own)|
        both = its & others_own
        { a: one.id, b: other.id, articles: ids(both) } if both.size >= shared
      end
      tied  = pairs.flat_map { it.values_at(:a, :b) }.tally
      nodes = chosen.select { |entity, _own| tied[entity.id] }.max_by(limit) { |entity, own| [own.size, tied[entity.id], -entity.id] }
      kept  = nodes.map { |entity, _own| entity.id }
      { nodes: nodes.map { |entity, own| { id: entity.id, name: entity.name, type: entity.type, articles: ids(own) } }
                    .sort_by { [it[:type], -it[:articles].size, it[:name]] },
        links: pairs.select { kept.include?(it[:a]) && kept.include?(it[:b]) },
        everywhere: everywhere.map { |entity, own| { id: entity.id, name: entity.name, count: own.size } } }
    end

    # @return [Hash] halves: sizes and dates; mesh: and entities: see Change.terms
    def change
      older, newer = Change.halves(articles)
      return { halves: nil } if older.size < Change::SMALLEST_HALF

      compare = ->(terms, least) { Change.terms(terms, ids(older), ids(newer), least:, rows: CHANGE_ROWS) }
      { halves: [older, newer].map { { size: it.size, from: it.first.date.iso8601, to: it.last.date.iso8601 } },
        headings_each: [older, newer].map { |half| half.sum { |article| article.tag_ids.count { mesh?(it) } }.fdiv(half.size).round(1) },
        mesh: compare.(labels, 5), entities: compare.(named.map { |entity, own| { id: entity.id, name: entity.name, articles: ids(own) } }, 4) }
    end

    # @return [Hash] rows: those with most articles; count: all of them; once: with one article
    def journals(limit: JOURNAL_ROWS)
      all = articles.group_by { it.journal || 'No journal given' }.map { |name, own| { name: name.split(' : ').first, full: name, articles: ids(own) } }
      { rows: all.sort_by { [-it[:articles].size, it[:name].downcase] }.first(limit), count: all.size, once: all.count { it[:articles].one? } }
    end

    # @return [Hash] rows: the teams with several articles; alone: articles that
    #   share no author with another; authors: distinct people
    def teams
      found = People.teams(articles.select(&:date))
      { rows: found[:teams].select { it[:articles].size >= TEAM_SIZE }, alone: found[:teams].count { it[:articles].one? },
        dated: articles.count(&:date), authors: found[:authors] }
    end

    # Is what was drawn from an article a matter of how much it says?
    #
    # @return [Hash] rows: one for each article; correlation: Spearman's
    def facts
      rows = articles.map { { article: it.id, title: it.title, words: it.abstract.split.size, facts: it.proposition_ids.size } }
      { rows:, correlation: Change.rank_correlation(rows.map { it[:words] }, rows.map { it[:facts] })&.round(2) }
    end

    # @return [Array<Hash>] entities of each type by how many articles name them
    def names
      named.group_by { |entity, _own| entity.type }.flat_map do |type, own|
        BANDS.each_with_index.filter_map do |(band, range), order|
          found = own.select { |_entity, list| range.cover?(list.size) }
          { type:, band:, order:, count: found.size, of: own.size, articles: ids(found.flat_map(&:last).uniq) } unless found.empty?
        end
      end
    end

    # @return [Hash] points: where each article is; agree: share of articles
    #   whose nearest in meaning, of all there are, is of their topic; faithful: see Layout.faithful
    def map(field)
      points = articles.filter_map do |article|
        spot = field.spots[article.id] or next
        { article: article.id, title: article.title, year: article.year, journal: article.journal, topic: article.topic, x: spot[0], y: spot[1] }
      end
      topic_of = @dataset.articles.to_h { [it.id, it.topic] }
      pairs    = points.filter_map { |point| field.nearest(point[:article], among: topic_of.keys)&.then { [topic_of[point[:article]], topic_of[it]] } }
      { points:, without: articles.size - points.size, faithful: field.faithful.round(2),
        agree: pairs.empty? ? nil : pairs.count { |own, near| own == near }.fdiv(pairs.size).round(2) }
    end

    # @return [Hash] topics: ids, alike ones side by side; cells: mean cosine of
    #   an article of one topic and an article of the other
    def likeness(field)
      groups = topics.to_h { |topic| [topic[:id], topic[:articles].select { field.spots.key?(it) }] }.reject { |_id, own| own.empty? }
      cells  = groups.keys.combination(2).to_h { |one, other| [[one, other], field.mean(groups[one], groups[other])] }
      within = groups.filter_map { |id, own| [[id, id], field.mean(own, own)] if own.size > 1 }.to_h
      { topics: Layout.seriate(groups.keys) { |one, other| cells[[one, other].minmax] },
        cells: cells.merge(within).map { |(a, b), value| { a:, b:, value: value.round(3), shared: a == b ? [] : in_both(a, b) } } }
    end

    private

    def kept?(article)
      (@topic.nil? || article.topic == @topic) && (@from.nil? || (article.year && article.year >= @from)) &&
        (@to.nil? || (article.year && article.year <= @to)) && (@type.nil? || article.entity_ids.any? { @dataset.entity(it)&.type == @type })
    end

    def ids(list) = list.map(&:id)

    # @return [Array<Array>] each entity named here, with its articles
    def named
      @named ||= articles.each_with_object({}) { |article, found| article.entity_ids.each { (found[it] ||= []) << article } }
                         .map { |id, own| [@dataset.entity(id), own] }.select { |entity, _own| entity && (@type.nil? || entity.type == @type) }
    end

    def mesh?(tag_id) = @dataset.tag(tag_id)&.mesh

    # @return [Hash{Dataset::Tag => Array<Integer>}] articles of each MeSH heading
    def headings
      @headings ||= articles.each_with_object({}) { |article, found| article.tag_ids.each { (found[@dataset.tag(it)] ||= []) << article.id if mesh?(it) } }
    end

    # A heading that is in several branches is one term here
    def labels
      headings.group_by { |tag, _own| tag.label }.map { |name, same| { id: same.first.first.id, name:, articles: same.flat_map(&:last).uniq } }
    end

    def homeless?(row) = row[:spread] > 4 && row[:articles].size > 10

    # @return [String] the first term of a topic's name
    def short(name) = name.split(', ').first.sub(/\A[[:lower:]]/, &:upcase)

    # @return [Array<String>] entities that both topics name and that are not everywhere
    def in_both(one, other, limit: 4)
      named.select { |_entity, own| own.size <= EVERYWHERE * articles.size && [one, other].all? { |topic| own.any? { it.topic == topic } } }
           .max_by(limit) { |entity, own| [own.size, -entity.id] }.map { |entity, _own| entity.name }
    end
  end
end
