# frozen_string_literal: true

class HTM
  # TagScope's fields (the class is below)
  TagScope = Data.define(:groups)

  # Which tags a search's nodes must be under: the tag part of
  # HTM::SearchFilters.
  #
  # groups holds one list of tag names per requirement, and a node passes
  # when it is under a tag from every list. A node is under a tag when it
  # carries that tag or one below it ("database" finds "database:postgresql"),
  # and, with a controlled vocabulary, when another position of its tag's term
  # is (HTM::TagVocabulary.under_sql).
  #
  # @example
  #   HTM::TagScope.build(tags: ['database', 'web'], tag_match: :all).conditions('n.id')
  #   # => ["n.id IN (...)", "n.id IN (...)"]
  #
  class TagScope
    # The scope that keeps every node
    NONE = new(groups: [].freeze)

    # @param tags [Array<String>, nil] tag names; none for no filter
    # @param tag_match [Symbol, String, nil] :any (default) of the tags, or :all of them
    # @return [TagScope]
    # @raise [HTM::ValidationError] for an unknown match mode
    def self.build(tags: nil, tag_match: :any)
      match = HTM::EntityScope.match!(tag_match, 'tag_match')
      names = Array(tags).map(&:to_s).uniq
      return NONE if names.empty?

      new(groups: match == :all ? names.map { [it] } : [names])
    end

    # @return [Boolean] true when the scope filters nothing
    def none? = groups.empty?

    # SQL conditions to AND into a WHERE clause
    #
    # @param node_id [String] the node id column, qualified ("nodes.id", "n.id")
    # @return [Array<String>]
    def conditions(node_id) = groups.map { "#{node_id} IN (#{nodes_under_sql(it)})" }

    # @return [Array] values identifying the scope in a cache key
    def cache_key = groups

    private

    # @param names [Array<String>]
    # @return [String] SELECT of the ids of the nodes under any of the tags
    def nodes_under_sql(names)
      under = names.map { HTM::TagVocabulary.under_sql('ft', HTM.db.literal(it)) }.join(' OR ')
      'SELECT fnt.node_id FROM node_tags fnt JOIN tags ft ON ft.id = fnt.tag_id ' \
        "WHERE fnt.deleted_at IS NULL AND ft.deleted_at IS NULL AND #{HTM::Namespace.sql('ft')} AND (#{under})"
    end
  end
end
