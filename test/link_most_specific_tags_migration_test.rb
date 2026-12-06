# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'
require_relative '../db/migrate/00016_link_most_specific_tags'

# Migration 00016 removes the tag links a deeper link of the same node
# implies, the tags left without links, and the edges built from shared tags.
class LinkMostSpecificTagsMigrationTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks

    @root = "lmst#{SecureRandom.hex(4)}"
    @nodes = []
  end

  def teardown
    return unless database_available? && @root

    HTM::Models::Node.dataset.unfiltered.where(id: @nodes.map(&:id)).delete
    HTM.db[:tags].where(Sequel.like(:name, "#{@root}%")).delete
    # The migration is run for real here; put the column default back
    LinkMostSpecificTags.new(HTM.db).send(:describe_origin, 'embedding_similarity',
                                          'embedding_similarity, entity_cooccurrence, explicit',
                                          'cosine similarity for embedding_similarity, Jaccard similarity for entity_cooccurrence')
  end

  def test_removes_the_links_a_deeper_link_implies
    node = tagged_node(@root, "#{@root}:a", "#{@root}:a:b", "#{@root}:c")

    migrate!

    assert_equal ["#{@root}:a:b", "#{@root}:c"], tag_names(node)
  end

  def test_keeps_a_broad_tag_a_node_carries_alone_and_tags_that_only_look_alike
    alone = tagged_node(@root)
    look_alike = tagged_node(@root, "#{@root}x:a")

    migrate!

    assert_equal [@root], tag_names(alone)
    assert_equal [@root, "#{@root}x:a"], tag_names(look_alike)
  end

  def test_deletes_the_tags_left_without_links_and_keeps_the_others
    tagged_node(@root, "#{@root}:a", "#{@root}:a:b")
    tagged_node("#{@root}:a")

    migrate!

    assert_equal ["#{@root}:a", "#{@root}:a:b"], HTM.db[:tags].where(Sequel.like(:name, "#{@root}%")).select_order_map(:name)
  end

  def test_an_active_link_is_kept_when_only_a_soft_deleted_link_is_under_it
    node = tagged_node(@root, "#{@root}:a")
    deeper = HTM.db[:tags].where(name: "#{@root}:a").get(:id)
    HTM.db[:node_tags].where(node_id: node.id, tag_id: deeper).update(deleted_at: Time.now)

    migrate!

    assert_equal [@root, "#{@root}:a"], tag_names(node)
  end

  def test_a_soft_deleted_nodes_links_are_reduced_too
    node = tagged_node(@root, "#{@root}:a")
    HTM.db[:node_tags].where(node_id: node.id).update(deleted_at: Time.now)

    migrate!

    assert_equal ["#{@root}:a"], tag_names(node)
  end

  def test_deletes_the_tag_edges_and_keeps_the_others
    first, second, third = Array.new(3) { tagged_node(@root) }
    edge(first, second, 'tag_cooccurrence')
    edge(first, third, 'entity_cooccurrence')

    migrate!

    assert_equal [[third.id, 'entity_cooccurrence']], HTM.db[:node_relationships].where(source_id: first.id).select_map(%i[target_id origin])
  end

  def test_origin_defaults_to_embedding_similarity_and_down_puts_the_old_default_back
    migrate!

    assert_match(/embedding_similarity/, origin_default)
    LinkMostSpecificTags.new(HTM.db).down
    assert_match(/tag_cooccurrence/, origin_default)
  end

  private

  def migrate! = LinkMostSpecificTags.new(HTM.db).up

  def origin_default
    HTM.db.schema(:node_relationships, reload: true).to_h.dig(:origin, :default)
  end

  # A node linked to each of +names+, links written as rows (not through the model, which links only the most specific)
  def tagged_node(*names)
    content = "most specific tags migration #{SecureRandom.hex(8)}"
    node = HTM::Models::Node.create(content:, content_hash: HTM::Models::Node.generate_content_hash(content))
    @nodes << node
    names.each do |name|
      tag_id = HTM.db[:tags].where(name:).get(:id) || HTM.db[:tags].insert(name:, created_at: Time.now)
      HTM.db[:node_tags].insert(node_id: node.id, tag_id:, created_at: Time.now)
    end
    node
  end

  # Names of the tags +node+ is linked to, soft-deleted links included
  def tag_names(node)
    HTM.db[:node_tags].join(:tags, id: :tag_id).where(node_id: node.id).select_order_map(Sequel[:tags][:name])
  end

  def edge(from, to, origin)
    HTM.db[:node_relationships].insert(source_id: from.id, target_id: to.id, rel_type: 'related_to', weight: 0.5,
                                       origin:, created_at: Time.now, updated_at: Time.now)
  end
end
