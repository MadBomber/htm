# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'

# Event time (#110): when a memory happened, as opposed to when HTM stored it
class EventTimeTest < Minitest::Test
  NOW = Time.utc(2026, 6, 15, 12)

  # -- HTM::EventTime, no database ------------------------------------------

  def test_infer_reads_relative_and_absolute_times
    assert_equal(Time.utc(2026, 6, 14), day(HTM::EventTime.infer('I fixed the build yesterday', reference: NOW)))
    assert_equal Time.utc(2026, 6, 12), day(HTM::EventTime.infer('three days ago we met', reference: NOW))
    assert_equal Time.utc(2025, 3, 3), day(HTM::EventTime.infer('Deployed on March 3, 2025.', reference: NOW))
    assert_equal 1969, HTM::EventTime.infer('In 1969 Apollo 11 landed', reference: NOW).year
  end

  def test_infer_ignores_future_and_timeless_text
    assert_nil HTM::EventTime.infer('we ship next week', reference: NOW)
    assert_nil HTM::EventTime.infer('PostgreSQL supports pgvector', reference: NOW)
  end

  # "last week" is only part of the phrase
  def test_infer_reads_a_part_of_a_named_period
    {
      'We moved in the last week of August 2023.'     => Time.utc(2023, 8, 25),
      'We met last Friday of March 2025, not in 2024' => Time.utc(2025, 3, 28),
      'The second week of March 2025 was quiet'       => Time.utc(2025, 3, 1),
      'last weekend of January 2026 we went skiing'   => Time.utc(2026, 1, 1),
      'yesterday we planned the last week of May'     => Time.utc(2026, 6, 14),
      'It was the last week of work'                  => Time.utc(2026, 6, 7)
    }.each { |text, time| assert_equal time, day(HTM::EventTime.infer(text, reference: NOW)), text }
    assert_nil HTM::EventTime.infer('the last day of the month is busy', reference: NOW)
  end

  def test_coerce_reads_a_part_of_a_named_period_or_refuses_it
    assert_equal Time.utc(2023, 8, 25), HTM::EventTime.coerce('the last week of August 2023', now: NOW)
    assert_raises(ArgumentError) { HTM::EventTime.coerce('the second week of March 2025', now: NOW) }
  end

  def test_coerce_accepts_times_dates_and_strings
    assert_equal Time.utc(2025, 1, 2), HTM::EventTime.coerce(Time.utc(2025, 1, 2))
    assert_equal Time.local(2025, 1, 2), HTM::EventTime.coerce(Date.new(2025, 1, 2))
    assert_equal Time.utc(2025, 1, 2, 3), HTM::EventTime.coerce('2025-01-02T03:00:00Z')
    assert_equal Time.utc(2026, 6, 14), day(HTM::EventTime.coerce('yesterday', now: NOW))
    assert_raises(ArgumentError) { HTM::EventTime.coerce('not a time at all', 'occurred_at') }
  end

  def test_for_content_prefers_a_stated_time
    stated = Time.utc(2020, 1, 1)

    assert_equal({ occurred_at: stated, time_source: 'stated' },
                 HTM::EventTime.for_content('yesterday it rained', occurred_at: stated, now: NOW))
  end

  def test_for_content_infers_or_falls_back_to_recorded
    assert_equal 'inferred', HTM::EventTime.for_content('yesterday it rained', now: NOW)[:time_source]
    assert_equal({ time_source: 'recorded' }, HTM::EventTime.for_content('it rains', now: NOW))

    HTM.config.stub(:infer_event_time, false) do
      assert_equal({ time_source: 'recorded' }, HTM::EventTime.for_content('yesterday it rained', now: NOW))
    end
  end

  def test_derived_from_spans_every_source
    early = { occurred_at: Time.utc(2026, 1, 1), valid_from: Time.utc(2026, 1, 1) }
    late  = { occurred_at: Time.utc(2026, 2, 1), occurred_until: Time.utc(2026, 3, 1) }

    span = HTM::EventTime.derived_from(early, late)

    assert_equal [Time.utc(2026, 1, 1), Time.utc(2026, 3, 1), 'derived'], span.values_at(:occurred_at, :occurred_until, :time_source)
    refute span.key?(:valid_from), 'validity is only copied from a single source'
    assert_equal Time.utc(2026, 1, 1), HTM::EventTime.derived_from(early)[:valid_from]
    assert_nil HTM::EventTime.derived_from(early)[:occurred_until]
  end

  def test_event_times_validation
    assert_raises(HTM::ValidationError) do
      HTM::InputValidator.event_times!(occurred_at: '2026-02-01', occurred_until: '2026-01-01')
    end
    assert_raises(HTM::ValidationError) { HTM::InputValidator.event_times!(valid_from: 'gibberish words') }
    assert_raises(HTM::ValidationError) { HTM::InputValidator.time_axis!('sideways') }
  end

  # -- Database ----------------------------------------------------------------

  def test_trigger_fills_occurred_at_from_created_at
    with_database do
      node = HTM::Models::Node.create(content: "#{@marker} plain", token_count: 1)

      assert_equal node.created_at.to_i, node.occurred_at.to_i
      assert_equal 'recorded', node.time_source
    end
  end

  def test_database_rejects_a_span_that_ends_before_it_starts
    with_database do
      assert_raises(Sequel::CheckConstraintViolation) do
        HTM::Models::Node.create(content: "#{@marker} bad", token_count: 1,
                                 occurred_at: Time.utc(2026, 2, 1), occurred_until: Time.utc(2026, 1, 1))
      end
    end
  end

  def test_remember_stores_stated_and_inferred_event_times
    with_database do
      stated   = node(@htm.remember("#{@marker} launch", occurred_at: '2024-05-01T00:00:00Z', valid_until: '2025-01-01'))
      inferred = node(@htm.remember("#{@marker} we deployed on March 3, 2025"))
      plain    = node(@htm.remember("#{@marker} no time here"))

      assert_equal [Time.utc(2024, 5, 1), 'stated'], [stated.occurred_at, stated.time_source]
      refute_nil stated.valid_until
      assert_equal [Time.utc(2025, 3, 3), 'inferred'], [day(inferred.occurred_at), inferred.time_source]
      assert_equal 'recorded', plain.time_source
      assert_raises(HTM::ValidationError) { @htm.remember("#{@marker} x", occurred_at: '2026-02-01', occurred_until: '2026-01-01') }
    end
  end

  def test_recall_filters_on_event_time_or_recorded_time
    with_database do
      @htm.remember("#{@marker} migration happened", occurred_at: Time.utc(2020, 3, 10))
      range = Time.utc(2020, 3, 1)..Time.utc(2020, 3, 31)

      assert_equal 1, recall(timeframe: range).size
      assert_empty recall(timeframe: range, time_axis: :recorded)
    end
  end

  def test_recall_finds_a_span_that_overlaps_the_timeframe
    with_database do
      @htm.remember("#{@marker} quarter digest", occurred_at: Time.utc(2020, 1, 1), occurred_until: Time.utc(2020, 3, 31))

      assert_equal 1, recall(timeframe: Time.utc(2020, 2, 10)..Time.utc(2020, 2, 11)).size
      assert_empty recall(timeframe: Time.utc(2020, 5, 1)..Time.utc(2020, 5, 2))
    end
  end

  def test_recall_as_of_keeps_the_state_true_at_that_moment
    with_database do
      @htm.remember("#{@marker} editor vim", occurred_at: Time.utc(2020, 1, 1), valid_until: Time.utc(2022, 1, 1))
      @htm.remember("#{@marker} editor helix", occurred_at: Time.utc(2022, 1, 1))

      assert_equal(['vim'], recall(as_of: Time.utc(2021, 6, 1)).map { it['content'].split.last })
      assert_equal(['helix'], recall(as_of: Time.utc(2023, 6, 1)).map { it['content'].split.last })
    end
  end

  def test_propositions_take_their_source_event_time
    with_database do
      source = HTM::Models::Node.create(content: "#{@marker} source", token_count: 1, occurred_at: Time.utc(2019, 7, 1))
      stub_extracted_propositions(["#{@marker} a fact.", "#{@marker} happened on March 3, 2025."]) do
        HTM::Jobs::GeneratePropositionsJob.perform(node_id: source.id, robot_id: @htm.robot_id)
      end

      fact   = HTM::Models::Node.first(content: "#{@marker} a fact.")
      stated = HTM::Models::Node.first(content: "#{@marker} happened on March 3, 2025.")
      assert_equal [Time.utc(2019, 7, 1), 'derived'], [fact.occurred_at, fact.time_source]
      assert_equal [Time.utc(2025, 3, 3), 'inferred'], [day(stated.occurred_at), stated.time_source]
    end
  end

  def test_supersede_closes_the_stale_nodes_validity
    with_database do
      stale   = HTM::Models::Node.create(content: "#{@marker} old", token_count: 1, occurred_at: Time.utc(2020, 1, 1))
      current = HTM::Models::Node.create(content: "#{@marker} new", token_count: 1, occurred_at: Time.utc(2021, 1, 1))

      HTM::Robots::Actions.supersede_node(stale_id: stale.id, current_id: current.id, reason: 'changed')

      assert_equal Time.utc(2021, 1, 1), HTM::Models::Node.with_deleted.first(id: stale.id).valid_until
    end
  end

  def test_merge_widens_the_kept_nodes_span
    with_database do
      keep = HTM::Models::Node.create(content: "#{@marker} keep", token_count: 1, occurred_at: Time.utc(2020, 6, 1))
      drop = HTM::Models::Node.create(content: "#{@marker} drop", token_count: 1, occurred_at: Time.utc(2020, 1, 1))

      HTM::Robots::Actions.merge_nodes(keep_id: keep.id, drop_ids: [drop.id])

      keep.refresh
      assert_equal [Time.utc(2020, 1, 1), Time.utc(2020, 6, 1), 'derived'],
                   [keep.occurred_at, keep.occurred_until, keep.time_source]
    end
  end

  def test_archive_digest_spans_the_archived_nodes
    with_database do
      nodes = [Time.utc(2020, 1, 1), Time.utc(2020, 4, 1)].map do |at|
        HTM::Models::Node.create(content: "#{@marker} cold #{at.month}", token_count: 1, occurred_at: at)
      end

      result = HTM::Robots::Actions.archive_nodes(htm: @htm, node_ids: nodes.map(&:id), summary: "#{@marker} digest")

      digest = HTM::Models::Node[result[:digest]]
      assert_equal [Time.utc(2020, 1, 1), Time.utc(2020, 4, 1), 'derived'],
                   [digest.occurred_at, digest.occurred_until, digest.time_source]
    end
  end

  private

  def day(time) = Time.utc(time.year, time.month, time.day)

  def node(id) = HTM::Models::Node[id]

  def recall(**)
    @htm.recall(@marker, strategy: :fulltext, raw: true, **)
  end

  def with_database
    skip_without_database
    configure_htm_with_mocks
    @marker = "eventtime#{SecureRandom.hex(6)}"
    @htm = HTM.new(robot_name: "event-time-#{@marker}")
    yield
  ensure
    cleanup if @marker && database_available?
  end

  def cleanup
    ids = HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "%#{@marker}%")).select_map(:id)
    HTM::Models::NodeTag.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::RobotNode.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    robot = HTM::Models::Robot.first(name: "event-time-#{@marker}")
    HTM::Models::RobotNode.dataset.unfiltered.where(robot_id: robot.id).delete if robot
    robot&.delete
  end
end
