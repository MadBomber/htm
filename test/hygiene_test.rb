# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'
require_relative 'write_gate_test_support'

# HTM::Hygiene and HTM#hygiene_audit / HTM#hygiene_clean: finding and
# removing the noise already in memory
class HygieneTest < Minitest::Test
  include EntityTestSupport
  include WriteGateTestSupport

  Hygiene = HTM::Hygiene

  def setup
    super
    @htm = HTM.new(robot_name: "Hygiene #{@marker}")
    @first_id = HTM.db[:nodes].max(:id).to_i
    @good = node(PROSE)
    @trace = node(RUBY_TRACE)
    @output = node(BUNDLE_OUTPUT)
    @secret = node(secret_content('aws_access_key'))
  end

  # ---- audit ----

  def test_audit_lists_noise_and_secrets_and_changes_nothing
    before = HTM.db[:nodes].where(id: ids).select_map(%i[id metadata deleted_at updated_at])

    report = audit

    assert_equal([@trace.id, @output.id, @secret.id], report[:candidates].map { it[:node_id] })
    assert_equal 4, report[:scanned]
    assert_equal @secret.id, report[:last_id]
    assert_equal before, HTM.db[:nodes].where(id: ids).select_map(%i[id metadata deleted_at updated_at])
  end

  def test_a_noise_candidate
    found = audit[:candidates].first

    assert_equal %i[node_id score reasons secrets action preview], found.keys
    assert_equal [['looks like a stack trace'], [], :remove], found.values_at(:reasons, :secrets, :action)
    assert_operator found[:score], :>=, 0.7
    assert_match(/\Aundefined method/, found[:preview])
  end

  def test_a_secret_candidate_is_for_review_and_shows_no_content
    found = audit[:candidates].last

    assert_equal [['aws_access_key'], :review, nil], found.values_at(:secrets, :action, :preview)
    refute_includes found.to_s, FAKE_SECRETS['aws_access_key']
  end

  def test_audit_skips_soft_deleted_nodes
    @trace.soft_delete!

    assert_equal([@output.id, @secret.id], audit[:candidates].map { it[:node_id] })
  end

  def test_audit_stops_at_the_limit_and_continues_after_the_last_id
    first = audit(limit: 1)
    rest = audit(after_id: first[:last_id])

    assert_equal([@trace.id], first[:candidates].map { it[:node_id] })
    assert_equal([@output.id, @secret.id], rest[:candidates].map { it[:node_id] })
  end

  def test_audit_takes_a_threshold
    assert_equal([@secret.id], audit(threshold: 1.01)[:candidates].map { it[:node_id] })
  end

  def test_audit_reads_in_batches
    queries = []
    logger = Object.new
    logger.define_singleton_method(:info) { |sql| queries << sql if sql.include?('FROM "nodes"') }
    %i[debug warn error].each { |level| logger.define_singleton_method(level) { |*| nil } }

    HTM.db.loggers << logger
    report = audit(batch_size: 2)
    HTM.db.loggers.delete(logger)

    assert_equal 3, report[:candidates].size
    assert_operator queries.size, :>=, 2
    assert(queries.all? { it.include?('LIMIT 2') })
    refute(queries.any? { it.include?('embedding') })
  end

  def test_each_row_walks_every_row_once_in_id_order
    dataset = Hygiene.nodes.where(id: ids)

    assert_equal(ids, Hygiene.each_row(dataset, batch_size: 3).map { it[:id] })
    assert_equal(ids, Hygiene.each_row(dataset, batch_size: 4).map { it[:id] })
    assert_equal(ids.last(2), Hygiene.each_row(dataset, batch_size: 1, after_id: ids[1]).map { it[:id] })
  end

  def test_a_file_chunk_is_assessed_for_secrets_only
    source = HTM::Models::FileSource.create(file_path: "/tmp/#{@marker}.md")
    @trace.update(source_id: source.id)
    @secret.update(source_id: source.id)

    assert_equal([@output.id, @secret.id], audit[:candidates].map { it[:node_id] })
  ensure
    HTM.db[:nodes].where(source_id: source.id).update(source_id: nil)
    source.destroy
  end

  def test_stamped_only_lists_what_warn_mode_stamped_without_scoring
    stamp = { 'score' => 0.9, 'reasons' => ['looks like a stack trace'], 'secrets' => [], 'at' => '2026-01-01T00:00:00Z' }
    @good.update(metadata: Sequel.pg_jsonb('write_gate' => stamp))

    report = HTM::WriteGate.stub(:assess, ->(*, **) { flunk 'scored again' }) { audit(stamped_only: true) }

    assert_equal 1, report[:scanned]
    assert_equal [{ node_id: @good.id, score: 0.9, reasons: ['looks like a stack trace'], secrets: [], action: :remove,
                    preview: Hygiene.preview(@good.content) }], report[:candidates]
  end

  def test_from_stamp_without_a_stamp
    assert_nil Hygiene.from_stamp(id: 1, content: 'x', metadata: nil)
  end

  def test_preview_is_one_short_line
    assert_equal 'a b', Hygiene.preview("a\n   b")
    assert_equal "#{'x' * 80}...", Hygiene.preview('x' * 200)
  end

  def test_node_ids_from_ids_and_candidates
    assert_equal [1, 2, 3, 4], Hygiene.node_ids([1, { node_id: 2 }, { 'node_id' => 3 }, '4'])
    assert_empty Hygiene.node_ids(nil)
    [['x'], [0], [{ id: 1 }], [nil]].each { |bad| assert_raises(HTM::ValidationError) { Hygiene.node_ids(bad) } }
  end

  # ---- plan ----

  def test_plan_sorts_nodes_by_what_may_happen_to_them
    @output.soft_delete!

    plan = Hygiene.plan([@trace.id, @secret.id, @good.id, @output.id, @trace.id])

    assert_equal([@trace.id], plan[:remove].map { it[:node_id] })
    assert_equal([@secret.id], plan[:secrets].map { it[:node_id] })
    assert_equal [{ node_id: @good.id, reason: 'does not score as noise' },
                  { node_id: @output.id, reason: 'not an active node' }], plan[:skipped]
  end

  # ---- clean ----

  def test_clean_is_a_dry_run_unless_confirmed
    [nil, true, 'confirmed'].each do |confirm|
      result = @htm.hygiene_clean(audit[:candidates], confirm:)

      assert result[:dry_run]
      assert_empty result[:removed]
      assert_equal([@trace.id, @output.id], result[:remove].map { it[:node_id] })
    end
    assert_equal 4, HTM::Models::Node.where(id: ids).count
  end

  def test_clean_soft_deletes_the_noise_and_restore_undoes_it
    result = @htm.hygiene_clean(audit[:candidates], confirm: :confirmed)

    refute result[:dry_run]
    assert_equal [@trace.id, @output.id], result[:removed]
    assert_equal [@good.id, @secret.id], HTM::Models::Node.where(id: ids).select_order_map(:id)
    assert_equal 4, HTM::Models::Node.with_deleted.where(id: ids).count

    @htm.restore(@trace.id)

    assert_includes HTM::Models::Node.where(id: ids).select_map(:id), @trace.id
  end

  def test_clean_never_removes_a_node_with_a_secret
    result = @htm.hygiene_clean([@secret.id, { node_id: @secret.id, secrets: [], action: :remove }], confirm: :confirmed)

    assert_empty result[:removed]
    assert_equal([['aws_access_key']], result[:secrets].map { it[:secrets] })
    assert_nil @secret.refresh.deleted_at
    refute_includes result.to_s, FAKE_SECRETS['aws_access_key']
  end

  def test_clean_never_removes_noise_that_also_holds_a_secret
    both = node("#{RUBY_TRACE}\n#{FAKE_SECRETS['github_token']}")

    result = @htm.hygiene_clean([both.id], confirm: :confirmed)

    assert_empty result[:removed]
    assert_equal([both.id], result[:secrets].map { it[:node_id] })
  end

  def test_clean_skips_a_node_that_is_not_noise
    result = @htm.hygiene_clean([@good.id, 2_000_000_000], confirm: :confirmed)

    assert_empty result[:removed]
    assert_equal(['does not score as noise', 'not an active node'], result[:skipped].map { it[:reason] })
    assert_nil @good.refresh.deleted_at
  end

  def test_clean_takes_a_threshold
    result = @htm.hygiene_clean([@trace.id], threshold: 1.01)

    assert_empty result[:remove]
  end

  def test_hygiene_audit_is_the_audit
    assert_equal audit, @htm.hygiene_audit(after_id: @first_id)
  end

  private

  def ids = [@good, @trace, @output, @secret].map(&:id)

  # An audit of this test's nodes only (other tests' nodes may be in the table)
  def audit(**) = Hygiene.audit(after_id: @first_id, **)
end
