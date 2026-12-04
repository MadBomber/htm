# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'
require 'stringio'

# The command-line input helpers behind htm recall, remember, purge, ...
class MemoryCommandsHelpersTest < Minitest::Test
  Commands = HTM::Admin::MemoryCommands

  def test_parse_metadata_reads_json_values_and_keeps_other_strings
    parsed = Commands.parse_metadata({ "version" => "2", "reviewed" => "true", "env" => "production", "none" => "null" })

    assert_equal({ "version" => 2, "reviewed" => true, "env" => "production", "none" => nil }, parsed)
    assert_empty Commands.parse_metadata(nil)
  end

  def test_read_text_joins_words_or_reads_stdin
    assert_equal "a b", Commands.read_text(%w[a b])
    assert_equal "piped", Commands.read_text([], input: StringIO.new("  piped\n"))
    assert_equal "dash", Commands.read_text(["-"], input: StringIO.new("dash"))
  end

  def test_read_text_rejects_no_text
    assert_raises(HTM::Admin::Error) { Commands.read_text([], input: StringIO.new(" \n")) }
  end

  def test_cutoff
    now = Time.now

    assert_in_delta now - (3 * 86_400), Commands.cutoff(days: 3), 5
    assert_equal Time.parse("2026-01-02T00:00:00Z"), Commands.cutoff(days: 3, before: "2026-01-02T00:00:00Z")
    assert_raises(ArgumentError) { Commands.cutoff(days: 3, before: "not a time") }
  end

  def test_robot_name_prefers_the_option_then_the_environment
    assert_equal "given", Commands.robot_name("given")
    saved = ENV.delete("HTM_ROBOT_NAME")

    assert_equal "htm_cli", Commands.robot_name
    ENV["HTM_ROBOT_NAME"] = "from_env"

    assert_equal "from_env", Commands.robot_name
  ensure
    saved ? ENV.store("HTM_ROBOT_NAME", saved) : ENV.delete("HTM_ROBOT_NAME")
  end

  def test_preview_is_one_line_and_truncated
    assert_equal "a b", Commands.preview("a\n  b")
    assert_equal "abc...", Commands.preview("abcdef", 3)
  end
end

# The memory consoles against the test database
class MemoryCommandsConsoleTest < Minitest::Test
  Commands = HTM::Admin::MemoryCommands

  def setup
    skip_without_database
    configure_htm_with_mocks

    @htm = HTM.new(robot_name: "MemoryCommandsConsoleTest")
    @marker = "memcmd#{SecureRandom.hex(4)}"
    @node_id = @htm.remember("The #{@marker} service stores vectors in PostgreSQL", metadata: { kind: "test" })
  end

  def teardown
    return unless database_available?

    HTM::Models::Node.with_deleted.where(Sequel.like(:content, "%#{@marker}%")).each do |node|
      @htm.forget(node.id, soft: false, confirm: :confirmed)
    end
  end

  def test_recall_prints_matching_memories
    out = StringIO.new

    result = console(:Search, out:).recall(@marker, strategy: "fulltext", metadata: { "kind" => "test" })

    assert_equal([@node_id], result[:results].map { it[:id] })
    assert_includes out.string, "[#{@node_id}]"
    assert_includes out.string, "stores vectors"
  end

  def test_recall_json_prints_only_json
    out = StringIO.new

    console(:Search, out:, json: true).recall(@marker, strategy: "fulltext")

    assert_equal @node_id, JSON.parse(out.string)["results"].first["id"]
  end

  def test_recall_rejects_an_unknown_strategy
    assert_raises(ArgumentError) { console(:Search).recall(@marker, strategy: "psychic") }
  end

  def test_show_prints_the_node
    out = StringIO.new

    console(:Search, out:).show(@node_id)

    assert_includes out.string, "Node #{@node_id}"
    assert_includes out.string, '{"kind":"test"}'
  end

  def test_tag_and_untag
    edit = console(:Edit)

    edit.tag(@node_id, ["#{@marker}:child"])

    assert_includes @htm.long_term_memory.node_topics(@node_id), "#{@marker}:child"

    edit.untag(@node_id, "#{@marker}:child")

    refute_includes @htm.long_term_memory.node_topics(@node_id), "#{@marker}:child"
  end

  def test_forget_then_restore
    edit = console(:Edit)

    edit.forget([@node_id])

    assert_predicate HTM::Models::Node.with_deleted.first(id: @node_id), :deleted?
    assert_includes edit.deleted(limit: 100)[:nodes].map { it[:id] }, @node_id

    edit.restore([@node_id])

    refute_predicate HTM::Models::Node.with_deleted.first(id: @node_id), :deleted?
  end

  def test_permanent_forget_asks_first
    out = StringIO.new

    assert_nil console(:Edit, out:, input: StringIO.new("no\n")).forget([@node_id], permanent: true)
    assert_includes out.string, "Cancelled."
    refute_nil HTM::Models::Node.with_deleted.first(id: @node_id)
  end

  def test_forget_matching
    result = console(:Edit, assume_yes: true).forget_matching(@marker, permanent: true)

    assert_equal [@node_id], result[:node_ids]
    assert_nil HTM::Models::Node.with_deleted.first(id: @node_id)
  end

  private

  def console(name, out: StringIO.new, **)
    Commands.const_get(name).new(memory: @htm, out:, **)
  end
end
