# frozen_string_literal: true

require 'htm/node_view'

module Atlas
  # Finds the names of entities in a text. The page makes elements of the
  # pieces, so no markup is made here.
  module Mentions
    # A name this short is an abbreviation ("AS", "ID"), which is a common word in small letters
    ABBREVIATION = 4

    module_function

    # @param text [String]
    # @param names [Hash{String => Integer}] name => entity id; of two entities with one name the first counts
    # @return [Array<Array>] the text in pieces: [text] or [text, entity id]. At any place the longest name wins.
    #
    # @example
    #   Mentions.split('Cytarabine treats leukemia', { 'leukemia' => 1 }) # => [['Cytarabine treats '], ['leukemia', 1]]
    def split(text, names)
      exact, loose = names.reject { |name, _| name.strip.size < 2 }.partition { |name, _| name.size <= ABBREVIATION }
      exact = first_of(exact)
      loose = first_of(loose.map { |name, id| [name.downcase, id] })
      return [[text]] if exact.empty? && loose.empty?

      pieces(text, pattern(exact.keys, loose.keys)) { exact[it] || loose[it.downcase] }
    end

    # @return [Hash] the pairs, the first of those with one key
    def first_of(pairs) = pairs.reverse.to_h

    # @return [Regexp] any of the names as whole words, tried from the longest. An abbreviation after a hyphen
    #   ("Chef-ID", "non-DS") is part of another name.
    def pattern(exact, loose)
      names = (exact.map { [it, "(?<![[:alnum:]]-)#{Regexp.escape(it)}"] } + loose.map { [it, "(?i:#{Regexp.escape(it)})"] }).sort_by { |name, _| -name.size }
      /(?<![[:alnum:]])(?:#{names.map(&:last).join('|')})(?![[:alnum:]])/
    end

    # @yieldparam found [String] what the pattern matched
    # @yieldreturn [Integer] the entity
    def pieces(text, pattern)
      parts = []
      at    = 0
      while (match = pattern.match(text, at))
        parts << [text[at...match.begin(0)]] if match.begin(0) > at
        parts << [match[0], yield(match[0])]
        at = match.end(0)
      end
      parts << [text[at..]] if at < text.size
      parts
    end
  end

  # What the drawer shows of one thing: its own facts and what it is connected
  # with. Links come from the Dataset, what HTM knows about a memory from Facts.
  class Reader
    # An entity in more of the articles than this says little about two that share it
    COMMON = 0.25

    # @param data [Dataset]
    # @param facts [#memory, #surfaces, #neighbours, #related, #terms]
    def initialize(data, facts: Facts)
      @data  = data
      @facts = facts
    end

    # @return [Hash, nil] nil when there is no such article; the same goes for the others
    def article(id)
      article = @data.article(id) or return
      names = names_in(article)
      {
        kind: 'article', name: article.title, **article.to_h.slice(:id, :pmid, :doi, :pmcid, :url, :authors, :journal),
        date: article.date&.iso8601, abstract: Mentions.split(article.abstract, names),
        propositions: article.proposition_ids.filter_map { @data.proposition(it) }.map { { id: it.id, text: Mentions.split(it.text, names) } },
        tags: tags_of(article), entities: entities_of(article), topic: topic_brief(article.topic),
        similar: similar(article), memory: @facts.memory(article.id)
      }
    end

    def proposition(id)
      proposition = @data.proposition(id) or return
      article  = @data.article(proposition.article_id)
      siblings = article.proposition_ids
      at       = siblings.index(proposition.id)
      {
        kind: 'proposition', id: proposition.id, name: proposition.text, text: Mentions.split(proposition.text, names_in(article)),
        article: article_brief(article), place: { at: at + 1, of: siblings.size, before: (siblings[at - 1] if at.positive?), after: siblings[at + 1] },
        entities: proposition.entity_ids.map { entity_brief(@data.entity(it)) }, similar: similar_propositions(proposition),
        memory: @facts.memory(proposition.id)
      }
    end

    def entity(id)
      entity = @data.entity(id) or return
      {
        kind: 'entity', **entity_brief(entity), aliases: entity.aliases - [entity.name], articles: articles(entity.article_ids),
        years: years(entity.article_ids),
        propositions: entity.proposition_ids.map { @data.proposition(it) }.map { { id: it.id, text: it.text, article_id: it.article_id } },
        related: @facts.related(entity.id), goes_with: goes_with(entity)
      }
    end

    def tag(id)
      tag = @data.tag(id) or return
      place = place(tag)
      { kind: 'tag', id: tag.id, name: place[:path].last[:label], mesh: tag.mesh, **place, articles: articles(tag.article_ids), years: years(tag.article_ids) }
    end

    def topic(id)
      topic = @data.topic(id) or return
      inside = topic.article_ids.map { @data.article(it) }
      {
        kind: 'topic', id: topic.id, name: topic.name, articles: articles(topic.article_ids), years: years(topic.article_ids),
        entities: distinctive(inside, :entity_ids).map { |entity, shares| { **entity_brief(@data.entity(entity)), **shares } },
        tags: distinctive(inside, :tag_ids).map { |tag, shares| { **tag_brief(@data.tag(tag)), **shares } }
      }
    end

    # The articles most like one: HTM's own way of joining two rankings
    # (RRF), here of close text and of shared entities, a rare one counting more
    #
    # @return [Array<Hash>] with text: closeness from 0 to 1 and shared: entities, the rarest first
    def similar(article, limit: 6)
      close  = @facts.neighbours(article.id)
      shared = shared_entities(article)
      ranks  = [close.keys, shared.keys.sort_by { |id| -shared[id].sum { rarity(it) } }]
      scores = ranks.each_with_object(Hash.new(0.0)) { |ids, sum| ids.each_with_index { |id, at| sum[id] += 1.0 / (61 + at) } }
      scores.max_by(limit) { |id, score| [score, -id] }.filter_map do |id, _|
        found = @data.article(id) or next
        { **article_brief(found), text: close[id]&.round(3), shared: shared.fetch(id, []).first(4).map { entity_brief(@data.entity(it)) } }
      end
    end

    # What the articles given have more often than the others
    #
    # @param inside [Array<Dataset::Article>]
    # @param field [Symbol] :entity_ids or :tag_ids
    # @return [Array<Array>] id and { here:, there:, here_of:, there_of: } in articles, the most telling first
    def distinctive(inside, field, limit: 10)
      here   = inside.flat_map(&field).tally
      total  = @data.articles.flat_map(&field).tally
      others = @data.articles.size - inside.size
      least  = inside.size > 3 ? 2 : 1
      here.select { |_, count| count >= least }
          .map { |id, count| [id, { here: count, there: total[id] - count, here_of: inside.size, there_of: others }] }
          .select { |_, shares| lift(shares).positive? }.max_by(limit) { |id, shares| [lift(shares), -id] }
    end

    # The nearest used tags below a place in the tree. A level no article has as its tag is passed through.
    #
    # @param path [String] '' for the top
    # @return [Array<Dataset::Tag>] those with the most articles first
    def used_below(path)
      below = @data.tags.select { path.empty? || it.name.start_with?("#{path}:") }
      names = below.map(&:name).to_set
      below.reject { |tag| passed?(tag, path, names) }.sort_by { [-it.article_ids.size, it.name] }
    end

    private

    # Names in the article's text come first, as "GH" may be short for two things
    def names_in(article)
      surfaces = @facts.surfaces(article.id).map { |name, id| [name, @data.entity(id)&.id] }
      known    = article.entity_ids.map { @data.entity(it) }.flat_map { |entity| [entity.name, *entity.aliases].map { [it, entity.id] } }
      (surfaces + known).select(&:last).uniq(&:first).to_h
    end

    def article_brief(article) = { id: article.id, name: article.title, year: article.year, journal: article.journal, topic: article.topic }
    def entity_brief(entity) = { id: entity.id, name: entity.name, type: entity.type }
    def tag_brief(tag) = { id: tag.id, name: tag.label, mesh: tag.mesh, path: tag.levels.map { it.tr('-', ' ') } }

    def topic_brief(id) = @data.topic(id)&.then { { id: it.id, name: it.name, size: it.article_ids.size } }

    # @return [Array<Hash>] the newest first
    def articles(ids) = ids.map { @data.article(it) }.sort_by { [it.date.to_s, it.id] }.reverse.map { article_brief(it) }

    # @return [Array<Array(Integer, Integer)>] every year the memory covers and the articles in it
    def years(ids)
      counts = ids.filter_map { @data.article(it).year }.tally
      first, last = @data.articles.filter_map(&:year).minmax
      first ? (first..last).map { [it, counts.fetch(it, 0)] } : []
    end

    def tags_of(article)
      tags  = article.tag_ids.map { @data.tag(it) }.sort_by { [it.mesh ? 0 : 1, it.name] }
      terms = @facts.terms(tags.select(&:mesh).map(&:name))
      tags.map { { **tag_brief(it), name: terms.dig(it.name, :label) || it.label, articles: it.article_ids.size } }
    end

    def entities_of(article)
      named = article.proposition_ids.flat_map { @data.proposition(it).entity_ids }.tally
      article.entity_ids.map { { **entity_brief(@data.entity(it)), propositions: named.fetch(it, 0) } }.sort_by { [-it[:propositions], it[:name].downcase] }
    end

    def rarity(entity_id) = Math.log(@data.articles.size.fdiv(@data.entity(entity_id).article_ids.size))

    # @return [Hash{Integer => Array<Integer>}] article => entities it shares with this one, the rarest first
    def shared_entities(article)
      common = @data.articles.size * COMMON
      found  = Hash.new { |hash, key| hash[key] = [] }
      article.entity_ids.sort_by { [-rarity(it), it] }.each do |id|
        also = @data.entity(id).article_ids
        next if also.size > common && also.size > 2

        also.each { found[it] << id unless it == article.id }
      end
      found
    end

    # From the links HTM keeps between memories with close embeddings
    def similar_propositions(proposition, limit: 8)
      close_to(proposition.id).lazy.filter_map { |id, weight| [@data.proposition(id), weight] if @data.proposition(id) }.first(limit)
                              .map { |other, weight| { id: other.id, text: other.text, weight: weight.round(3), article: article_brief(@data.article(other.article_id)) } }
    end

    def close_to(id)
      @data.rows[:relationships].filter_map do |row|
        source, target, weight = row.values_at(:source_id, :target_id, :weight)
        next unless row[:origin] == 'embedding_similarity' && (source == id || target == id)

        [source == id ? target : source, weight]
      end.sort_by { |other, weight| [-weight, other] }.uniq(&:first)
    end

    # The entities named in the same sentences, by type
    def goes_with(entity, each: 4)
      together = entity.proposition_ids.flat_map { @data.proposition(it).entity_ids }.tally.except(entity.id)
      together.group_by { |id, _| @data.entity(id).type }.map do |type, found|
        top = found.max_by(each) { |id, count| [count, -id] }
        { type:, entities: found.size, sentences: found.sum(&:last), top: top.map { |id, count| { **entity_brief(@data.entity(id)), sentences: count } } }
      end.sort_by { -it[:sentences] }
    end

    def lift(shares)
      here  = shares[:here].fdiv(shares[:here_of])
      there = shares[:there].fdiv([shares[:there_of], 1].max)
      here * Math.log2((here + 0.01) / (there + 0.01))
    end

    # Where a tag is in its tree
    def place(tag)
      levels = tag.levels
      paths  = (1..levels.size).map { levels.first(it).join(':') }
      terms  = tag.mesh ? @facts.terms(paths) : {}
      parent = paths[-2]
      {
        path: paths.map { { label: terms.dig(it, :label) || it[/[^:]+\z/].tr('-', ' '), id: tag_at(it)&.id, articles: articles_under(it) } },
        children: used_below(tag.name).map { branch(it, tag.name) }, siblings: parent ? (used_below(parent) - [tag]).map { branch(it, parent) } : [],
        term: terms[tag.name]&.slice(:code, :synonyms, :elsewhere)
      }
    end

    # @return [Hash] via: the levels passed through to reach the tag
    def branch(tag, above)
      { id: tag.id, name: tag.label, via: tag.name.delete_prefix("#{above}:").split(':')[..-2].map { it.tr('-', ' ') }, articles: articles_under(tag.name) }
    end

    def passed?(tag, path, names)
      levels = tag.levels
      ((path.empty? ? 1 : path.count(':') + 2)...levels.size).any? { names.include?(levels.first(it).join(':')) }
    end

    def tag_at(path) = @data.tags.find { it.name == path }
    def articles_under(path) = @data.tags.select { it.name == path || it.name.start_with?("#{path}:") }.flat_map(&:article_ids).uniq.size

    # What the Reader asks the database: HTM's own knowledge of a memory
    module Facts
      module_function

      # @param id [Integer] a node's
      # @return [Hash] how HTM knows and uses the memory
      def memory(id)
        node   = HTM::NodeView.node_with_tags(id) or return {}
        detail = HTM::NodeView.node_detail(node)
        vector = detail[:metadata].to_h.dig('enrichment', 'embedding').to_h
        { **detail.slice(:id, :status, :epistemic_status, :confidence, :access_count, :restated_count, :token_count, :created_at, :last_accessed, :evidence,
                         :conflicts, :embedding_dimension),
          known: HTM::Epistemics::WORDS[detail[:epistemic_status]], model: vector['model'], embedded_at: vector['at'] }
      end

      # @return [Array<Array(String, Integer)>] the entity mentions HTM found in a memory
      def surfaces(id) = HTM.db[:node_entities].where(node_id: id).order(Sequel.desc(:confidence), :id).select_map(%i[surface_text entity_id])

      # @return [Hash{Integer => Float}] the articles with the closest embeddings, the closest first
      def neighbours(id, limit: 20)
        HTM.db[<<~SQL, id, limit].to_hash(:id, :similarity)
          SELECT other.id, 1 - (other.embedding <=> self.embedding) AS similarity
          FROM nodes self JOIN nodes other ON other.id <> self.id AND other.namespace = self.namespace
          WHERE self.id = ? AND other.deleted_at IS NULL AND other.metadata @> '{"source":"pubmed"}' AND other.embedding IS NOT NULL AND self.embedding IS NOT NULL
          ORDER BY other.embedding <=> self.embedding LIMIT ?
        SQL
      end

      # @return [Array<Hash>] HTM's related entities: id, name, type and weight, the memories that name both
      def related(id) = Memory.with { |htm| htm.related_entities(id, limit: 12) }

      # @param paths [Array<String>] places in the MeSH tree
      # @return [Hash{String => Hash}] path => label, code (the heading's identifier), synonyms, elsewhere (its other places)
      def terms(paths)
        HTM.db[:vocabulary_terms].where(vocabulary: 'mesh', path: paths).to_h do |row|
          [row[:path], { label: row[:label], code: row[:external_id], synonyms: row[:synonyms].to_a, elsewhere: row[:extra_paths].map { |path| path.split(':').map { it.tr('-', ' ') } } }]
        end
      end
    end
  end
end
