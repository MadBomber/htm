# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'

# The lines the memory commands print, built from plain result hashes
class MemoryCommandsTextTest < Minitest::Test
  Text = HTM::Admin::MemoryCommands::Text

  def test_id_line_is_nil_without_ids
    assert_nil Text.id_line('  from', [])
    assert_nil Text.id_line('  from', nil)
    assert_equal '  from: #3, #4', Text.id_line('  from', [3, 4])
  end

  def test_entry_lines_leave_out_what_the_entry_lacks
    assert_empty Text.entry_lines({ tags: [], evidence: [] })
    assert_equal ['    tags: db, ai', '    (superseded)', '    from: #3', '    conflicts with: #9'],
                 Text.entry_lines({ tags: %w[db ai], history_note: '(superseded)', evidence: [3], conflicts: [9] })
  end

  def test_remembered_lines_show_only_what_differs_from_a_plain_memory
    plain = { superseded: [], epistemic_status: 'asserted', confidence: nil, evidence: [],
              occurred_at: '2026-03-01T09:00:00Z', created_at: '2026-03-01T09:00:00Z', tags: [] }

    assert_empty Text.remembered_lines(plain)
    lines = Text.remembered_lines(plain.merge(superseded: [7], epistemic_status: 'inferred', confidence: 0.6,
                                              occurred_at: '2026-02-01T09:00:00Z'))
    assert_equal '  supersedes: #7', lines[0]
    assert_match(/\A  known: .* 0\.60\z/, lines[1])
    assert_equal '  occurred: 2026-02-01 09:00', lines[2]
  end

  def test_forgot_reports_by_permanence
    assert_equal 'Forgot 2 nodes: 4, 5 (restore with: htm restore ID)', Text.forgot({ node_ids: [4, 5], permanent: false })
    assert_equal 'Permanently deleted 1 node: 4', Text.forgot({ node_ids: [4], permanent: true })
    assert_equal 'Forgot 0 nodes.', Text.forgot({ node_ids: [], permanent: false })
  end

  def test_first_mention_lines_without_matches
    assert_equal ['0 memories for "x"', 'Nothing in memory mentions it.'],
                 Text.first_mention_lines({ matches: 0, topic: 'x', earlier_indirect: [] })
  end

  def test_timeline_line_for_a_transition
    entry = { type: 'transition', at: '2026-06-01T09:00:00Z', kind: 'supersedes', node_id: 12, replaces: 10,
              transition: 'changed', reason: 'moved' }
    assert_equal '2026-06-01 09:00  -> #12 supersedes #10 (changed): moved', Text.timeline_line(entry)
    assert_equal '2026-06-01 09:00  -> #10 merged into #12',
                 Text.timeline_line(entry.merge(kind: 'merged_into', transition: nil, reason: nil))
  end

  def test_proposition_line_marks_stored_ones_with_their_id
    assert_equal '[12] Sky is blue.', Text.proposition_line('Sky is blue.', 12)
    assert_equal '- Sky is blue.', Text.proposition_line('Sky is blue.', nil)
  end

  def test_validity_only_when_the_node_states_a_window
    assert_nil Text.validity({})
    assert_equal 'occurred_at .. 2026-01-01', Text.validity({ valid_until: '2026-01-01' })
  end
end
