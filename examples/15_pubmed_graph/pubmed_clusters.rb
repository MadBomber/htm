# frozen_string_literal: true

# Finds topics in the graph that PubmedGraph.build made. It calls no model.
#
# 1. Two articles are close when they, or their propositions, name the same
#    entities, have the same tags, or have similar text. An entity or tag that
#    many articles share counts for little: "Down syndrome" is in most of them.
# 2. Each article keeps its closest few, and the Louvain method finds the groups
#    that have more such ties inside than to other groups.
# 3. A proposition goes with its article. An entity or a tag goes with the
#    cluster that has most of its articles, or with none when no cluster has.
# 4. A cluster is named after the entities and tags that set it apart.
module PubmedClusters
  NEIGHBOURS  = 8   # ties an article keeps
  RESOLUTION  = 2.0 # higher gives more and smaller clusters
  NAME_TERMS  = 3
  SHARED_BY   = 2   # articles of a cluster that must have a term for its name
  COMMON      = 0.2 # a term on more than this share of all articles names no cluster, unless most of them are in it

  module_function

  # @param graph [Hash] see PubmedGraph.build
  # @return [Hash] clusters: [{ name:, articles: }], largest first;
  #   membership: cluster position of each point, or -1
  def build(graph, keep: NEIGHBOURS, resolution: RESOLUTION)
    points, layers = graph.values_at(:points, :layers)
    owners   = owners(points, layers[:derived])
    terms    = terms(owners, layers[:mentions] + layers[:tagged])
    articles = points.each_index.select { points[it][:kind] == 'article' }
    ties     = nearest(ties(terms, similarity(owners, layers[:similar], graph[:weights]), articles.size), keep:)
    wordings = wordings(terms, points)
    groups   = communities(articles, ties, resolution:).sort_by { [-it.size, it.min] }
    cluster  = groups.each_with_index.flat_map { |group, position| group.map { |article| [article, position] } }.to_h

    {
      clusters: groups.map { |group| { name: name(group, wordings, articles.size) || points[group.first][:label], articles: group.size } },
      membership: points.each_index.map do |point|
        owners.key?(point) ? cluster.fetch(owners[point], -1) : home(terms[point], cluster)
      end
    }
  end

  # @return [Hash{Integer => Integer}] article of each article and proposition
  def owners(points, derived)
    own = points.each_index.select { points[it][:kind] == 'article' }.to_h { [it, it] }
    derived.each_slice(2) { |proposition, article| own[proposition] ||= article if points[article][:kind] == 'article' }
    own
  end

  # @param lines [Array<Integer>] memory and term, in turn
  # @return [Hash{Integer => Array<Integer>}] articles of each entity and tag
  def terms(owners, lines)
    lines.each_slice(2).with_object({}) do |(memory, term), found|
      (found[term] ||= []) << owners[memory] if owners.key?(memory)
    end.transform_values(&:uniq)
  end

  # @return [Hash{Array => Float}] for two articles, the weights of the similar
  #   lines between them, less for articles with many of those lines
  def similarity(owners, lines, weights)
    sums   = Hash.new(0.0)
    totals = Hash.new(0.0)
    lines.each_slice(2).zip(weights) do |(from, to), weight|
      pair = owners.values_at(from, to)
      next if pair.include?(nil) || pair.uniq.one?

      sums[pair.minmax] += weight
      pair.each { totals[it] += weight }
    end
    sums.to_h { |pair, sum| [pair, sum / Math.sqrt(totals[pair[0]] * totals[pair[1]])] }
  end

  # @param count [Integer] all articles
  # @return [Hash{Array => Float}] how close two articles are: the cosine of
  #   their terms, each weighted by how rare it is, plus their similarity
  def ties(terms, similarity, count)
    dots    = Hash.new(0.0)
    squares = Hash.new(0.0)
    terms.each_value do |articles|
      rarity = Math.log(count.to_f / articles.size)**2
      articles.each { squares[it] += rarity }
      articles.sort.combination(2) { |pair| dots[pair] += rarity }
    end
    close = dots.select { |_pair, dot| dot.positive? }
                .to_h { |pair, dot| [pair, dot / Math.sqrt(squares[pair[0]] * squares[pair[1]])] }
    close.merge(similarity) { |_pair, by_terms, by_text| by_terms + by_text }
  end

  # @return [Hash{Array => Float}] the ties that are among the strongest of
  #   one of their articles
  def nearest(ties, keep: NEIGHBOURS)
    by_article = Hash.new { |hash, key| hash[key] = [] }
    ties.each { |pair, weight| pair.each { |article| by_article[article] << [pair, weight] } }
    by_article.values.flat_map { |own| own.max_by(keep) { |pair, weight| [weight, pair] } }.to_h
  end

  # The Louvain method: move members to the neighbouring group that raises
  # modularity most, then do the same with the groups as members
  #
  # @param members [Array]
  # @param ties [Hash{Array => Float}] weight of each pair
  # @return [Array<Array>] members of each group
  def communities(members, ties, resolution: RESOLUTION)
    groups = members.map { [it] }
    edges  = ties.map { |pair, weight| [*pair.map { members.index(it) }, weight] }
    loop do
      assigned = settle(groups.size, edges, resolution)
      labels   = assigned.uniq
      return groups if labels.size == groups.size

      place  = labels.each_with_index.to_h
      merged = labels.map { [] }
      groups.each_with_index { |group, position| merged[place[assigned[position]]].concat(group) }
      sums = Hash.new(0.0)
      edges.each { |from, to, weight| sums[[place[assigned[from]], place[assigned[to]]].minmax] += weight }
      groups = merged
      edges  = sums.map { |pair, weight| [*pair, weight] }
    end
  end

  # @return [Array<Integer>] group of each of +size+ members, once no move helps
  def settle(size, edges, resolution)
    group  = (0...size).to_a
    degree = Array.new(size, 0.0)
    beside = Array.new(size) { Hash.new(0.0) }
    edges.each do |from, to, weight|
      degree[from] += weight
      degree[to]   += weight
      next if from == to

      beside[from][to] += weight
      beside[to][from] += weight
    end
    double = degree.sum
    return group if double.zero?

    total = degree.dup
    moved = true
    while moved
      moved = false
      size.times do |member|
        here = group[member]
        total[here] -= degree[member]
        pull = Hash.new(0.0)
        beside[member].each { |other, weight| pull[group[other]] += weight }
        gain = ->(target) { pull.fetch(target, 0.0) - (resolution * total[target] * degree[member] / double) }
        best = pull.keys.max_by(&gain)
        best = here if best.nil? || gain.(best) <= gain.(here) + 1e-9
        total[best] += degree[member]
        next if best == here

        group[member] = best
        moved = true
      end
    end
    group
  end

  # @param articles [Array<Integer>, nil] articles of an entity or tag
  # @return [Integer] the cluster with more than half of them, or -1
  def home(articles, cluster)
    position, count = articles.to_a.map { cluster[it] }.tally.max_by(&:last)
    count && count * 2 > articles.size ? position : -1
  end

  # Tags such as a:down-syndrome and b:down-syndrome are one wording
  #
  # @return [Hash{String => Array<Integer>}] articles of each wording
  def wordings(terms, points)
    terms.group_by { |term, _articles| plain(points[term][:label]).downcase }
         .to_h { |_key, same| [plain(points[same.first.first][:label]), same.flat_map(&:last).uniq] }
  end

  # @param group [Array<Integer>] its articles
  # @param count [Integer] all articles
  # @return [String, nil] the wordings that are more common in the group than
  #   elsewhere, or nil when its articles share none
  def name(group, wordings, count)
    ranked = wordings.filter_map do |wording, articles|
      found = (articles & group).size
      next if found < [SHARED_BY, group.size].min || (articles.size > COMMON * count && found * 2 <= articles.size)

      [-found * Math.log(count.to_f * found / (articles.size * group.size)), wording]
    end
    chosen = ranked.sort.each_with_object([]) { |(_score, wording), kept| kept << wording unless kept.any? { alike?(it, wording) } }
    chosen.first(NAME_TERMS).join(', ') unless chosen.empty?
  end

  # @return [String] an entity's name, or the last part of a tag, in words
  def plain(label) = label.split(':').last.tr('-', ' ')

  # @return [Boolean] whether two terms say the same in a name
  def alike?(one, other)
    one, other = [one, other].map { it.downcase.scan(/[[:alnum:]]+/).map { |word| word.delete_suffix('s') } }
    (one & other).any?
  end
end
