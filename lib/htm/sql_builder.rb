# frozen_string_literal: true

require "forwardable"

class HTM
  # SQL building utilities for constructing safe, parameterized queries
  #
  # Provides class methods for building SQL conditions for:
  # - Timeframe filtering (single range or multiple ranges)
  # - Metadata filtering (JSONB containment)
  # - Embedding conversion to pgvector sparsevec literals (SQL injection prevention)
  # - LIKE pattern sanitization (wildcard injection prevention)
  #
  # All methods use proper escaping and parameterization to prevent SQL injection.
  #
  # @example Build a timeframe condition
  #   HTM::SqlBuilder.timeframe_condition(1.week.ago..Time.now)
  #   # => "(created_at BETWEEN '2024-01-01' AND '2024-01-08')"
  #
  # @example Build a metadata condition
  #   HTM::SqlBuilder.metadata_condition({ priority: "high" })
  #   # => "(metadata @> '{\"priority\":\"high\"}'::jsonb)"
  #
  # @example Sanitize an embedding
  #   HTM::SqlBuilder.sanitize_embedding([0.1, 0.2, 0.3])
  #   # => "{1:0.1,2:0.2,3:0.3}/2000"
  #
  # @example Sanitize a LIKE pattern
  #   HTM::SqlBuilder.sanitize_like_pattern("test%pattern")
  #   # => "test\\%pattern"
  #
  class SqlBuilder
    # Declared dimension of the nodes.embedding sparsevec column
    MAX_EMBEDDING_DIMENSION = 2000

    # pgvector's HNSW index on sparsevec accepts at most this many non-zero elements
    MAX_SPARSE_NONZERO = 1000

    extend SingleForwardable

    # Embedding conversions are part of SqlBuilder's API; Sparsevec does the work
    def_delegators "HTM::SqlBuilder::Sparsevec",
                   :sanitize_embedding, :parse_embedding, :finite_number?,
                   :validate_embedding_shape!, :validate_embedding_values!, :validate_embedding_sparsity!

    # Conversion between dense embedding Arrays and pgvector sparsevec literals,
    # with the validation that keeps anything but finite numbers out of the SQL
    module Sparsevec
      class << self
        # Convert an embedding to a pgvector sparsevec literal
        #
        # Validates that all values are finite numbers, drops zeros, and writes the
        # remaining values with 1-based positions. Only numbers reach the SQL, so
        # the result is safe to bind or quote.
        #
        # @param embedding [Array<Numeric>] Dense embedding vector
        # @param dimension [Integer] Declared sparsevec dimension
        # @return [String] Sparsevec literal (e.g., "{1:0.1,3:0.3}/2000")
        # @raise [ArgumentError] If the embedding is empty, too long, or not numeric
        #
        def sanitize_embedding(embedding, dimension: MAX_EMBEDDING_DIMENSION)
          validate_embedding_shape!(embedding, dimension)
          validate_embedding_values!(embedding)
          validate_embedding_sparsity!(embedding)

          "{#{entries(embedding).join(',')}}/#{dimension}"
        end

        # The "position:value" entries of a sparsevec literal: 1-based positions,
        # zeros dropped
        #
        # @param embedding [Array<Numeric>] Dense embedding of finite numbers
        # @return [Array<String>] e.g. ["1:0.1", "3:0.3"]
        #
        def entries(embedding)
          embedding.each_with_index.filter_map do |value, index|
            number = value.to_f
            "#{index + 1}:#{number}" unless number.zero?
          end
        end

        # Parse a pgvector sparsevec literal into a dense Array
        #
        # @param raw [String, Array, nil] Sparsevec text (e.g., "{1:0.1,3:0.3}/2000")
        # @param length [Integer, nil] Length of the returned Array; defaults to the
        #   highest non-zero position
        # @return [Array<Float>, nil] Dense embedding
        #
        def parse_embedding(raw, length: nil)
          return nil if raw.nil?
          return raw.map(&:to_f) if raw.is_a?(Array)

          densify(pairs(raw.to_s), *length)
        end

        # The [index, value] pairs of a sparsevec literal, with 0-based indexes
        #
        # @param text [String] Sparsevec text (e.g., "{1:0.1,3:0.3}/2000")
        # @return [Array<Array(Integer, Float)>]
        # @raise [ArgumentError] If +text+ is not a sparsevec literal
        #
        def pairs(text)
          body = text[/\{([^}]*)\}/, 1] or raise ArgumentError, "Not a sparsevec literal: #{text[0, 40]}"
          body.split(',').map do |pair|
            index, value = pair.split(':')
            [index.to_i - 1, value.to_f]
          end
        end

        # @param pairs [Array<Array(Integer, Float)>] 0-based [index, value] pairs
        # @return [Integer] Length that reaches the highest index (0 when empty)
        #
        def dense_length(pairs) = (pairs.map(&:first).max || -1) + 1

        # +size+ zeros with +pairs+ filled in; pairs past +size+ are dropped
        #
        # @param pairs [Array<Array(Integer, Float)>] 0-based [index, value] pairs
        # @param size [Integer] Length of the result (default: up to the highest index)
        # @return [Array<Float>]
        #
        def densify(pairs, size = dense_length(pairs))
          dense = Array.new(size, 0.0)
          pairs.each { |index, value| dense[index] = value if index < size }
          dense
        end

        # Raise unless +embedding+ is a non-empty Array no longer than +dimension+
        #
        # @param embedding [Object] Candidate embedding
        # @param dimension [Integer] Declared sparsevec dimension
        # @raise [ArgumentError] If the shape is wrong
        #
        def validate_embedding_shape!(embedding, dimension)
          raise ArgumentError, "Embedding must be an Array, got #{embedding.class}" unless embedding.is_a?(Array)
          raise ArgumentError, "Embedding cannot be empty" if embedding.empty?
          size = embedding.length
          return if size <= dimension

          raise ArgumentError, "Embedding has #{size} dimensions, more than #{dimension}"
        end

        # Raise unless every value in +embedding+ is a finite number
        #
        # @param embedding [Array] Candidate embedding
        # @raise [ArgumentError] Naming up to five offending indexes
        #
        def validate_embedding_values!(embedding)
          invalid = embedding.each_with_index.reject { |value, _index| finite_number?(value) }
          return if invalid.empty?

          sample = invalid.first(5).map { |value, index| "index #{index}: #{value.inspect}" }.join(", ")
          raise ArgumentError, "Embedding contains invalid values at #{sample}"
        end

        # Raise if +embedding+ has more non-zero values than the HNSW index allows
        #
        # @param embedding [Array<Numeric>] Embedding of finite numbers
        # @raise [ArgumentError] If there are more than MAX_SPARSE_NONZERO non-zero values
        #
        def validate_embedding_sparsity!(embedding)
          nonzero = embedding.count { !it.to_f.zero? }
          return if nonzero <= MAX_SPARSE_NONZERO

          raise ArgumentError, "Embedding has #{nonzero} non-zero values; the sparsevec HNSW index allows #{MAX_SPARSE_NONZERO}"
        end

        # @param value [Object]
        # @return [Boolean] true if +value+ is a finite Numeric
        #
        def finite_number?(value)
          value.is_a?(Numeric) && value.finite?
        end
      end
    end

    class << self
      # Sanitize a string for use in SQL LIKE patterns
      #
      # Escapes SQL LIKE wildcards (% and _) to prevent pattern injection.
      #
      # @param pattern [String] Pattern to sanitize
      # @return [String] Sanitized pattern safe for LIKE queries
      #
      def sanitize_like_pattern(pattern)
        return "" if pattern.nil?

        pattern.to_s.gsub(/[%_\\]/) { |match| "\\#{match}" }
      end

      # Build SQL condition for timeframe filtering
      #
      # @param timeframe [nil, Range, Array<Range>] Time range(s)
      # @param table_alias [String, nil] Table alias (default: none)
      # @param column [String] Column name (default: "created_at")
      # @return [String, nil] SQL condition or nil for no filter
      #
      def timeframe_condition(timeframe, table_alias: nil, column: "created_at")
        return nil if timeframe.nil?

        full_column = [table_alias, column].compact.join(".")

        case timeframe
        when Range
          between_condition(full_column, timeframe)
        when Array
          "(#{timeframe.map { between_condition(full_column, it) }.join(' OR ')})"
        end
      end

      # @param column [String] Column name
      # @param range [Range<Time>] Time range
      # @return [String] "(column BETWEEN 'begin' AND 'end')" with quoted ISO 8601 times
      #
      def between_condition(column, range)
        db = HTM.db
        "(#{column} BETWEEN #{db.literal(range.begin.iso8601)} AND #{db.literal(range.end.iso8601)})"
      end

      # Apply timeframe filter to Sequel dataset
      #
      # @param scope [Sequel::Dataset] Base dataset
      # @param timeframe [nil, Range, Array<Range>] Time range(s)
      # @param column [Symbol] Column name (default: :created_at)
      # @return [Sequel::Dataset] Filtered dataset
      #
      def apply_timeframe(scope, timeframe, column: :created_at)
        return scope if timeframe.nil?

        case timeframe
        when Range
          scope.where(column => timeframe)
        when Array
          conditions = timeframe.map { |range| Sequel.expr(column => range) }
          scope.where(Sequel.|(*conditions))
        else
          scope
        end
      end

      # SQL for a nearest-neighbor query (see HTM::NearestSql)
      #
      # @param embedding [String] the query's embedding (see .sanitize_embedding)
      # @param filters [Array<String>] extra conditions to AND into the WHERE clause
      # @param limit [Integer] most rows
      # @param offset [Integer] rows to skip before them
      # @return [String]
      #
      def vector_search_sql(embedding, filters = [], limit:, offset: 0)
        columns = 'id, content, access_count, restated_count, created_at, occurred_at, token_count'
        where   = ['embedding IS NOT NULL', 'deleted_at IS NULL', *filters].join(' AND ')
        nearest = HTM::NearestSql.new(from: 'nodes', where:, columns:, tiebreak: 'id DESC', limit: limit + offset,
                                      distance: "embedding <=> #{HTM.db.literal(embedding)}::sparsevec")
        <<~SQL
          SELECT #{columns}, 1 - distance AS similarity
          FROM (#{nearest.to_sql}) nearest
          ORDER BY distance, id DESC
          LIMIT #{Integer(limit)} OFFSET #{Integer(offset)}
        SQL
      end

      # Build SQL condition for metadata filtering
      #
      # Every key must match. A value matches a node whose own value equals it
      # or is a list holding it; an Array matches any one of its values. An
      # Array inside that Array is itself a value: a stored list holding all of
      # its items. A Hash matches by JSONB containment. A HTM::MetadataMatch
      # matches what it asks of other keys.
      #
      # @example journal is A or B, and Smith is among the authors
      #   metadata_condition({ journal: %w[A B], author: 'Smith' })
      #
      # @param metadata [Hash] Metadata to filter by
      # @param table_alias [String, nil] Table alias (default: none)
      # @param column [String] Column name (default: "metadata")
      # @return [String, nil] SQL condition or nil for no filter
      #
      def metadata_condition(metadata, table_alias: nil, column: "metadata")
        return nil if metadata.nil? || metadata.empty?

        full_column = [table_alias, column].compact.join('.')
        "(#{metadata.map { |key, wanted| one_of_condition(full_column, key, wanted) }.join(' AND ')})"
      end

      # @param column [String] Metadata column
      # @param key [String, Symbol] Metadata key
      # @param wanted [Object] The value, or an Array of values any of which will do
      # @return [String] SQL condition; FALSE for an empty Array
      #
      def one_of_condition(column, key, wanted)
        conditions = (wanted.is_a?(Array) ? wanted : [wanted]).flat_map { value_conditions(column, key, it) }
        return 'FALSE' if conditions.empty?

        "(#{conditions.join(' OR ')})"
      end

      # @param column [String] Metadata column
      # @param key [String, Symbol] Metadata key
      # @param value [Object] One value, or a HTM::MetadataMatch
      # @return [Array<String>] SQL conditions, any of which is a match
      #
      def value_conditions(column, key, value)
        return [metadata_condition(value.wanted, column:)] if value.is_a?(HTM::MetadataMatch)

        metadata_documents(key, value).map { "#{column} @> #{HTM.db.literal(it.to_json)}::jsonb" }
      end

      # @param key [String, Symbol] Metadata key
      # @param value [Object] One value
      # @return [Array<Hash>] what a node's metadata may contain to match it:
      #   the value and, for one that is not a list or Hash itself, a list holding it
      #
      def metadata_documents(key, value)
        case value
        when Array, Hash then [{ key => value }]
        else [{ key => value }, { key => [value] }]
        end
      end

      # Apply metadata filter to Sequel dataset
      #
      # @param scope [Sequel::Dataset] Base dataset
      # @param metadata [Hash] Metadata to filter by
      # @param column [String] Column name (default: "metadata")
      # @return [Sequel::Dataset] Filtered dataset
      #
      def apply_metadata(scope, metadata, column: "metadata")
        return scope if metadata.nil? || metadata.empty?

        scope.where(Sequel.lit("#{column} @> ?::jsonb", metadata.to_json))
      end
    end
  end
end
