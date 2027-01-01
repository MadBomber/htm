# frozen_string_literal: true

require 'digest'

class HTM
  # NodeScope's fields (the class is below)
  NodeScope = Data.define(:ids)

  # Which nodes a search is kept to, chosen by their ids: the node_ids part of
  # HTM::SearchFilters.
  #
  # ids is nil when nothing was chosen, and then every node passes. An empty
  # list is a choice of none, so no node does. An id that is unknown, deleted or
  # in a namespace that is not read matches nothing.
  #
  # @example
  #   HTM::NodeScope.build([15, 12]).conditions('n.id') # => ["n.id = ANY('{12,15}'::bigint[])"]
  #
  class NodeScope
    # The largest id a node can have (bigint)
    MAX_ID = (2**63) - 1

    # @param ids [Array<Integer>, nil] the only nodes to keep; nil for all
    # @return [NodeScope] of each id once, in order
    # @raise [ArgumentError, TypeError] for what is no whole number
    def self.build(ids) = new(ids: ids&.map { Integer(it) }&.uniq&.sort)

    # SQL conditions to AND into a WHERE clause: one array, however many ids
    #
    # @param node_id [String] the node id column, qualified ("nodes.id", "n.id")
    # @return [Array<String>]
    def conditions(node_id) = ids ? ["#{node_id} = ANY('{#{ids.select { it <= MAX_ID }.join(',')}}'::bigint[])"] : []

    # @return [String, nil] what identifies the scope in a cache key: a digest, as the ids can be thousands
    def cache_key = ids && Digest::SHA256.hexdigest(ids.join(','))
  end
end
