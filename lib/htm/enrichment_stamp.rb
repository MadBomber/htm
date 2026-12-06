# frozen_string_literal: true

class HTM
  # How an enrichment step remembers which nodes it has examined: a
  # timestamp under metadata.enrichment.<kind>, written without touching
  # updated_at (the way the robot teams stamp metadata.robot_review). It
  # tells a node the step found nothing in from one it has not seen yet.
  #
  # @example
  #   HTM::EnrichmentStamp.mark(node.id, :entities)
  #   HTM::Models::Node.exclude(HTM::EnrichmentStamp.stamped(:entities))
  #
  module EnrichmentStamp
    # The metadata key the stamps live under
    KEY = 'enrichment'

    module_function

    # Stamps node +node_id+ as examined for +kind+, replacing an earlier stamp
    #
    # @param node_id [Integer]
    # @param kind [Symbol, String] the enrichment step, e.g. :entities
    # @param now [Time]
    # @return [Integer] rows updated
    #
    def mark(node_id, kind, now: Time.now)
      HTM.db[:nodes].where(id: node_id).update(
        metadata: Sequel.lit(
          "jsonb_set(COALESCE(metadata, '{}'::jsonb), ARRAY[?], " \
          "COALESCE(metadata->?, '{}'::jsonb) || jsonb_build_object(?::text, ?::text))",
          KEY, KEY, kind.to_s, now.utc.iso8601(6)
        )
      )
    end

    # Removes node +node_id+'s stamp for +kind+, so the step examines it again
    #
    # @param node_id [Integer]
    # @param kind [Symbol, String]
    # @return [Integer] rows updated
    #
    def clear(node_id, kind)
      HTM.db[:nodes].where(id: node_id).update(metadata: Sequel.lit("metadata #- ARRAY[?, ?]", KEY, kind.to_s))
    end

    # SQL condition: the node carries a stamp for +kind+
    #
    # @param kind [Symbol, String]
    # @return [Sequel::LiteralString]
    #
    def stamped(kind)
      Sequel.lit("COALESCE(jsonb_exists(nodes.metadata->?, ?), false)", KEY, kind.to_s)
    end
  end
end
