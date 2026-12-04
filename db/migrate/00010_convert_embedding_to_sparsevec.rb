# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Store nodes.embedding as pgvector sparsevec instead of zero-padded vector.
#
# Embeddings used to be padded with zeros up to 2000 dimensions and stored in
# full. A sparsevec keeps only the non-zero values, so the padding costs
# nothing. The HNSW index on sparsevec allows at most 1,000 non-zero values
# per vector (see HTM::SqlBuilder::MAX_SPARSE_NONZERO).
class ConvertEmbeddingToSparsevec < HTM::Migration
  def up
    # Record each embedding's real dimension (its last non-zero position)
    # while the dense values are still available.
    run <<~SQL
      UPDATE nodes
         SET embedding_dimension = (
               SELECT max(t.i)
                 FROM unnest(embedding::real[]) WITH ORDINALITY AS t(v, i)
                WHERE t.v <> 0
             )
       WHERE embedding IS NOT NULL
         AND embedding_dimension IS NULL
    SQL

    run "DROP INDEX IF EXISTS idx_nodes_embedding"
    run "ALTER TABLE nodes ALTER COLUMN embedding TYPE sparsevec(2000) USING embedding::sparsevec(2000)"
    run <<~SQL
      CREATE INDEX idx_nodes_embedding ON nodes
        USING hnsw (embedding sparsevec_cosine_ops)
        WITH (m = 16, ef_construction = 64)
    SQL
    run "COMMENT ON COLUMN nodes.embedding IS " \
        "'Sparse vector embedding (sparsevec, 2000 dimensions, at most 1000 non-zero values) for semantic search'"
  end

  def down
    run "DROP INDEX IF EXISTS idx_nodes_embedding"
    run "ALTER TABLE nodes ALTER COLUMN embedding TYPE vector(2000) USING embedding::vector(2000)"
    run <<~SQL
      CREATE INDEX idx_nodes_embedding ON nodes
        USING hnsw (embedding vector_cosine_ops)
        WITH (m = 16, ef_construction = 64)
    SQL
    run "COMMENT ON COLUMN nodes.embedding IS 'Vector embedding (max 2000 dimensions) for semantic search'"
  end
end
