# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Lets full-text and hybrid search find the most similar memories from an
# index (see HTM::LongTermMemory::TrigramSql) instead of comparing the query
# with every memory.
#
# A GiST trigram entry holds every distinct trigram of its text and must fit
# in 8191 bytes, so a memory with more than about 2,700 of them cannot be
# indexed: storing it would fail. A text has at most one more trigram than it
# has characters, so the index stops at 2,000 characters, and a second, small
# index lists the longer memories, which are compared one by one.
#
# Without the statistics PostgreSQL guesses that a third of the memories are
# short enough for the index, and passes it over when filters are given.
#
# idx_nodes_content_trgm (GIN) stays: ILIKE uses it.
class AddTrigramSearchIndex < HTM::Migration
  def up
    run <<~SQL
      CREATE INDEX idx_nodes_content_trgm_gist ON nodes USING gist (content gist_trgm_ops (siglen = 256))
        WHERE deleted_at IS NULL AND char_length(content) <= 2000
    SQL
    run <<~SQL
      CREATE INDEX idx_nodes_long_content ON nodes (id)
        WHERE deleted_at IS NULL AND char_length(content) > 2000
    SQL
    run 'CREATE STATISTICS stat_nodes_content_length ON char_length(content) FROM nodes'
    run 'ANALYZE nodes'
  end

  def down
    run 'DROP STATISTICS stat_nodes_content_length'
    run 'DROP INDEX idx_nodes_long_content'
    run 'DROP INDEX idx_nodes_content_trgm_gist'
  end
end
