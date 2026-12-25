# frozen_string_literal: true

require_relative "test_helper"
require "minitest/mock"
require "stringio"

# HTM::VectorSession without a database: which statements a connection gets
class VectorSessionTest < Minitest::Test
  Session = HTM::VectorSession

  # A PG::Connection stand-in with the +known+ hnsw settings (nil: no
  # pgvector extension); refuses to set +refused+
  class FakeConnection
    attr_reader :sqls

    def initialize(known, refused: nil)
      @known = known
      @refused = refused
      @sqls = []
    end

    def exec(sql)
      raise PG::UndefinedObject, "no sparsevec" if @known.nil? && sql.include?("::sparsevec")
      return Data.define(:values).new(@known.to_a.map { [it] }) if sql.include?("pg_settings")
      raise PG::InvalidParameterValue, "refused" if @refused && sql.include?(@refused)

      @sqls << sql if sql.start_with?("SET")
    end
  end

  BOTH = %w[hnsw.ef_search hnsw.iterative_scan].freeze

  def setup = Session.reset_warning!
  def teardown = Session.reset_warning!

  def test_a_connection_gets_both_settings
    conn = FakeConnection.new(BOTH)

    assert_empty(log_of { Session.prepare(conn, ef_search: 120) })
    assert_equal ["SET hnsw.ef_search = 120", "SET hnsw.iterative_scan = strict_order"], conn.sqls
  end

  def test_the_default_ef_search
    assert_equal Session::DEFAULT_EF_SEARCH, HTM.config.database_config[:hnsw_ef_search]
    conn = FakeConnection.new(BOTH)
    Session.prepare(conn)

    assert_includes conn.sqls, "SET hnsw.ef_search = 200"
  end

  def test_an_older_pgvector_gets_ef_search_only_and_one_warning
    conns = Array.new(3) { FakeConnection.new(["hnsw.ef_search"]) }
    log = log_of { conns.each { |conn| Session.prepare(conn) } }

    assert_equal [["SET hnsw.ef_search = 200"]], conns.map(&:sqls).uniq
    assert_equal 1, log.scan("this pgvector has no hnsw.iterative_scan").size
  end

  def test_a_database_without_the_extension_yet_gets_both_settings
    conn = FakeConnection.new(nil)

    assert_empty(log_of { Session.prepare(conn) })
    assert_equal 2, conn.sqls.size
  end

  def test_a_refused_setting_is_logged_once_and_the_connection_still_opens
    log = log_of { 2.times { Session.prepare(FakeConnection.new(BOTH, refused: "iterative_scan")) } }

    assert_equal 1, log.scan("PostgreSQL refused a vector search setting: refused").size
  end

  def test_ef_search_outside_pgvectors_range_is_rejected
    [0, 1001].each do |size|
      HTM.config.database.stub(:hnsw_ef_search, size) do
        error = assert_raises(Anyway::Config::ValidationError) { HTM.config.validate_hnsw_ef_search }
        assert_match(/database.hnsw_ef_search must be between 1 and 1000 \(got #{size}\)/, error.message)
      end
    end
    HTM.config.database.stub(:hnsw_ef_search, 1000) { assert_nil HTM.config.validate_hnsw_ef_search }
    HTM.config.database.stub(:hnsw_ef_search, 0) { assert_raises(Anyway::Config::ValidationError) { HTM.config.validate_settings! } }
  end

  private

  # What +block+ logs
  def log_of(&)
    out = StringIO.new
    HTM.stub(:logger, Logger.new(out), &)
    out.string
  end
end

# The settings on the pool's real connections
class VectorSessionPoolTest < Minitest::Test
  def setup = skip_without_iterative_scan

  def test_a_new_connection_has_them_and_so_does_the_one_after_a_lost_connection
    pool = HTM::SequelConfig.send(:connect, HTM.config.database_config.merge(pool: 1, hnsw_ef_search: 123))
    before = settings_of(pool)
    HTM.db.fetch("SELECT pg_terminate_backend(?::int)", before.first).all
    assert_raises(Sequel::DatabaseDisconnectError) { settings_of(pool) }
    after = settings_of(pool)

    assert_equal([[123, "strict_order"]] * 2, [before, after].map { it.last(2) })
    refute_equal before.first, after.first
  ensure
    pool&.disconnect
  end

  private

  # Backend pid, ef_search and iterative_scan of the pooled connection
  def settings_of(pool)
    pool.fetch(<<~SQL).first.values
      SELECT pg_backend_pid() AS pid, current_setting('hnsw.ef_search')::int AS ef_search,
             current_setting('hnsw.iterative_scan') AS iterative_scan
    SQL
  end
end

# Every search ordered by vector distance returns all the rows asked for when
# deleted or filtered-out rows are nearer to the query. Each test starts from
# the settings of pgvector before 1.0 and takes the HNSW index.
class VectorSearchReturnsFullResultsTest < Minitest::Test
  QUERY = [1.0, 0.0, 0.0].freeze
  LIVE = 15

  # Embeds every query as QUERY
  class FixedEmbedding
    def embed(_text) = QUERY
  end

  def setup = skip_without_iterative_scan

  def test_vector_recall_past_deleted_rows
    with_nearer_rows(deleted: true) { assert_equal LIVE, vector_search.size }
  end

  def test_vector_recall_with_a_selective_filter
    with_nearer_rows(deleted: false) do
      filters = HTM::SearchFilters.build(metadata: { vector_session: "live" })

      assert_equal LIVE, vector_search(filters:).size
    end
  end

  def test_hybrid_recall_past_deleted_rows
    with_nearer_rows(deleted: true) do
      found = memory.search_hybrid(query: "zzqx", limit: LIVE, embedding_service: FixedEmbedding.new, candidate_limit: LIVE)

      assert_equal LIVE, found.size
    end
  end

  def test_near_duplicates_past_deleted_rows
    with_nearer_rows(deleted: true) do |id|
      assert_equal HTM::NearDuplicate::CANDIDATES, HTM::NearDuplicate.neighbors(id, max_distance: 0.9).size
    end
  end

  def test_relationship_candidates_past_deleted_rows
    with_nearer_rows(deleted: true) do |id|
      assert_equal 10, HTM::Jobs::GenerateRelationshipsJob.send(:embedding_candidates, id, 10).size
    end
  end

  def test_robot_team_neighbors_past_deleted_rows
    with_nearer_rows(deleted: true) do |id|
      rows = HTM::Robots::Neighbors.unreviewed_with_nearest(Sequel.lit("n.id = #{id}"), limit: 1, neighbors: 10)

      assert_equal(10, rows.count { it[:neighbor_id] })
    end
  end

  def test_node_nearest_neighbors_past_deleted_rows
    with_nearer_rows(deleted: true) { |id| assert_equal 10, HTM::Models::Node[id].nearest_neighbors(limit: 10).size }
  end

  # Each recall updates access_count and last_accessed. If those updates
  # reached the HNSW index, the copies of the row in it would hide the others.
  def test_all_rows_are_found_after_one_was_recalled_many_times
    with_own_nodes_table do |db|
      id = db[:nodes].insert(node_row(0, "query"))
      add_nodes(db, 400...(400 + LIVE), "live")
      700.times { memory.track_access([id]) }

      assert_equal LIVE, vector_search.size
    end
  end

  private

  def memory = @memory ||= HTM::LongTermMemory.new(HTM.config.database_config, cache_size: 0)

  def vector_search(**) = memory.search(query: "q", limit: LIVE, embedding_service: FixedEmbedding.new, **)

  # Yields the id of a node at QUERY with 300 excluded rows next to it and
  # LIVE rows further away
  def with_nearer_rows(deleted:)
    with_own_nodes_table do |db|
      add_nodes(db, 1..300, "near", deleted_at: deleted ? Time.now : nil)
      add_nodes(db, 400...(400 + LIVE), "live")
      yield db[:nodes].insert(node_row(0, "query"))
    end
  end

  # A temporary table that hides nodes on this connection, with the same
  # columns, indexes and storage options: rows other tests deleted or rolled
  # back stay in the real index until a vacuum, and change what it finds
  def with_own_nodes_table
    db = HTM.db
    db.synchronize do |conn|
      options = db.fetch("SELECT array_to_string(reloptions, ', ') FROM pg_class WHERE oid = 'public.nodes'::regclass").single_value
      db.run("CREATE TEMP TABLE nodes (LIKE public.nodes INCLUDING ALL)#{" WITH (#{options})" if options}")
      use_index_as_before_pgvector_1(db, conn)
      yield db
    ensure
      db.run("DROP TABLE IF EXISTS pg_temp.nodes")
      %w[enable_seqscan enable_sort].each { db.run("RESET #{it}") }
      HTM::VectorSession.prepare(conn, ef_search: HTM.config.database_config[:hnsw_ef_search])
    end
  end

  def use_index_as_before_pgvector_1(db, conn)
    db.run("SET hnsw.iterative_scan = off")
    HTM::VectorSession.prepare(conn, ef_search: 40)
    db.run("SET enable_seqscan = off")
    db.run("SET enable_sort = off")
  end

  def add_nodes(db, numbers, group, **) = db[:nodes].multi_insert(numbers.map { node_row(it, group, **) })

  def node_row(number, group, **)
    x = number / 1000.0
    content = "vector session #{group} #{number}"
    { content:, content_hash: Digest::SHA256.hexdigest(content), token_count: 3, embedding_dimension: 3, created_at: Time.now, occurred_at: Time.now,
      embedding: HTM::SqlBuilder.sanitize_embedding([1.0, x, x * x]), metadata: Sequel.pg_jsonb({ "vector_session" => group }), ** }
  end
end
