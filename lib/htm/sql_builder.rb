# frozen_string_literal: true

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
        validate_embedding!(embedding, dimension)

        pairs = []
        embedding.each_with_index do |v, i|
          f = v.to_f
          pairs << "#{i + 1}:#{f}" unless f.zero?
        end

        "{#{pairs.join(',')}}/#{dimension}"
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

        body = raw.to_s[/\{([^}]*)\}/, 1] or raise ArgumentError, "Not a sparsevec literal: #{raw.to_s[0, 40]}"
        pairs = body.split(',').map do |pair|
          index, value = pair.split(':')
          [index.to_i - 1, value.to_f]
        end

        size = length || (pairs.empty? ? 0 : pairs.map(&:first).max + 1)
        dense = Array.new(size, 0.0)
        pairs.each { |index, value| dense[index] = value if index < size }
        dense
      end

      # Raise unless +embedding+ can be stored as a sparsevec of +dimension+
      #
      # @param embedding [Array<Numeric>] Dense embedding vector
      # @param dimension [Integer] Declared sparsevec dimension
      # @raise [ArgumentError] If the embedding is invalid
      #
      def validate_embedding!(embedding, dimension = MAX_EMBEDDING_DIMENSION)
        validate_embedding_shape!(embedding, dimension)
        validate_embedding_values!(embedding)
        validate_embedding_sparsity!(embedding)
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
        return if embedding.length <= dimension

        raise ArgumentError, "Embedding has #{embedding.length} dimensions, more than #{dimension}"
      end

      # Raise unless every value in +embedding+ is a finite number
      #
      # @param embedding [Array] Candidate embedding
      # @raise [ArgumentError] Naming up to five offending indexes
      #
      def validate_embedding_values!(embedding)
        invalid = embedding.each_index.reject { |i| finite_number?(embedding[i]) }
        return if invalid.empty?

        sample = invalid.first(5).map { |i| "index #{i}: #{embedding[i].inspect}" }.join(", ")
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
        value.is_a?(Numeric) && value.respond_to?(:finite?) && value.finite?
      end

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

        prefix = table_alias ? "#{table_alias}." : ""
        full_column = "#{prefix}#{column}"

        case timeframe
        when Range
          begin_quoted = HTM.db.literal(timeframe.begin.iso8601)
          end_quoted = HTM.db.literal(timeframe.end.iso8601)
          "(#{full_column} BETWEEN #{begin_quoted} AND #{end_quoted})"
        when Array
          conditions = timeframe.map do |range|
            begin_quoted = HTM.db.literal(range.begin.iso8601)
            end_quoted = HTM.db.literal(range.end.iso8601)
            "(#{full_column} BETWEEN #{begin_quoted} AND #{end_quoted})"
          end
          "(#{conditions.join(' OR ')})"
        end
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

      # SQL for a nearest-neighbor query; binds the embedding twice, then the limit
      #
      # @param filters [Array<String>] extra conditions to AND into the WHERE clause
      # @return [String]
      #
      def vector_search_sql(filters = [])
        conditions = ["embedding IS NOT NULL", "deleted_at IS NULL", *filters]
        <<~SQL
          SELECT id, content, access_count, created_at, token_count,
                 1 - (embedding <=> ?::sparsevec) as similarity
          FROM nodes
          WHERE #{conditions.join(' AND ')}
          ORDER BY embedding <=> ?::sparsevec
          LIMIT ?
        SQL
      end

      # Timeframe and metadata filter conditions, for the searches to AND together
      #
      # @param timeframe [nil, Range, Array<Range>] Time range(s)
      # @param metadata [Hash, nil] Metadata the node must contain
      # @param table_alias [String, nil] Table alias (default: none)
      # @return [Array<String>] zero, one or two SQL conditions
      #
      def filter_conditions(timeframe, metadata, table_alias: nil)
        [
          timeframe_condition(timeframe, table_alias:),
          metadata_condition(metadata, table_alias:)
        ].compact
      end

      # Filter conditions as an "AND ..." suffix for a WHERE clause
      #
      # @param (see #filter_conditions)
      # @return [String] "" when there is nothing to filter
      #
      def and_filter_conditions(timeframe, metadata, table_alias: nil)
        conditions = filter_conditions(timeframe, metadata, table_alias:)
        conditions.empty? ? "" : "AND #{conditions.join(' AND ')}"
      end

      # Build SQL condition for metadata filtering (JSONB containment)
      #
      # @param metadata [Hash] Metadata to filter by
      # @param table_alias [String, nil] Table alias (default: none)
      # @param column [String] Column name (default: "metadata")
      # @return [String, nil] SQL condition or nil for no filter
      #
      def metadata_condition(metadata, table_alias: nil, column: "metadata")
        return nil if metadata.nil? || metadata.empty?

        prefix = table_alias ? "#{table_alias}." : ""
        full_column = "#{prefix}#{column}"

        quoted_metadata = HTM.db.literal(metadata.to_json)
        "(#{full_column} @> #{quoted_metadata}::jsonb)"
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
