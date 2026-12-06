# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Nodes carry only their most specific tags, and relationship edges no
# longer come from shared tags.
#
# A node tagged "medicine:genetics:trisomy" used to be linked to "medicine"
# and "medicine:genetics" as well. The ancestors are in the tag's name, so
# the extra links said nothing, and they made every node of a broad subject
# share a tag with every other one. This removes them:
#
# - node_tags: a link to a tag is deleted when the same node is linked to a
#   tag under it (an active link is only deleted for an active one under it)
# - tags: a tag that lost links here and has none left is deleted
# - node_relationships: the tag_cooccurrence and tag_hierarchy edges are
#   deleted, and origin defaults to embedding_similarity
#
# `htm db rebuild_relationships` then writes the embedding and entity edges
# (no LLM calls).
class LinkMostSpecificTags < HTM::Migration
  # One transaction: all or nothing, and one connection for the temp table
  def up
    db.transaction do
      run "CREATE TEMP TABLE implied_tag_links ON COMMIT DROP AS #{implied_links}"
      run "DELETE FROM node_tags WHERE id IN (SELECT id FROM implied_tag_links)"
      run <<~SQL
        DELETE FROM tags
         WHERE id IN (SELECT tag_id FROM implied_tag_links)
           AND NOT EXISTS (SELECT 1 FROM node_tags WHERE node_tags.tag_id = tags.id)
      SQL
      run "DELETE FROM node_relationships WHERE origin IN ('tag_cooccurrence', 'tag_hierarchy')"
      describe_origin('embedding_similarity', 'embedding_similarity, entity_cooccurrence, explicit',
                      'cosine similarity for embedding_similarity, Jaccard similarity for entity_cooccurrence')
    end
  end

  # The removed links and edges are not kept; only the column default and
  # comments go back
  def down
    describe_origin('tag_cooccurrence', 'tag_cooccurrence, tag_hierarchy, explicit', 'Jaccard similarity for tag_cooccurrence')
  end

  private

  # @return [String] SQL selecting the id and tag_id of each node_tags row
  #   whose tag is an ancestor of another tag linked to the same node
  def implied_links
    <<~SQL
      SELECT link.id, link.tag_id
        FROM node_tags link
        JOIN tags tag ON tag.id = link.tag_id
       WHERE EXISTS (
               SELECT 1
                 FROM node_tags deeper_link
                 JOIN tags deeper ON deeper.id = deeper_link.tag_id
                WHERE deeper_link.node_id = link.node_id
                  AND deeper.deleted_at IS NULL
                  AND (deeper_link.deleted_at IS NULL OR link.deleted_at IS NOT NULL)
                  AND starts_with(deeper.name, tag.name || ':')
             )
    SQL
  end

  # Set node_relationships.origin's default and the comments naming the origins
  def describe_origin(default, origins, weights)
    run "ALTER TABLE node_relationships ALTER COLUMN origin SET DEFAULT '#{default}'"
    run "COMMENT ON COLUMN node_relationships.origin IS 'How created: #{origins}'"
    run "COMMENT ON COLUMN node_relationships.weight IS 'Relationship strength 0.0-1.0 (#{weights})'"
  end
end
