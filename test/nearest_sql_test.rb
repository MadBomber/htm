# frozen_string_literal: true

require_relative 'test_helper'

# HTM::NearestSql: nodes the HNSW index does not find are found without it
class NearestSqlTest < Minitest::Test
  QUERY = [1.0, 0.0, 0.0].freeze
  HIDDEN = 12

  # Embeds every query as QUERY
  class FixedEmbedding
    def embed(_text) = QUERY
  end

  def setup = skip_without_iterative_scan

  # the statement

  def test_the_limit_is_a_number
    assert_raises(ArgumentError) { nearest_sql(limit: '5; DROP TABLE nodes') }
    assert_includes nearest_sql(limit: '5').to_sql, 'LIMIT 5'
  end

  def test_the_answer_is_short_only_when_it_is_not_full_and_there_are_more
    { [3, 3, 3] => false, [3, 3, 9] => false, [3, 2, 2] => false, [3, 0, 0] => false, [3, 2, 3] => true, [3, 0, 1] => true }.each do |(limit, seen, all), short|
      sql = nearest_sql(limit:, from: "generate_series(1, #{all}) n", where: 'TRUE').short_sql

      assert_equal short, HTM.db.fetch("WITH indexed AS (SELECT generate_series(1, #{seen})) #{sql}").get(:short), "#{seen} of #{all}, limit #{limit}"
    end
  end

  def test_a_full_answer_reads_neither_the_others_nor_their_number
    with_blind_index do |db|
      plan = analyzed(db, nearest_sql(limit: 3, where: "embedding IS NOT NULL AND metadata @> '{\"group\":\"seen\"}'"))

      assert_equal 1, plan.scan(/on nodes.*actual time/).size, plan
      assert_equal 2, plan.scan(/on nodes.*never executed/).size, plan
    end
  end

  def test_the_index_alone_is_blind_here
    with_blind_index do |db|
      assert_equal 0, db.fetch(nearest_sql(limit: HIDDEN).nearest("embedding <=> #{literal}::sparsevec")).count
    end
  end

  def test_nodes_come_nearest_first_when_the_caller_orders_them
    with_blind_index do |db|
      rows = db.fetch("SELECT * FROM (#{nearest_sql(limit: 5).to_sql}) nearest ORDER BY distance").all

      assert_equal(@hidden.first(5), rows.map { it[:id] })
    end
  end

  # every search that uses it

  def test_vector_recall
    with_blind_index { assert_equal @hidden, ids(search) }
  end

  # A few chosen nodes beside many that are nearer
  def test_recall_and_count_among_chosen_nodes
    with_blind_index do
      filters  = HTM::SearchFilters.build(node_ids: @hidden)
      matching = HTM::LongTermMemory::Matching.new(query: 'q', strategy: :vector, filters:)
      hybrid   = memory.search_hybrid(query: 'zzqx', limit: HIDDEN, embedding_service: FixedEmbedding.new, filters:, sources: %i[vector])

      assert_equal @hidden, ids(search(filters:))
      assert_equal @hidden, ids(hybrid)
      assert_equal [HIDDEN, :exact], memory.count_facets(matching, embedding_service: FixedEmbedding.new).values_at(:total, :total_is)
    end
  end

  def test_vector_recall_by_pages
    with_blind_index { assert_equal @hidden[4, 4], ids(search(limit: 4, offset: 4)) }
  end

  def test_vector_recall_of_documents
    with_blind_index do
      found = search(limit: 5, filters: hidden_filter(distinct: 'document'))

      assert_equal @hidden.each_slice(2).map(&:first).first(5), ids(found)
    end
  end

  def test_hybrid_recall_when_another_search_fills_the_page
    with_blind_index do |db|
      add_nodes(db, 900..930, 'hidden', embedding: nil, content: 'zzqx')
      found = memory.search_hybrid(query: 'zzqx', limit: 40, embedding_service: FixedEmbedding.new, filters: hidden_filter, sources: %i[fulltext vector])

      assert_equal(@hidden, found.select { it['vector_rank'] }.sort_by { it['vector_rank'] }.map { it['id'] })
    end
  end

  def test_counts_are_of_all_and_exact
    with_blind_index do
      matching = HTM::LongTermMemory::Matching.new(query: 'q', strategy: :vector, filters: hidden_filter)
      answer   = memory.count_facets(matching, ids: true, embedding_service: FixedEmbedding.new)

      assert_equal [HIDDEN, :exact], answer.values_at(:total, :total_is)
      assert_equal @hidden.sort, answer[:ids].sort
    end
  end

  def test_near_duplicates
    with_blind_index { assert_equal(@hidden.first(5), HTM::NearDuplicate.neighbors(@probe, max_distance: 0.9, limit: 5).map { it[:id] }) }
  end

  def test_relationship_candidates
    with_blind_index do
      found = HTM::Jobs::GenerateRelationshipsJob.send(:embedding_candidates, @probe, 5)

      assert_equal(@hidden.first(5), found.map { it[:target_id] })
    end
  end

  def test_what_the_robot_teams_compare
    with_blind_index do
      unreviewed = Sequel.lit('n.id IN ?', [@probe, @hidden.last])
      rows = HTM::Robots::Neighbors.unreviewed_with_nearest(unreviewed, limit: 2, neighbors: 2)

      assert_equal({ @probe => @hidden.first(2), @hidden.last => @hidden[-3, 2].reverse },
                   rows.group_by { it[:node_id] }.transform_values { |near| near.sort_by { it[:distance] }.map { it[:neighbor_id] } })
    end
  end

  def test_neighbors_of_a_node
    with_blind_index { assert_equal @hidden.first(5), HTM::Models::Node[@probe].nearest_neighbors(limit: 5).map(&:id) }
  end

  def test_neighbors_of_a_node_that_has_fewer_than_asked_for
    with_blind_index { assert_equal @hidden, HTM::Models::Node[@probe].nearest_neighbors(limit: 50).map(&:id) }
  end

  def test_neighbors_of_another_query_keep_the_conditions_and_the_order
    with_blind_index do
      found = HTM::Models::Node.where(id: @hidden).nearest(:embedding, QUERY, limit: 50)

      assert_equal @hidden, found.map(&:id)
      assert_equal found.map(&:neighbor_distance).sort, found.map(&:neighbor_distance)
      assert_empty HTM::Models::Node.nearest(:embedding, [], limit: 50)
    end
  end

  private

  def memory = @memory ||= HTM::LongTermMemory.new(HTM.config.database_config, cache_size: 0)

  def ids(rows) = rows.map { it['id'] }

  def search(limit: HIDDEN, filters: hidden_filter, **) = memory.search(query: 'q', limit:, embedding_service: FixedEmbedding.new, filters:, **)

  def hidden_filter(**) = HTM::SearchFilters.build(metadata: { group: 'hidden' }, **)

  def literal = HTM.db.literal(HTM::SqlBuilder.sanitize_embedding(QUERY))

  def nearest_sql(limit:, from: 'nodes', where: "embedding IS NOT NULL AND deleted_at IS NULL AND metadata @> '{\"group\":\"hidden\"}'")
    HTM::NearestSql.new(from:, where:, distance: "embedding <=> #{literal}::sparsevec", columns: 'id', limit:)
  end

  def analyzed(db, sql) = db.fetch("EXPLAIN (ANALYZE, COSTS OFF) #{sql.to_sql}").map { it.values.first }.join("\n")

  # Yields with a table of nodes whose HNSW index finds none of the HIDDEN
  # nodes: it stops after the nearest rows it comes to, and those are deleted
  # or in another namespace. So a search is blind every time, as a torn index
  # is now and then. The table hides the real one on this connection.
  def with_blind_index
    db = HTM.db
    db.synchronize do
      db.run('CREATE TEMP TABLE nodes (LIKE public.nodes INCLUDING ALL)')
      { 'hnsw.iterative_scan' => 'off', 'hnsw.ef_search' => 10, enable_seqscan: 'off', enable_sort: 'off', enable_bitmapscan: 'off' }
        .each { |name, value| db.run("SET #{name} = #{value}") }
      add_nodes(db, 1..60, 'gone', deleted_at: Time.now)
      add_nodes(db, 1..60, 'seen', namespace: 'elsewhere')
      @probe  = add_nodes(db, [0], 'probe').first
      @hidden = add_nodes(db, 400...(400 + HIDDEN), 'hidden')
      yield db
    ensure
      db.run('DROP TABLE IF EXISTS pg_temp.nodes')
      %w[enable_seqscan enable_sort enable_bitmapscan].each { db.run("RESET #{it}") }
      db.synchronize { |conn| HTM::VectorSession.prepare(conn, ef_search: HTM.config.database_config[:hnsw_ef_search]) }
    end
  end

  def add_nodes(db, numbers, group, **) = db[:nodes].returning(:id).multi_insert(numbers.map { node_row(it, group, **) }, return: :primary_key)

  def node_row(number, group, **given)
    x = number / 1000.0
    content = [given[:content], group, number].compact.join(' ')
    { content_hash: Digest::SHA256.hexdigest(content), token_count: 3, embedding_dimension: 3, created_at: Time.now, occurred_at: Time.now,
      embedding: HTM::SqlBuilder.sanitize_embedding([1.0, x, x * x]), metadata: Sequel.pg_jsonb({ 'group' => group, 'document' => "#{group} #{number / 2}" }),
      **given, content: }
  end
end
