# frozen_string_literal: true

require "test_helper"

# The fuzzy match of full-text and hybrid search must return the rows it
# returned when it compared the query with every memory (ALL_ROWS below)
class TrigramSearchTest < Minitest::Test
  TrigramSql = HTM::LongTermMemory::TrigramSql

  # Compares every memory; equal similarities newest first
  ALL_ROWS = <<~SQL
    SELECT id, similarity(content, :query) AS text_rank
    FROM nodes
    WHERE deleted_at IS NULL
    AND similarity(content, :query) >= 0.1
    AND id NOT IN (SELECT id FROM (%<tsvector>s) found)
    %<filter>s
    ORDER BY text_rank DESC, id DESC
    LIMIT :limit
  SQL

  TSVECTOR = <<~SQL
    SELECT id FROM nodes
    WHERE deleted_at IS NULL AND to_tsvector('english', content) @@ plainto_tsquery('english', :query) %<filter>s
  SQL

  WORDS = %w[lantern harbor copper meadow violet saddle timber quartz ribbon falcon marble cinder orchard pewter walnut
             granite thistle beacon hollow juniper].freeze

  def setup
    skip_without_database
    configure_htm_with_mocks
    @marker = "trgm#{SecureRandom.hex(4)}"
    @ltm    = HTM::LongTermMemory.new(HTM.config.database_config)
  end

  def teardown
    HTM.db[:nodes].where(Sequel.like(:content_hash, "#{@marker}%")).delete if @marker
  end

  def test_same_rows_as_comparing_every_memory
    random = Random.new(182)
    store(*Array.new(300) { Array.new(random.rand(2..40)) { WORDS.sample(random:) }.join(' ') })
    filters = ['', only(group: 0), only(number: 7), only(group: 9)]

    ['lantern harbr', 'coper', 'meadow violet saddle timbr quartz', 'zzqx', '!!!', ''].product(filters, [1, 5, 60, 1000]) do |query, filter, limit|
      assert_equal all_rows(query, limit, filter), trigram_rows(query, limit, filter), [query, filter, limit].inspect
    end
  end

  def test_equal_similarities_at_the_limit_keep_the_newest
    contents = ['lantern harbor'] * 8
    ids      = store(*contents)

    assert_equal ids.last(3).reverse, trigram_rows('lanterm', 3, only).map(&:first)
    assert_equal all_rows('lanterm', 3, only), trigram_rows('lanterm', 3, only)
  end

  # "abc" has 4 trigrams; a word of n letters adds n + 1
  def test_a_memory_exactly_at_the_threshold_is_found
    at, below = store('abc defghijklmnopqrst vwxyzdfhjlnprtvxz', 'abc defghijklmnopqrstu vwxyzdfhjlnprtvxz')

    similarity = HTM.db[:nodes].where(id: [at, below]).order(:id).select_map(Sequel.lit("similarity(content, 'abc') >= 0.1"))
    assert_equal [true, false], similarity
    assert_equal 0.1, HTM.db[:nodes].where(id: at).get(Sequel.lit("similarity(content, 'abc')::numeric")).to_f
    # The tsvector search finds the word itself, so ask the CTE without it
    assert_equal [at], trigram_rows('abc', 10, only, tsvector: 'SELECT 0::bigint AS id WHERE false').map(&:first)
  end

  # A GiST entry over 8191 bytes is refused, so a plain index would refuse this memory
  def test_a_memory_with_too_many_trigrams_for_the_index_is_stored_and_found
    random = Random.new(1)
    long   = Array.new(3000) { random.rand(36**6).to_s(36) }.join(' ')
    id     = @ltm.add(content: long, token_count: 1, robot_id: @ltm.register_robot(@marker))[:node_id]
    HTM.db[:nodes].where(id:).update(content_hash: @marker)

    assert_operator HTM.db.get(Sequel.lit("cardinality(show_trgm(#{HTM.db.literal(long)}))")), :>, 2730
    assert_includes trigram_rows("#{long} more", 5, "AND id = #{id}", tsvector: 'SELECT 0::bigint AS id WHERE false').map(&:first), id
  ensure
    HTM.db[:robots].where(name: @marker).delete
  end

  def test_both_sides_of_the_indexed_length_are_found
    text = ('lantern harbor ' * 200)
    ids  = store(text[0, TrigramSql::INDEXED_LENGTH], text[0, TrigramSql::INDEXED_LENGTH + 1])

    assert_equal ids.sort, trigram_rows('lanterm', 10, only).map(&:first).sort
  end

  # On a table that is all but empty every index costs the same
  def test_the_index_answers_the_query
    plan = HTM.db.transaction(rollback: :always) do
      store(*Array.new(400) { |number| "lantern #{number} " * ((number % 40).zero? ? 200 : 5) })
      HTM.db.run('ANALYZE nodes')
      %w[seqscan bitmapscan sort].each { HTM.db.run("SET LOCAL enable_#{it} = off") }
      HTM.db.fetch("EXPLAIN #{trigram_sql('lanterm', 5, '')}").map { it.values.first }.join("\n")
    end

    assert_match(/Index Scan using idx_nodes_content_trgm_gist/, plan)
    assert_match(/Index Scan using idx_nodes_long_content/, plan)
  end

  def test_no_fuzzy_matches_once_tsvector_matches_fill_the_limit
    store('lantern harbor', 'lantern copper', 'lanterns')

    assert_empty trigram_rows('lantern', 2, only)
  end

  def test_fulltext_and_hybrid_search_find_a_misspelled_word
    id   = store('lantern harbor').first
    find = { filters: HTM::SearchFilters.build(metadata: { marker: @marker }), query: 'lanterm harbro', limit: 5 }

    fulltext = @ltm.search_fulltext(**find)
    hybrid   = @ltm.search_hybrid(**find, embedding_service: HTM)

    assert_equal([[id, 'trigram']], fulltext.map { it.values_at('id', 'match_type') })
    assert_equal([id], hybrid.map { it['id'] })
    assert_in_delta fulltext.first['rank'], hybrid.first['text_rank'], 1e-6
  end

  def test_fulltext_search_takes_question_marks_and_quotes_as_text
    id = store('lantern harbor').first
    HTM.db[:nodes].where(id:).update(metadata: Sequel.pg_jsonb(marker: @marker, note: "why? it's"))
    filters = HTM::SearchFilters.build(metadata: { marker: @marker, note: "why? it's" })

    assert_equal([id], @ltm.search_fulltext(query: "lanterm? harbor's", limit: 5, filters:).map { it['id'] })
  end

  private

  # @return [Array<Integer>] ids of new memories, oldest first
  def store(*texts)
    texts.each_with_index.map do |content, number|
      HTM.db[:nodes].insert(content:, content_hash: "#{@marker}#{number}", token_count: 1,
                            metadata: Sequel.pg_jsonb(marker: @marker, group: number % 2, number:))
    end
  end

  def only(**metadata) = "AND metadata @> #{HTM.db.literal(JSON.generate(marker: @marker, **metadata))}::jsonb"

  def all_rows(query, limit, filter)
    tsvector = format(TSVECTOR, filter:)
    return [] if HTM.db.fetch(tsvector, query:).count >= limit

    HTM.db.fetch(format(ALL_ROWS, tsvector:, filter:), query:, limit:).map(&:values)
  end

  def trigram_rows(query, limit, filter, tsvector: nil) = HTM.db.fetch(trigram_sql(query, limit, filter, tsvector:)).map(&:values)

  def trigram_sql(query, limit, filter, tsvector: nil)
    query_literal = HTM.db.literal(query)
    tsvector ||= format(TSVECTOR, filter:).gsub(':query') { query_literal }
    <<~SQL
      WITH tsvector_matches AS (#{tsvector}),
      #{TrigramSql.cte(query_literal:, limit:, additional_sql: filter)}
      SELECT id, text_rank FROM trigram_matches ORDER BY text_rank DESC, id DESC LIMIT #{limit}
    SQL
  end
end
