# frozen_string_literal: true

require_relative 'test_helper'
require 'minitest/mock'
require 'securerandom'

class GeneratePropositionsJobTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks
    @prefix = "proposition job #{SecureRandom.hex(6)}"
    @robot = HTM::Models::Robot.create(name: "propositions-#{SecureRandom.hex(6)}")
    @source = HTM::Models::Node.create(content: "#{@prefix} source", token_count: 3)
  end

  def teardown
    return unless database_available? && @prefix

    ids = HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "#{@prefix}%")).select_map(:id)
    HTM::Models::RobotNode.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::NodeTag.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    @robot&.destroy
  end

  def test_skips_propositions_already_stored_and_keeps_going
    stored = "#{@prefix} already stored."
    HTM::Models::Node.create(content: stored, token_count: 3)
    fresh = ["#{@prefix} first new.", "#{@prefix} second new."]

    stub_extracted_propositions([stored, fresh[0], fresh[0], fresh[1]]) do
      HTM::Jobs::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id)
    end

    fresh.each do |text|
      nodes = HTM::Models::Node.where(content: text).all
      assert_equal 1, nodes.size, "expected one node for #{text}"
      assert_equal [@source.id], derived_from(nodes.first)
    end
    assert_equal 1, HTM::Models::Node.where(content: stored).count
  end

  def test_revives_a_proposition_deleted_with_its_old_chunk
    text = "#{@prefix} revived."
    old_source = HTM::Models::Node.create(content: "#{@prefix} old chunk", token_count: 3)
    old = HTM::Models::Node.create(content: text, token_count: 3, epistemic_status: 'extracted')
    HTM::Models::NodeLink.link(from: old.id, to: old_source.id, kind: 'derived_from')
    old.soft_delete!

    stub_extracted_propositions([text]) do
      HTM::Jobs::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id)
    end

    old = HTM::Models::Node[old.id]
    refute_nil old, "the proposition should be active again"
    assert_equal [@source.id], derived_from(old), "relinked to the new source only"
  end

  # A file chunk is extracted too, but it is a source of facts, not one
  def test_extracts_from_a_file_chunk_but_not_from_its_own_propositions
    chunk = HTM::Models::Node.create(content: "#{@prefix} chunk", token_count: 3, epistemic_status: 'extracted')
    fact = "#{@prefix} chunk fact."

    stub_extracted_propositions([fact]) do
      HTM::Jobs::GeneratePropositionsJob.perform(node_id: chunk.id, robot_id: @robot.id)
    end
    proposition = HTM::Models::Node.first(content: fact)

    assert_equal [chunk.id], derived_from(proposition)
    HTM::PropositionService.stub(:extract_attributed, ->(*, **) { flunk 'a proposition must not yield propositions' }) do
      HTM::Jobs::GeneratePropositionsJob.perform(node_id: proposition.id, robot_id: @robot.id)
    end
  end

  # speaker

  def test_stores_the_speaker_in_the_proposition_metadata
    said = "#{@prefix} said by the user."
    plain = "#{@prefix} said by nobody."
    propositions = [HTM::PropositionService::Proposition.new(text: said, speaker: "user"),
                    HTM::PropositionService::Proposition.new(text: plain, speaker: nil)]

    HTM::PropositionService.stub(:extract_attributed, propositions) do
      HTM::Jobs::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id)
    end

    assert_equal "user", HTM::Models::Node.first(content: said).metadata["speaker"]
    refute_includes HTM::Models::Node.first(content: plain).metadata.to_h, "speaker"
    by_speaker = HTM::Models::Node.where(Sequel.like(:content, "#{@prefix}%")).where(Sequel.lit("metadata @> ?", { speaker: "user" }.to_json))
    assert_equal [said], by_speaker.select_map(:content)
  end

  def test_store_proposition_takes_a_speaker
    text = "#{@prefix} stored by hand."

    node = HTM::Jobs::GeneratePropositionsJob.store_proposition(text, source: @source, robot_id: @robot.id, speaker: "assistant") { it }

    assert_equal "assistant", HTM::Models::Node[node.id].metadata["speaker"]
  end

  def test_proposition_metadata_holds_the_speaker_only_when_there_is_one
    assert_equal({ metadata: { "speaker" => "user" } }, HTM::Models::Node.proposition_metadata("user"))
    assert_empty HTM::Models::Node.proposition_metadata(nil)
  end

  # context

  def test_extract_for_gives_the_extractor_the_context_of_the_node
    file = HTM::Models::FileSource.create(file_path: "/tmp/#{@prefix.tr(" ", "_")}.md")
    HTM::Models::Node.create(content: "#{@prefix} Alice Chen leads billing.", token_count: 3, source_id: file.id, chunk_position: 0)
    chunk = HTM::Models::Node.create(content: "#{@prefix} She moved the invoices yesterday.", token_count: 3, source_id: file.id,
                                     chunk_position: 1, occurred_at: Time.utc(2026, 12, 15),
                                     metadata: Sequel.pg_jsonb("speaker" => "user"))
    seen = []
    HTM.configuration.proposition_extractor = lambda { |text, context|
      seen << [text, context]
      ["Alice Chen moved the invoices on December 14, 2026."]
    }

    propositions = HTM::Jobs::GeneratePropositionsJob.extract_for(chunk)

    text, context = seen.first
    assert_equal chunk.content, text
    assert_equal "#{@prefix} Alice Chen leads billing.", context[:preceding_context]
    assert_equal Time.utc(2026, 12, 15), context[:observed_on]
    assert_equal([["Alice Chen moved the invoices on December 14, 2026.", "user"]], propositions.map { [it.text, it.speaker] })
  ensure
    HTM::Models::Node.dataset.unfiltered.where(source_id: file.id).delete if file
    file&.delete
  end

  def test_perform_extracts_with_context_and_stores_absolute_dates_as_event_time
    @source.update(occurred_at: Time.utc(2026, 12, 15), metadata: Sequel.pg_jsonb("speaker" => "user"))
    text = "#{@prefix} moved on December 14, 2026."
    HTM.configuration.proposition_extractor = ->(_text, context) { ["[speaker: #{context[:speaker]}] #{text}"] }

    HTM::Jobs::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id)
    proposition = HTM::Models::Node.first(content: text)

    assert_equal "user", proposition.metadata["speaker"]
    assert_equal [2026, 12, 14], proposition.occurred_at.utc.to_a.values_at(5, 4, 3)
    assert_equal "inferred", proposition.time_source
  end

  def test_a_proposition_another_source_states_again_is_counted_once
    text = "#{@prefix} restated."
    other = HTM::Models::Node.create(content: "#{@prefix} other source", token_count: 3)
    stub_extracted_propositions([text]) do
      HTM::Jobs::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id)
      2.times { HTM::Jobs::GeneratePropositionsJob.perform(node_id: other.id, robot_id: @robot.id) }
    end

    proposition = HTM::Models::Node.first(content: text)
    assert_equal 2, proposition.restated_count, "the re-run over the other source counts nothing"
    assert_equal [@source.id, other.id].sort, derived_from(proposition).sort
  end

  def test_a_plain_node_holding_the_text_is_not_counted
    text = "#{@prefix} plain."
    plain = HTM::Models::Node.create(content: text, token_count: 3)

    refute HTM::Jobs::GeneratePropositionsJob.restated?(plain, @source)
    assert_equal 1, plain.refresh.restated_count
  end

  def test_file_chunks_on_either_side_are_not_counted
    file = HTM::Models::FileSource.create(file_path: "/nonexistent/#{@prefix}.md", file_hash: @prefix,
                                          mtime: Time.now, last_synced_at: Time.now)
    chunk = HTM::Models::Node.create(content: "#{@prefix} chunk", token_count: 3, source_id: file.id)
    from_chunk = HTM::Models::Node.create_proposition("#{@prefix} from a chunk.", source: chunk, robot_id: @robot.id)
    from_source = HTM::Models::Node.create_proposition("#{@prefix} from a node.", source: @source, robot_id: @robot.id)

    refute HTM::Jobs::GeneratePropositionsJob.restated?(from_chunk, @source), "a chunk's proposition"
    refute HTM::Jobs::GeneratePropositionsJob.restated?(from_source, chunk), "stated again by a chunk"
    assert_equal [1, 1], [from_chunk.refresh.restated_count, from_source.refresh.restated_count]
  ensure
    HTM::Models::Node.dataset.unfiltered.where(source_id: file.id).update(source_id: nil) if file
    file&.destroy
  end

  private

  def derived_from(node)
    HTM::Models::NodeLink.of_kind(:derived_from).where(from_node_id: node.id).select_map(:to_node_id)
  end
end
