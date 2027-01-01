# frozen_string_literal: true

class HTM
  # The SQL for the nodes nearest to a vector, all that were asked for or all there are
  #
  # The HNSW index can answer with fewer nodes than there are, and says nothing
  # about it: when many rows with one vector were rolled back or updated, which
  # can cut the rest of its graph off, and when the nodes of another namespace
  # stand before those that pass the filters. No setting of the index cures
  # either. So the nodes it found are counted. When they are fewer than asked
  # for, those that pass the conditions are counted too, up to the limit, and
  # when there are more the vectors are compared one by one, without the index.
  #
  # Everything is one statement. An answer that is full costs nothing more. A
  # short one costs a count, and only one that misses nodes the comparison.
  #
  # It cannot tell that an answer with enough nodes holds the wrong ones.
  #
  # @example the five nodes nearest to a node n, in a LATERAL join
  #   HTM::NearestSql.new(from: 'nodes m', where: 'm.deleted_at IS NULL AND m.embedding IS NOT NULL',
  #                       distance: 'n.embedding <=> m.embedding', columns: 'm.id', limit: 5).to_sql
  #
  # @!attribute from [String] the table, with its alias
  # @!attribute where [String] SQL condition of the nodes that may be found; they need an embedding
  # @!attribute distance [String] SQL expression the index can order by
  # @!attribute columns [String] SELECT list
  # @!attribute tiebreak [String, nil] ORDER BY list for nodes that are equally near
  # @!attribute limit [Integer] most nodes wanted
  NearestSql = Data.define(:from, :where, :distance, :columns, :tiebreak, :limit) do
    # @param limit [Integer, String]
    # @param tiebreak [String, nil]
    # @param parts [Hash] the other members
    def initialize(limit:, tiebreak: nil, **parts) = super(limit: Integer(limit), tiebreak:, **parts)

    # @return [String] SELECT of the columns and distance. The rows are in no
    #   order, which the caller gives them.
    def to_sql
      <<~SQL.chomp
        WITH indexed AS MATERIALIZED (#{nearest(distance)}),
        answer AS MATERIALIZED (#{short_sql})
        SELECT * FROM indexed WHERE NOT (SELECT short FROM answer)
        UNION ALL
        (#{nearest("(#{distance}) + 0", only_if: '(SELECT short FROM answer)')})
      SQL
    end

    # Whether the index found fewer nodes than there are. CASE, so that the
    # nodes are counted only when the answer is not full.
    #
    # @return [String] SELECT of one Boolean, short
    def short_sql
      there = "SELECT count(*) FROM (SELECT 1 FROM #{from} WHERE #{where} LIMIT #{limit}) there"
      "SELECT CASE WHEN count(*) >= #{limit} THEN FALSE ELSE count(*) < (#{there}) END AS short FROM indexed"
    end

    # @param order [String] the distance, for the index; or an expression of
    #   it that no index has, to compare every vector
    # @param only_if [String, nil] SQL condition without which nothing is read
    # @return [String] SELECT of the nearest nodes
    def nearest(order, only_if: nil)
      conditions = ["(#{where})", *only_if].join(' AND ')
      "SELECT #{columns}, #{distance} AS distance FROM #{from} WHERE #{conditions} ORDER BY #{[order, *tiebreak].join(', ')} LIMIT #{limit}"
    end
  end
end
