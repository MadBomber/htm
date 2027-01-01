# frozen_string_literal: true

require_relative 'namespaced'

class HTM
  module Models
    # NodeLink: how one node replaced, absorbed or derives from another.
    #
    # Read a row as "from KIND to":
    #
    # - supersedes:    from is the newer state, to the state it replaced
    # - merged_into:   from is a duplicate folded into to
    # - archived_into: from is a cold node the digest to replaced
    # - derived_from:  from rests on to (its evidence): a proposition on its
    #                  source, a digest on what it archives
    # - refers_to:     from mentions to
    # - confirms:      from is evidence that upgraded to to asserted
    #                  (prior_status keeps what to was before)
    # - contradicts:   from and to conflict and both were kept
    #
    # The first three are a node's history (HTM#timeline walks them through
    # soft-deleted nodes); the others are not. process names what made the
    # link (see PROCESSES).
    class NodeLink < Sequel::Model(:node_links)
      extend Namespaced::ClassMethods

      KINDS         = %w[supersedes merged_into archived_into derived_from refers_to confirms contradicts].freeze
      HISTORY_KINDS = %w[supersedes merged_into archived_into].freeze
      PROCESSES     = %w[caller proposition_job archivist consolidator contradiction_detector dedup].freeze
      TRANSITIONS   = HTM::TRANSITIONS

      many_to_one :from_node, class: 'HTM::Models::Node', key: :from_node_id
      many_to_one :to_node, class: 'HTM::Models::Node', key: :to_node_id
      many_to_one :robot, class: 'HTM::Models::Robot', key: :robot_id

      plugin :validation_helpers

      def validate
        super
        validates_presence %i[from_node_id to_node_id kind]
        validates_includes KINDS, :kind
        validates_includes TRANSITIONS, :transition, allow_nil: true
        validates_includes PROCESSES, :process, allow_nil: true
        validates_includes HTM::Epistemics::STATUSES, :prior_status, allow_nil: true
        errors.add(:to_node_id, 'cannot link a node to itself') if from_node_id && from_node_id == to_node_id
      end

      dataset_module do
        def history = where(kind: HISTORY_KINDS)

        def of_kind(kind) = where(kind: kind.to_s)

        # Links touching any of +ids+ at either end
        def touching(ids) = where(Sequel.|({ from_node_id: ids }, { to_node_id: ids }))

        # Ids (from_node_id) of the nodes the propositions job stored: the
        # one definition of "this node is a proposition of another node"
        def proposition_ids = of_kind(:derived_from).where(process: 'proposition_job').select(:from_node_id)
      end

      # A row is in the namespace of its node
      keep_to_namespace_of :nodes, :from_node_id

      # SQL condition: the nodes +a_sql+ and +b_sql+ are not a proposition and
      # its source, nor two propositions of one source
      #
      # Such nodes say the same thing by construction, so a nearest-neighbor
      # search that wants to learn something leaves them out.
      #
      # @param a_sql [String] SQL expression of one node id
      # @param b_sql [String] SQL expression of the other node id
      # @return [String]
      #
      def self.unrelated_by_derivation_sql(a_sql, b_sql)
        <<~SQL.chomp
          NOT EXISTS (
            SELECT 1 FROM node_links d
            WHERE d.kind = 'derived_from'
              AND ((d.from_node_id = #{b_sql} AND d.to_node_id = #{a_sql})
                   OR (d.from_node_id = #{a_sql} AND d.to_node_id = #{b_sql}))
          )
          AND NOT EXISTS (
            SELECT 1 FROM node_links dt
            JOIN node_links dm ON dm.kind = 'derived_from' AND dm.to_node_id = dt.to_node_id
            WHERE dt.kind = 'derived_from' AND dt.from_node_id = #{a_sql} AND dm.from_node_id = #{b_sql}
          )
        SQL
      end

      # The active nodes of the namespace nearest to another one that are not
      # related to it by derivation (see .unrelated_by_derivation_sql), for a
      # LATERAL join and HTM::Namespace.fetch
      #
      # @param table [String] alias of what has the other node's id and embedding
      # @param limit [Integer] most nodes
      # @return [String] SELECT of id and distance (see HTM::NearestSql)
      #
      def self.nearest_unrelated_sql(table, limit:)
        conditions = ['m.deleted_at IS NULL', 'IN_NAMESPACE(m)', 'm.embedding IS NOT NULL', "m.id <> #{table}.id",
                      unrelated_by_derivation_sql("#{table}.id", 'm.id')]
        HTM::NearestSql.new(from: 'nodes m', where: conditions.join(' AND '), columns: 'm.id',
                            distance: "#{table}.embedding <=> m.embedding", limit:).to_sql
      end

      # Records a link, or updates the reason, transition, robot, process
      # and prior status of the one already there
      #
      # @param from [Integer] node id the link starts at
      # @param to [Integer] node id it points to
      # @param kind [String, Symbol] one of KINDS
      # @param details [Hash] reason:, transition:, robot_id:, process:, prior_status: (see .link_values)
      # @return [NodeLink]
      # @raise [ArgumentError] for an unknown kind, transition, process or detail, or a self-link
      #
      def self.link(from:, to:, kind:, **details)
        values = link_values(**details)
        ends   = { from_node_id: from.to_i, to_node_id: to.to_i, kind: kind.to_s }
        link   = first(ends)
        return link.update(values.compact) if link

        create(**ends, **values)
      rescue Sequel::ValidationFailed => e
        raise ArgumentError, e.message
      end

      # The column values .link records besides the link's ends
      #
      # @param reason [String, nil] why the change was made (blank becomes nil)
      # @param transition [String, Symbol, nil] removed, restored or changed (supersedes only)
      # @param robot_id [Integer, nil] robot recording the link
      # @param process [String, Symbol, nil] what made the link (one of PROCESSES)
      # @param prior_status [String, nil] for confirms: the node's status before
      # @return [Hash] { reason:, transition:, robot_id:, process:, prior_status: }
      # @raise [ArgumentError] for an unknown keyword
      #
      def self.link_values(reason: nil, transition: nil, robot_id: nil, process: nil, prior_status: nil)
        { reason: reason.to_s.strip.then { it.empty? ? nil : it }, transition: transition&.to_s, robot_id:,
          process: process&.to_s, prior_status: }
      end

      # The node that holds the newer state: from for supersedes, to for
      # merged_into and archived_into
      def newer_id = kind == 'supersedes' ? from_node_id : to_node_id

      # The node the change retired
      def older_id = kind == 'supersedes' ? to_node_id : from_node_id
    end
  end
end
