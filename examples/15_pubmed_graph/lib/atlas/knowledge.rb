# frozen_string_literal: true

require_relative 'knowledge/rules'
require_relative 'knowledge/extractor'
require_relative 'knowledge/cooccurrence'
require_relative 'knowledge/analysis'

module Atlas
  # The knowledge graph: how the entities of the corpus relate, with evidence.
  #
  # Typed relations are read from the wording of each proposition by rules (see
  # Rules and Extractor), not a model, and kept only when HTM's active domain
  # profile allows the two entity types to join by that predicate. Everything
  # else is an untyped "mentioned together" relation, weighted by nPMI over
  # articles (Cooccurrence). On top of both sit communities, bridge entities and
  # Swanson ABC "gaps" — leads, not findings (Analysis).
  #
  # Built once per Dataset and cached on the dataset's identity; when
  # Dataset.current is replaced the next read rebuilds.
  module Knowledge
    # nPMI at or above this makes an untyped edge count as a real tie for the
    # structure (communities, bridges) and for the main graph's default view.
    STRONG_NPMI = 0.35

    # How the typed triples were made, shown in the view.
    METHOD_NOTE = 'Typed relations are read from the wording by rules, no model. ' \
                  'Each is kept only when the domain profile allows the two types to join.'

    @cache = {}
    @guard = Mutex.new

    module_function

    # The graph for a dataset, built once and kept.
    #
    # @param dataset [Atlas::Dataset]
    # @return [Atlas::Knowledge::Graph]
    def for(dataset)
      @guard.synchronize do
        @cache.clear unless @cache.key?(dataset.object_id) # only the current dataset is kept
        @cache[dataset.object_id] ||= Graph.build(dataset)
      end
    end

    # The built graph and the questions the view asks of it. Everything is kept
    # as plain arrays and hashes of ids, ready to turn into JSON in the route.
    class Graph
      attr_reader :nodes, :relations, :cooccurrence, :predicates, :leads, :precision

      # @param dataset [Atlas::Dataset]
      # @return [Graph]
      def self.build(dataset) = new(dataset)

      def initialize(dataset)
        @dataset    = dataset
        @by_id      = dataset.entities.to_h { [it.id, it] }
        @articles_of = @by_id.transform_values { it.article_ids.to_set } # raw co-mention: the article itself and its propositions, merges followed
        @instances  = extract_triples
        @relations  = resolve_directions(group_relations(@instances))
        @cooccurrence = Cooccurrence.edges(@by_id.transform_values(&:article_ids), [dataset.articles.size, 1].max)
        @predicates = predicate_summary
        structure
        @leads = find_leads
        @precision = { note: METHOD_NOTE, typed: @relations.sum { it[:evidence] }, relations: @relations.size }
      end

      # The nodes and edges the main graph draws, filtered by the view's controls.
      #
      # @param predicate [String, nil] only this typed predicate (and no untyped) when set
      # @param min_evidence [Integer] fewest pieces of evidence an edge needs
      # @param untyped [Boolean] include the quiet "mentioned together" edges
      # @param limit [Integer] most nodes to return, by importance
      # @return [Hash]
      def view(predicate: nil, min_evidence: 1, untyped: true, limit: 220)
        typed = @relations.select { it[:evidence] >= min_evidence }
        typed = typed.select { it[:predicate] == predicate } if predicate
        quiet = (untyped && !predicate) ? strong_cooccurrence(min_evidence) : []
        keep  = important_nodes(typed, quiet, limit)
        {
          nodes: keep.map { node_payload(it) },
          typed: typed.select { keep.include?(it[:subject]) && keep.include?(it[:object]) },
          untyped: quiet.select { |edge| keep.include?(edge[:a]) && keep.include?(edge[:b]) },
          truncated: @nodes.size - keep.size
        }
      end

      # One entity's neighbourhood, grouped for the ego view.
      #
      # @param entity_id [Integer]
      # @return [Hash, nil] nil when there is no such entity
      def ego(entity_id, cap: 60)
        id = @dataset.entity(entity_id)&.id
        return nil unless id && @by_id.key?(id)

        typed = @relations.select { it[:subject] == id || it[:object] == id }
        linked = typed.flat_map { [it[:subject], it[:object]] }.to_set
        quiet = raw_neighbours(id, cap).reject { linked.include?(it[:b]) }
        ids = ([id] + linked.to_a + quiet.map { it[:b] }).uniq
        { center: node_payload(id), nodes: ids.map { node_payload(it) }, typed:, untyped: quiet,
          empty_note: ids.size == 1 ? 'This entity is never named with another in the corpus.' : nil }
      end

      # Every entity that shares at least one article with +id+ (raw co-mention),
      # strongest first, those named in the same sentence marked. This is the
      # fallback that keeps the ego view from ever being a lone point: every
      # entity named with any other shows its neighbourhood.
      def raw_neighbours(id, cap)
        mine = @articles_of[id] || Set.new
        @by_id.each_key.filter_map do |other|
          next if other == id

          shared = mine & (@articles_of[other] || Set.new)
          next if shared.empty?

          { a: id, b: other, evidence: shared.size, articles: shared.sort, sentence: sentence_mates(id).include?(other) }
        end.sort_by { [it[:sentence] ? 0 : 1, -it[:evidence]] }.first(cap)
      end

      # Entities named in the same proposition (sentence) as +id+.
      def sentence_mates(id)
        @sentence_mates ||= Hash.new { |hash, key| hash[key] = Set.new }
        return @sentence_mates[id] if @sentence_mates_built

        @dataset.propositions.each do |prop|
          ids = prop.entity_ids.map { @dataset.entity(it)&.id }.compact.uniq
          ids.each { |one| @sentence_mates[one].merge(ids) }
        end
        @sentence_mates_built = true
        @sentence_mates[id]
      end

      # The evidence for one typed relation: the sentences, each with the two
      # mentions marked and its article.
      #
      # @return [Hash]
      def evidence(subject_id, predicate, object_id)
        hits = @instances.select { it.subject_id == subject_id && it.predicate == predicate.to_sym && it.object_id == object_id }
        { subject: node_payload(subject_id), object: node_payload(object_id), predicate: predicate.to_s,
          negated: hits.any?(&:negated), articles: hits.map { it.article_id }.uniq,
          sentences: hits.map { sentence_payload(it) } }
      end

      # The evidence for one untyped pair: the shared articles.
      #
      # @return [Hash]
      def cooccurrence_evidence(a_id, b_id)
        edge = @cooccurrence.find { (it.a == a_id && it.b == b_id) || (it.a == b_id && it.b == a_id) }
        return { a: node_payload(a_id), b: node_payload(b_id), npmi: 0, articles: [] } unless edge

        { a: node_payload(edge.a), b: node_payload(edge.b), npmi: edge.npmi, articles: edge.articles }
      end

      # A heatmap of the strongest entities of two types: value is the evidence
      # for a typed relation between the pair, else their shared-article count.
      #
      # @param rows [String] an entity type
      # @param cols [String] an entity type
      # @param n [Integer] how many of each type to show
      # @return [Hash]
      def matrix(rows, cols, n: 14)
        row_ids = fillers_of_type(rows, of_type(cols), n)
        col_ids = fillers_of_type(cols, row_ids, n) # those that meet the rows shown, so no column is empty
        row_ids = row_ids.select { |row| col_ids.any? { |col| @articles_of[row].intersect?(@articles_of[col]) } }
        cells = row_ids.product(col_ids).filter_map { |r, c| cell(r, c) }
        rows_seriated, cols_seriated = seriate(row_ids, col_ids, cells)
        { rows: rows_seriated.map { node_payload(it) }, cols: cols_seriated.map { node_payload(it) }, cells: }
      end

      private

      # ── building ──

      def extract_triples
        extractor = Extractor.new
        @dataset.propositions.flat_map do |prop|
          mentions = prop_mentions(prop)
          extractor.triples(prop.text, mentions).map { |triple| instance(triple, prop) }
        end
      end

      # The mentions of a proposition as the Extractor wants them. Offsets come
      # from node_entities; an entity merged into another is read as the survivor.
      def prop_mentions(prop)
        offsets[prop.id].to_a.filter_map do |row|
          entity = @dataset.entity(row[:entity_id])
          next unless entity

          Extractor::Mention.new(entity_id: entity.id, type: entity.type, surface: row[:surface_text], at: row[:start_offset] || 0)
        end
      end

      # proposition id => its mention rows (surface text and offset), read once
      # from node_entities. Read-only; Dataset does not carry offsets.
      def offsets
        @offsets ||= begin
          ids = @dataset.propositions.map(&:id)
          HTM.db[:node_entities].where(node_id: ids)
             .select(:node_id, :entity_id, :surface_text, :start_offset)
             .all.group_by { it[:node_id] }
        end
      end

      # A triple plus where it was read, kept for evidence.
      Instance = Data.define(:subject_id, :object_id, :predicate, :negated, :proposition_id, :article_id, :spans)

      def instance(triple, prop)
        spans = prop_mentions(prop).to_h { [it.entity_id, { surface: it.surface, at: it.at }] }
        Instance.new(subject_id: triple.subject_id, object_id: triple.object_id, predicate: triple.predicate,
                     negated: triple.negated, proposition_id: prop.id, article_id: prop.article_id,
                     spans: spans.values_at(triple.subject_id, triple.object_id))
      end

      # Collapse repeated readings into one relation with its evidence count.
      def group_relations(instances)
        instances.group_by { [it.subject_id, it.predicate, it.object_id] }.map do |(subject, predicate, object), group|
          articles = group.map(&:article_id).uniq
          { subject:, predicate: predicate.to_s, object:, evidence: articles.size,
            propositions: group.map(&:proposition_id).uniq, articles:, negated: group.all?(&:negated) }
        end.sort_by { -it[:evidence] }
      end

      def predicate_summary
        counts = @relations.group_by { it[:predicate] }.transform_values(&:size)
        HTM::Domain.predicates.map do |pred|
          { name: pred.name, description: pred.description, count: counts.fetch(pred.name, 0),
            signatures: pred.signatures.map { { subject: it.subject, object: it.object } } }
        end
      end

      # Degree, community and betweenness from typed + strong untyped edges.
      def structure
        @strong = @cooccurrence.select { it.npmi >= STRONG_NPMI }
        @adjacency = Hash.new { |hash, key| hash[key] = [] }
        @by_id.each_key { @adjacency[it] }
        @relations.each { @adjacency[it[:subject]] << it[:object]; @adjacency[it[:object]] << it[:subject] }
        @strong.each { @adjacency[it.a] << it.b; @adjacency[it.b] << it.a }
        @adjacency.transform_values!(&:uniq)
        @degree     = @adjacency.transform_values(&:size)
        @community  = Analysis.communities(@adjacency)
        @betweenness = Analysis.betweenness(@adjacency)
        @nodes = @by_id.keys
      end

      # When both A -> B and B -> A are read for has_phenotype (a symmetric
      # predicate read from asymmetric wording), the direction is unsafe: keep
      # the one with clearly more evidence, drop both when it is a tie. This is
      # what stops pairs like "Down syndrome has phenotype partial DiGeorge" from
      # standing next to their own reverse.
      def resolve_directions(relations)
        phenotype = relations.select { it[:predicate] == 'has_phenotype' }
        by_pair = phenotype.group_by { [it[:subject], it[:object]].minmax }
        drop = by_pair.each_with_object(Set.new) do |(_pair, both), set|
          next if both.size < 2 # only one direction seen: nothing to resolve

          strongest = both.max_by { it[:evidence] }
          tie = both.count { it[:evidence] == strongest[:evidence] } > 1
          both.each { set << it unless !tie && it.equal?(strongest) }
        end
        relations.reject { drop.include?(it) }
      end

      # Swanson ABC leads over the RAW co-mention graph. Two entities are a
      # candidate only when they never share an article (@articles_of, which
      # already counts the article's own mentions and its propositions', merges
      # followed). The intermediates B come from the strong graph (typed + strong
      # untyped), skip hubs, skip a name that is part of an endpoint's name, and
      # must tie the two sides through different articles: A and B named together
      # in one article, B and C in another. A lead with no such split is dropped.
      def find_leads(hub_articles: 8, limit: 60)
        middles = @by_id.keys.select { degree_hub?(it, hub_articles) }
        candidates = Hash.new { |hash, key| hash[key] = [] }
        middles.each do |b|
          partners = @adjacency[b].select { @articles_of[it]&.any? }
          partners.combination(2) do |a, c|
            next if @articles_of[a].intersect?(@articles_of[c]) # they do meet: not a gap
            next if substring_pair?(a, c)
            next if topics_of(a).intersect?(topics_of(c)) # one topic's own vocabulary connects nothing new

            via = bridge(a, b, c)
            candidates[[a, c].minmax] << via if via
          end
        end
        rank_leads(candidates, limit)
      end

      # @return [Set<Integer>] the topics of an entity's articles
      def topics_of(id)
        @topic_of ||= @dataset.topics.flat_map { |topic| topic.article_ids.map { [it, topic.id] } }.to_h
        (@topics_of ||= {})[id] ||= @articles_of[id].filter_map { @topic_of[it] }.to_set
      end

      # A usable intermediate: it is named with something, and not a hub (a hub
      # like Down syndrome, in dozens of articles, bridges everything and so
      # tells us nothing). "never" when the entity has no articles.
      def degree_hub?(id, hub_articles)
        n = @articles_of[id]&.size.to_i
        n.between?(1, hub_articles)
      end

      # The evidence for A - B - C: the articles for each side. Returns nil when
      # the two sides are not backed by different articles (a lead whose arms
      # both rest on one article is worthless).
      def bridge(a, b, c)
        ab = (@articles_of[a] & @articles_of[b]).to_a.sort
        bc = (@articles_of[c] & @articles_of[b]).to_a.sort
        return nil if ab.empty? || bc.empty?
        return nil if (ab | bc).size < 2 # both arms on the same single article

        { b:, ab:, bc: }
      end

      # Is one endpoint's name contained in the other's (a synonym or a grain of
      # the same thing, not two things to connect)?
      def substring_pair?(a, b)
        x = @by_id[a]&.name.to_s.downcase
        y = @by_id[b]&.name.to_s.downcase
        return false if x.empty? || y.empty?

        long, short = x.length >= y.length ? [x, y] : [y, x]
        short.length >= 4 && long.include?(short)
      end

      # Score a lead by how many intermediates bridge it, each weighted down by
      # how common it is (a rarer B is a sharper lead). Most telling first.
      def rank_leads(candidates, limit)
        candidates.map do |(a, c), vias|
          strength = vias.sum { 1.0 / Math.log(2 + (@articles_of[it[:b]]&.size || 1)) }
          [a, c, vias, strength]
        end.sort_by { [-it[3], -it[2].size] }.first(limit).map do |a, c, vias, strength|
          { a: node_payload(a), c: node_payload(c), strength: strength.round(3),
            via: vias.sort_by { @articles_of[it[:b]]&.size || 0 }
                     .map { { entity: node_payload(it[:b]), ab: it[:ab], bc: it[:bc] } } }
        end
      end

      # ── selecting ──

      # The strongest untyped edges to draw quietly behind the typed ones; capped
      # so they stay a backdrop and never a hairball.
      def strong_cooccurrence(min_articles, cap: 130)
        @strong.select { it.articles.size >= min_articles }.first(cap).map { cooccurrence_payload(it) }
      end

      # The most important nodes touched by the kept edges, by article count.
      def important_nodes(typed, quiet, limit)
        touched = (typed.flat_map { [it[:subject], it[:object]] } + quiet.flat_map { [it[:a], it[:b]] }).uniq
        touched.sort_by { |id| -(@by_id[id]&.article_ids&.size || 0) }.first(limit).to_set
      end

      # Entities of +type+ that share the most articles with +others+, so that
      # the heatmap fills instead of showing a few cells in a grid of blanks.
      def fillers_of_type(type, others, n)
        sets = others.map { @articles_of[it] }
        of_type(type)
          .map { |id| [id, sets.sum { |set| (@articles_of[id] & set).size }] }
          .reject { it[1].zero? }.sort_by { |id, sum| [-sum, id] }.first(n).map(&:first)
      end

      def of_type(type) = @by_id.values.select { it.type == type.to_s }.map(&:id)

      def cell(row_id, col_id)
        return nil if row_id == col_id

        shared = @articles_of[row_id] & @articles_of[col_id]
        rel = @relations.find { pair?(it[:subject], it[:object], row_id, col_id) }
        return nil if shared.empty? && rel.nil?

        { row: row_id, col: col_id, value: [shared.size, rel ? rel[:evidence] : 0].max,
          articles: shared.to_a.sort, predicate: rel && rel[:predicate], typed: !rel.nil? }
      end

      # Order rows and columns so filled cells gather into blocks: put each row
      # next to its heaviest column and each column next to its heaviest row
      # (a cheap one-pass seriation, enough to read the structure).
      def seriate(row_ids, col_ids, cells)
        weight = cells.to_h { [[it[:row], it[:col]], it[:value]] }
        col_order = col_ids.each_index.to_h { [col_ids[it], it] }
        rows = row_ids.sort_by { |r| heaviest(r, col_ids, col_order, weight) { |c| [r, c] } }
        row_order = rows.each_index.to_h { [rows[it], it] }
        cols = col_ids.sort_by { |c| heaviest(c, rows, row_order, weight) { |r| [r, c] } }
        [rows, cols]
      end

      def heaviest(_id, others, order, weight)
        best = others.max_by { |o| weight[yield(o)] || 0 }
        order[best] || 0
      end

      def pair?(x, y, a, b) = (x == a && y == b) || (x == b && y == a)

      # ── payloads ──

      def node_payload(id)
        entity = @by_id[id]
        return { id:, name: "entity #{id}", type: 'other', articles: 0 } unless entity

        { id:, name: entity.name, type: entity.type, articles: entity.article_ids.size, article_ids: entity.article_ids,
          degree: @degree[id] || 0, community: @community[id], betweenness: (@betweenness[id] || 0).round(2) }
      end

      def cooccurrence_payload(edge) = { a: edge.a, b: edge.b, npmi: edge.npmi, evidence: edge.articles.size, articles: edge.articles }

      def sentence_payload(instance)
        prop = @dataset.proposition(instance.proposition_id)
        subject, object = instance.spans
        { proposition: instance.proposition_id, article: instance.article_id, text: prop&.text,
          subject: subject, object: object, negated: instance.negated }
      end
    end
  end
end
