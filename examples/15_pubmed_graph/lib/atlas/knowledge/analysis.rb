# frozen_string_literal: true

module Atlas
  module Knowledge
    # What makes the graph interesting, read from an undirected adjacency of
    # entity ids: communities (label propagation), bridges (betweenness, Brandes)
    # and gaps (Swanson's ABC: two entities that share several neighbours but
    # never appear together — a lead, not a finding). All of it is pure graph
    # arithmetic, tested without a database.
    #
    # The adjacency is Hash{id => Set/Array of neighbour ids}; weights are not
    # used, so caller should pass the edges it wants counted (typed + strong
    # untyped) already filtered.
    module Analysis
      Gap = Data.define(:a, :c, :shared) # a, c: entity ids; shared: common neighbour ids

      module_function

      # Communities by label propagation (Raghavan 2007), made repeatable by
      # visiting nodes in id order and breaking ties by smallest label.
      #
      # @param adjacency [Hash{Object => Enumerable}]
      # @param rounds [Integer] passes before giving up on a stable labelling
      # @return [Hash{Object => Integer}] node => community label (a member id)
      def communities(adjacency, rounds: 20)
        label = adjacency.keys.to_h { [it, it] }
        order = adjacency.keys.sort
        rounds.times do
          changed = false
          order.each do |node|
            best = dominant_label(adjacency[node], label, label[node])
            next if best == label[node]

            label[node] = best
            changed = true
          end
          break unless changed
        end
        label
      end

      # @return [Object] the label most of +neighbours+ carry; +current+ on a tie or when alone
      def dominant_label(neighbours, label, current)
        tally = Hash.new(0)
        neighbours.each { tally[label[it]] += 1 }
        return current if tally.empty?

        top = tally.values.max
        tally.select { |_lab, n| n == top }.keys.min
      end

      # Betweenness centrality (Brandes 2001) on the unweighted graph: how often
      # a node lies on shortest paths between others. High means a bridge.
      #
      # @param adjacency [Hash{Object => Enumerable}]
      # @return [Hash{Object => Float}] node => score (undirected, so halved)
      def betweenness(adjacency)
        nodes = adjacency.keys
        score = nodes.to_h { [it, 0.0] }
        nodes.each { |source| accumulate(source, adjacency, score) }
        score.transform_values { it / 2.0 }
      end

      # One Brandes single-source pass, adding its dependencies into +score+.
      def accumulate(source, adjacency, score)
        stack, paths, dist = [], Hash.new(0), {}
        preds = Hash.new { |hash, key| hash[key] = [] }
        paths[source] = 1
        dist[source] = 0
        queue = [source]
        until queue.empty?
          node = queue.shift
          stack << node
          adjacency[node].each do |nbr|
            unless dist.key?(nbr)
              dist[nbr] = dist[node] + 1
              queue << nbr
            end
            if dist[nbr] == dist[node] + 1
              paths[nbr] += paths[node]
              preds[nbr] << node
            end
          end
        end
        delta = Hash.new(0.0)
        until stack.empty?
          node = stack.pop
          preds[node].each { delta[it] += (paths[it].to_f / paths[node]) * (1 + delta[node]) }
          score[node] += delta[node] if node != source
        end
      end

      # Swanson's ABC gaps: entities A and C that never share an article yet
      # share at least +min_shared+ neighbours B. Each is a hypothesis to check,
      # with the intermediates that suggest it.
      #
      # @param adjacency [Hash{Object => Enumerable}] the "mentioned together" graph
      # @param min_shared [Integer] fewest common neighbours a lead needs
      # @param limit [Integer] most leads to return
      # @return [Array<Gap>] most shared neighbours first
      def gaps(adjacency, min_shared: 3, limit: 120)
        neighbour = adjacency.transform_values { |list| list.to_a.to_set }
        found = []
        nodes = adjacency.keys.sort
        nodes.combination(2) do |a, c|
          next if neighbour[a].include?(c) # already appear together

          shared = neighbour[a] & neighbour[c]
          shared.delete(a)
          shared.delete(c)
          found << Gap.new(a:, c:, shared: shared.to_a.sort) if shared.size >= min_shared
        end
        found.sort_by { -it.shared.size }.first(limit)
      end
    end
  end
end
