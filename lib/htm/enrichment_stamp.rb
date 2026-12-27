# frozen_string_literal: true

require_relative 'namespace'
require_relative 'domain'

class HTM
  # How an enrichment step remembers which nodes it has examined: a
  # timestamp under metadata.enrichment.<kind>, written without touching
  # updated_at (the way the robot teams stamp metadata.robot_review). It
  # tells a node the step found nothing in from one it has not seen yet. A
  # step may record details with it: the stamp is then { at: time, **details }.
  # The steps that read the domain record its profiles that way.
  #
  # @example
  #   HTM::EnrichmentStamp.mark(node.id, :entities)
  #   HTM::Models::Node.exclude(HTM::EnrichmentStamp.stamped(:entities))
  #
  module EnrichmentStamp
    # The metadata key the stamps live under
    KEY = 'enrichment'

    # The kind of a node whose tags are settled: extracted (perhaps none),
    # from its file's subject headings, or inherited
    TAGS = :tags

    # The kinds whose result depends on the domain profiles, which they record
    BY_DOMAIN = [TAGS, :entities].freeze

    module_function

    # Stamps node +node_id+ as examined for +kind+, replacing an earlier stamp,
    # and removes the record of the step having failed (HTM::StepFailures)
    #
    # @param node_id [Integer, Array<Integer>] one node or several
    # @param kind [Symbol, String] the enrichment step, e.g. :entities
    # @param now [Time]
    # @param details [Hash, nil] what the step records with the time
    #   (default: the domain's profiles for a kind of BY_DOMAIN)
    # @return [Integer] rows updated
    #
    def mark(node_id, kind, now: Time.now, details: domain_details(kind))
      time = now.utc.iso8601(6)
      stamp = details ? { 'at' => time, **details } : time
      name = kind.to_s
      nodes = own_nodes(node_id)
      rows = nodes.update(
        metadata: Sequel.lit(
          "jsonb_set(COALESCE(metadata, '{}'::jsonb), ARRAY[?], " \
          "COALESCE(metadata->?, '{}'::jsonb) || jsonb_build_object(?::text, ?::jsonb))",
          KEY, KEY, name, stamp.to_json
        )
      )
      # After the stamp, so that a failure recorded meanwhile goes too
      HTM.db[:step_failures].where(node_id: nodes.select(:id), step: name).delete
      rows
    end

    # @param kind [Symbol, String]
    # @return [Hash, nil] the profiles of the current namespace's domain
    #
    def domain_details(kind) = ({ 'domain' => HTM::Domain.active.names } if BY_DOMAIN.include?(kind.to_sym))

    # The profiles in a node's stamp for +kind+, as the details of another
    # stamp: for a result that is taken over from that node
    #
    # @param node [HTM::Models::Node, Hash] with its metadata
    # @param kind [Symbol, String]
    # @return [Hash, nil] nil for a stamp without profiles, or none
    #
    def recorded_domain(node, kind)
      stamp = node[:metadata].to_h.dig(KEY, kind.to_s)
      stamp.slice('domain') if stamp.is_a?(Hash)
    end

    # Removes node +node_id+'s stamp for +kind+, so the step examines it again
    #
    # @param node_id [Integer]
    # @param kind [Symbol, String]
    # @return [Integer] rows updated
    #
    def clear(node_id, kind)
      own_nodes(node_id).update(metadata: Sequel.lit("metadata #- ARRAY[?, ?]", KEY, kind.to_s))
    end

    # The nodes a stamp may be written to: those in the current namespace
    #
    # @param ids [Integer, Array<Integer>]
    # @return [Sequel::Dataset]
    #
    def own_nodes(ids) = HTM.db[:nodes].where(id: ids).where(HTM::Namespace.condition(:nodes))

    # Whether a node, as it was read, carries a stamp for +kind+
    #
    # @param node [HTM::Models::Node]
    # @param kind [Symbol, String]
    # @return [Boolean]
    #
    def on?(node, kind)
      stamps = node.metadata.to_h[KEY]
      stamps.is_a?(Hash) && stamps.key?(kind.to_s)
    end

    # SQL condition: the node carries a stamp for +kind+
    #
    # @param kind [Symbol, String]
    # @return [Sequel::LiteralString]
    #
    def stamped(kind)
      Sequel.lit("COALESCE(jsonb_exists(nodes.metadata->?, ?), false)", KEY, kind.to_s)
    end

    # SQL condition: the node carries a stamp for +kind+ that was made under
    # other domain profiles than those the current namespace has now. A stamp
    # without profiles is from before a namespace could have its own, and
    # counts as made under domain.profiles.
    #
    # @param kind [Symbol, String] one of BY_DOMAIN
    # @return [Sequel::SQL::BooleanExpression]
    #
    def under_other_domain(kind)
      stamped(kind) & Sequel.lit(
        "COALESCE(nodes.metadata #> ARRAY[?, ?, 'domain'], ?::jsonb) <> ?::jsonb",
        KEY, kind.to_s, HTM.config.domain_profiles.to_json, HTM::Domain.active.names.to_json
      )
    end
  end
end
