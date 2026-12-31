# frozen_string_literal: true

class HTM
  module Domain
    # Works out where each term of a taxonomy is, from the broader terms it names
    #
    # Published taxonomies are not trees: a term may have several broader
    # terms, and a term high up in the Gene Ontology is reached by thousands
    # of routes. A term gets one position by the shortest route from a top
    # term, and one more for each other broader term, by that term's own
    # shortest route. So the number of positions is the number of broader
    # terms, never the number of routes.
    class Hierarchy
      # @param labels [Hash{String => String}] term id => label
      # @param broader [Hash{String => Array<String>}] term id => ids of its broader terms;
      #   ids that are not in +labels+ are ignored
      def initialize(labels, broader)
        @labels   = labels
        @broader  = labels.keys.to_h { |id| [id, broader.fetch(id, []).uniq.select { labels.key?(it) && it != id }] }
        @narrower = Hash.new { |narrower, id| narrower[id] = [] }
        @broader.each { |id, above| above.each { @narrower[it] << id } }
        @routes = {}
        find_routes
      end

      # @param id [String]
      # @return [Array<Array<String>>] the term's positions, the shortest first,
      #   each the labels from a top term down to the term
      def positions(id)
        label = @labels.fetch(id)
        above = @broader.fetch(id).map { @routes.fetch(it) }.reject { it.include?(id) }
        above = above.sort_by { |route| [route.size, route] }
        above.empty? ? [[label]] : above.map { |route| [*route.map { @labels.fetch(it) }, label] }
      end

      private

      # Give every term its shortest route: breadth first from the top terms,
      # in the order of their ids so that the file's order does not matter.
      # Terms only reachable from each other (a cycle in the published file)
      # are left over; the first of them is then taken as a top term.
      def find_routes
        ids = @labels.keys.sort
        walk(ids.select { @broader.fetch(it).empty? })
        ids.each { |id| walk([id]) unless @routes.key?(id) }
      end

      # @param tops [Array<String>] ids to start from
      # @return [void]
      def walk(tops)
        tops.each { @routes[it] = [it] }
        queue = tops
        queue = queue.flat_map { extend_route(it) } until queue.empty?
      end

      # Route the terms directly below +id+ that have no route yet
      #
      # @return [Array<String>] those terms
      def extend_route(id)
        route = @routes.fetch(id)
        fresh = @narrower.fetch(id, []).reject { @routes.key?(it) }.sort
        fresh.each { @routes[it] = [*route, it] }
      end
    end
  end
end
