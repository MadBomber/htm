# frozen_string_literal: true

class HTM
  module Models
    # The first nodes of a dataset ordered by distance, as many as were asked
    # for or as there are
    #
    # The index of the vectors can miss nodes (see HTM::NearestSql, which does
    # the same within one statement). When it did, every vector is compared.
    #
    # @!attribute neighbors [Sequel::Dataset] of nodes, see Node.nearest_neighbors
    # @!attribute limit [Integer] most nodes
    NearestNodes = Data.define(:neighbors, :limit) do
      # @return [Array<Node>] nearest first
      def all
        found = neighbors.limit(limit).all
        short?(found.size) ? compared : found
      end

      # @param count [Integer] nodes that were found
      # @return [Boolean] whether there are more, of those asked for
      def short?(count) = count < limit && count < neighbors.unordered.limit(limit).count

      # No index has the expression this orders by
      #
      # @return [Array<Node>]
      def compared = neighbors.unordered.from_self(alias: :nodes).order(Sequel[:neighbor_distance] + 0).limit(limit).all
    end
  end
end
