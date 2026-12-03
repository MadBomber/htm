# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Remove YAML frontmatter from the text of file chunks.
#
# MarkdownLoader used to copy a file's frontmatter into the text of its
# first chunk ("---\ntitle: ...\n---\n\n" + body), so it was embedded, tagged
# and split into propositions as if it were part of the document. The
# frontmatter is already kept on file_sources.frontmatter.
#
# For each such chunk this strips the block, updates content_hash and clears
# what was derived from the old text: the embedding, the tag links and the
# tag co-occurrence links. `asgard enrich process_embeddings` and
# `asgard enrich process_tags` then regenerate them. Propositions already
# extracted from the chunk are kept.
#
# A chunk whose stripped text matches another node's content (content_hash
# is unique) is left unchanged.
class StripFrontmatterFromChunks < HTM::Migration
  FRONTMATTER_BLOCK = '^---\n.*?\n---\n\n'

  # One transaction: all or nothing, and one connection for the temp table
  def up
    db.transaction do
      run "CREATE TEMP TABLE frontmatter_chunks ON COMMIT DROP AS #{chunks_to_strip}"
      run <<~SQL
        UPDATE nodes
           SET content = f.body, content_hash = f.body_hash,
               embedding = NULL, embedding_dimension = NULL, updated_at = now()
          FROM frontmatter_chunks f
         WHERE nodes.id = f.id
      SQL
      run "DELETE FROM node_tags WHERE node_id IN (SELECT id FROM frontmatter_chunks)"
      run <<~SQL
        DELETE FROM node_relationships
         WHERE source_id IN (SELECT id FROM frontmatter_chunks)
            OR target_id IN (SELECT id FROM frontmatter_chunks)
      SQL
    end
  end

  # The removed text, embeddings and links are not kept; re-load the files
  # with an older HTM to get them back
  def down; end

  private

  # @return [String] SQL selecting each first chunk that starts with a
  #   frontmatter block: its id, its text without the block and that text's
  #   SHA-256, one chunk per resulting text and none whose text another node has
  def chunks_to_strip
    <<~SQL
      SELECT DISTINCT ON (body_hash) id, body, body_hash
        FROM (SELECT id, body, encode(sha256(convert_to(body, 'UTF8')), 'hex') AS body_hash
                FROM (SELECT id, regexp_replace(content, E'#{FRONTMATTER_BLOCK}', '') AS body
                        FROM nodes
                       WHERE source_id IS NOT NULL
                         AND chunk_position = 0
                         AND content ~ E'#{FRONTMATTER_BLOCK}') stripped
               WHERE body <> '') hashed
       WHERE NOT EXISTS (SELECT 1 FROM nodes other WHERE other.content_hash = hashed.body_hash)
       ORDER BY body_hash, id
    SQL
  end
end
