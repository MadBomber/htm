# frozen_string_literal: true

module Atlas
  # What the landing view says and draws, worked out from a Dataset.
  #
  # The karyogram borrows two ideas from the laboratory. Chromosomes are lined
  # up at the centromere: here that is a date, the same for every topic, so an
  # arm's length is a number of articles before or after it. And a probe lights
  # up where one thing is: here a subject that both the model found in the text
  # and MeSH has a heading for, so the two can be compared article by article.
  module Overview
    PROBES       = 6
    NEWEST       = 6
    PER_TYPE     = 4
    QUESTIONS    = 6
    NEIGHBOURS   = 2   # lines kept for each article in the small graph
    TOLD_OF      = 2   # articles that must have both subjects of a question
    TREATMENT    = /(?:therapy|training|exercise|rehabilitation|vaccination)\z/i
    NOT_A_REMEDY = /\Aplacebo\z/i

    module_function

    # @param data [Atlas::Dataset]
    # @return [Hash] see the methods below for the parts
    def build(data)
      articles = data.articles
      split    = split_year(articles.map(&:year))
      {
        split:, probes: probes(data), growing: growing(data, split),
        articles: articles.sort_by { [it.date.to_s, it.id] }.map { article(it) },
        topics: data.topics.map { { id: it.id, name: it.name } },
        newest: newest(articles).map(&:id), entities: entities(data.entities), questions: questions(data),
        lines: lines(data.graph),
        counts: { articles: articles.size, propositions: data.propositions.size, entities: data.entities.size, tags: data.tags.size }
      }
    end

    # @param one [Atlas::Dataset::Article]
    def article(one)
      { id: one.id, title: one.title, date: one.date&.iso8601, journal: one.journal, topic: one.topic, entities: one.entity_ids.size }
    end

    # The year whose first day parts the articles most evenly
    #
    # @param years [Array<Integer, nil>]
    # @return [Integer, nil] nil when they are all of one year
    def split_year(years)
      known = years.compact
      known.uniq.sort.drop(1).min_by { |year| ((known.count { it < year } * 2) - known.size).abs }
    end

    # Subjects that are an entity and a MeSH heading, the most common first
    #
    # @return [Array<Hash>] name:, entity: (its id), found: ids of the articles
    #   that name the entity, mesh: ids of those indexed under the heading
    def probes(data, limit: PROBES)
      headings = data.tags.select(&:mesh).group_by { plain(it.label) }
      # A heading is at several places in the MeSH tree, each a tag of its own
      pairs = data.entities.filter_map do |entity|
        tags = headings[plain(entity.name)] or next
        { name: entity.name, entity: entity.id, found: entity.article_ids, mesh: tags.flat_map(&:article_ids).uniq }
      end
      pairs.sort_by { [-(it[:found] | it[:mesh]).size, it[:name]] }.first(limit)
    end

    # The topic with the largest share of its articles since +split+
    #
    # @param least [Integer] a topic with fewer articles says little about a trend
    # @return [Hash, nil] id:, name:, since:, of:
    def growing(data, split, least: 6)
      return unless split

      data.topics.select { it.article_ids.size >= least }.map do |topic|
        { id: topic.id, name: topic.name, of: topic.article_ids.size,
          since: topic.article_ids.count { |id| data.article(id).year.to_i >= split } }
      end.max_by { [it[:since].fdiv(it[:of]), it[:of]] }
    end

    # @return [Array<Atlas::Dataset::Article>]
    def newest(articles, limit: NEWEST) = articles.select(&:date).max_by(limit) { [it.date, it.id] }

    # The entities in the most articles, by type; the type with most entities first
    #
    # @return [Array<Hash>] type:, of: (how many it has), top: [{ id:, name:, articles: }]
    def entities(all, limit: PER_TYPE)
      all.group_by(&:type).sort_by { |type, list| [-list.size, type.to_s] }.map do |type, list|
        top = list.sort_by { [-it.article_ids.size, it.name.downcase] }.first(limit)
        { type:, of: list.size, top: top.map { { id: it.id, name: it.name, articles: it.article_ids.size } } }
      end
    end

    # One question for each topic that has something to ask about, the best
    # supported first
    #
    # @return [Array<Hash>] text:, topic: (its id), articles: how many speak of it
    def questions(data, limit: QUESTIONS)
      asked = data.topics.filter_map { question(it, data) }
      asked.uniq { it[:about] }.max_by(limit) { it[:articles] }.map { it.except(:about) }
    end

    # Asks about a treatment, else a substance, else the topic's first term,
    # together with the disease that is most often in the same articles
    #
    # @return [Hash, nil]
    def question(topic, data)
      articles = topic.article_ids.map { data.article(it) }
      ids      = articles.flat_map(&:entity_ids).tally
      diseases = subjects(ids.keys.map { data.entity(it) }.select { it.type == 'disease' }, topic)
      tried    = subjects(articles.flat_map(&:tag_ids).uniq.map { data.tag(it) }.select { it.mesh && it.label.match?(TREATMENT) }, topic, &:label)
      given    = subjects(ids.keys.map { data.entity(it) }.select { it.type == 'chemical' && !it.name.match?(NOT_A_REMEDY) }, topic)

      if (pair = best_pair(tried, diseases))
        asked(topic, pair, "Does #{pair[0]} help people with #{pair[1]}?")
      elsif (pair = best_pair(given, diseases))
        asked(topic, pair, "What do the trials report about #{pair[0]} in #{pair[1]}?")
      elsif (disease, found = diseases.max_by { |_name, list| list.size }) && found.size >= TOLD_OF
        about = topic.name.split(', ').find { plain(it) != plain(disease) } or return
        asked(topic, [about, disease, found.size], "What do the articles say about #{about} and #{disease}?")
      end
    end

    # @return [Hash{String => Array<Integer>}] each one's articles in the topic, by name
    def subjects(things, topic, &name) = things.to_h { [(name || :name.to_proc).call(it), it.article_ids & topic.article_ids] }

    # @return [Array(String, String, Integer), nil] the two that share most articles, and how many
    def best_pair(ones, others)
      pairs = ones.flat_map { |one, mine| others.map { |other, theirs| [one, other, (mine & theirs).size] } }
      pairs.reject { |one, other, _| plain(one) == plain(other) }.select { it.last >= TOLD_OF }.max_by(&:last)
    end

    def asked(topic, pair, text) = { text:, topic: topic.id, articles: pair.last, about: plain(pair.first) }

    # For the small graph: the closest texts of each article
    #
    # @param graph [Hash] see PubmedGraph.build; its similar lines are in descending order of weight
    # @return [Array<Array(Integer, Integer)>] ids of two articles
    def lines(graph, each: NEIGHBOURS)
      points = graph[:points]
      drawn  = Hash.new(0)
      graph[:layers][:similar].each_slice(2).filter_map do |pair|
        ends = pair.map { points[it] }
        next unless ends.all? { it[:kind].to_s == 'article' }

        ids = ends.map { it[:id] }
        next if ids.all? { drawn[it] >= each }

        ids.each { drawn[it] += 1 } # each returns the ids
      end
    end

    # @return [String] a name without what two spellings of it differ in
    def plain(name) = name.downcase.gsub(/[^[:alnum:]]+/, ' ').strip
  end
end
