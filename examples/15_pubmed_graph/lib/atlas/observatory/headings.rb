# frozen_string_literal: true

module Atlas
  class Observatory
    # The tree of MeSH headings. An article with two headings of a branch counts
    # once in the branch, so what is below a heading may add up to more than it.
    module Headings
      ROOT = 'all'

      module_function

      # @param headings [Hash{Dataset::Tag => Array<Integer>}] articles of each heading
      # @return [Array<Hash>] every heading and every branch above one: id: its path;
      #   up: the path above; depth:; tag: the tag's id when articles have the heading
      #   itself; from:, to: its place between 0 and 1, inside the place of the one above,
      #   shared out by the articles of the headings beside it
      def tree(headings)
        nodes = { [] => { articles: [], tag: nil } }
        headings.each do |tag, articles|
          levels = tag.levels
          (0..levels.size).each { |depth| (nodes[levels.first(depth)] ||= { articles: [], tag: nil })[:articles] |= articles }
          nodes[levels][:tag] = tag.id
        end
        below = nodes.keys.reject(&:empty?).group_by { it[0...-1] }
        place([], nodes, below, 0.0, 1.0)
      end

      def place(path, nodes, below, from, to)
        node     = nodes[path]
        children = below.fetch(path, []).sort_by { |child| [-nodes[child][:articles].size, child.last] }
        whole    = children.sum { nodes[it][:articles].size }
        start    = from
        placed   = children.flat_map do |child|
          stop   = start + ((to - from) * nodes[child][:articles].size / whole)
          branch = place(child, nodes, below, start, stop)
          start  = stop
          branch
        end
        [{ id: path.empty? ? ROOT : path.join(':'), up: path.empty? ? nil : path[0...-1].join(':').then { it.empty? ? ROOT : it },
           name: path.empty? ? 'All headings' : words(path.last), depth: path.size, tag: node[:tag], articles: node[:articles],
           children: children.size, from: from.round(6), to: to.round(6) }] + placed
      end

      def words(level) = level.tr('-', ' ').sub(/\A[[:lower:]]/, &:upcase)
    end
  end
end
