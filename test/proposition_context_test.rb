# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'

class PropositionContextTest < Minitest::Test
  include ExactNeighbors

  Context = HTM::PropositionContext

  def setup
    skip_without_database
    configure_htm_with_mocks
    @key = "proposition context #{SecureRandom.hex(6)}"
    @source = HTM::Models::FileSource.create(file_path: "/tmp/#{@key.tr(' ', '_')}.md")
    @chunks = ['Alice Chen leads the billing team.', 'She moved the invoices to the new API.', 'It broke the export.']
              .each_with_index.map { |text, position| node("#{text} #{@key}", source_id: @source.id, chunk_position: position) }
  end

  def teardown
    return unless database_available? && @key

    HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "%#{@key}%")).delete
    @source&.delete
    reset_htm_configuration
  end

  # previous_chunk

  def test_previous_chunk_is_the_chunk_just_before_in_the_same_file
    assert_equal @chunks[1].id, Context.previous_chunk(@chunks[2]).id
    assert_equal @chunks[0].id, Context.previous_chunk(@chunks[1]).id
  end

  def test_the_first_chunk_and_a_node_outside_a_file_have_no_previous_chunk
    assert_nil Context.previous_chunk(@chunks[0])
    assert_nil Context.previous_chunk(node("A remembered message #{@key}"))
  end

  def test_previous_chunk_skips_a_deleted_chunk_and_other_files
    other = HTM::Models::FileSource.create(file_path: "/tmp/#{@key.tr(' ', '_')}_other.md")
    node("Another file #{@key}", source_id: other.id, chunk_position: 1)
    @chunks[1].soft_delete!

    assert_equal @chunks[0].id, Context.previous_chunk(@chunks[2]).id
  ensure
    HTM::Models::Node.dataset.unfiltered.where(source_id: other.id).delete if other
    other&.delete
  end

  # preceding_context

  def test_preceding_context_is_the_previous_chunk
    assert_equal @chunks[1].content, Context.preceding_context(@chunks[2], limit: 1000)
  end

  def test_preceding_context_keeps_the_end_within_the_limit
    context = Context.preceding_context(@chunks[2], limit: 30)

    assert context.start_with?(Context::ELLIPSIS)
    assert context.end_with?(@key.split.last)
    assert_operator context.length, :<=, 30 + Context::ELLIPSIS.length
  end

  def test_preceding_context_is_empty_with_a_zero_limit_or_nothing_before
    assert_equal '', Context.preceding_context(@chunks[2], limit: 0)
    assert_equal '', Context.preceding_context(@chunks[0], limit: 1000)
  end

  def test_preceding_context_limit_defaults_to_the_configuration
    HTM.configuration.proposition.context_limit = 0

    assert_equal '', Context.preceding_context(@chunks[2])
  end

  # tail

  def test_tail_returns_a_text_that_fits_whole
    assert_equal 'short text', Context.tail("  short text\n", 10)
    assert_equal '', Context.tail(nil, 10)
  end

  def test_tail_cuts_at_a_word
    assert_equal '...brown fox', Context.tail('the quick brown fox', 12)
  end

  def test_tail_keeps_an_unbroken_text_as_cut
    assert_equal '...defgh', Context.tail('abcdefgh', 5)
  end

  # speaker

  def test_speaker_reads_the_metadata
    assert_equal 'user', Context.speaker(node("Said by the user #{@key}", metadata: { 'speaker' => ' user ' }))
  end

  def test_speaker_is_nil_when_not_recorded
    assert_nil Context.speaker(@chunks[0])
    assert_nil Context.speaker(node("Blank speaker #{@key}", metadata: { 'speaker' => ' ' }))
  end

  # existing

  def test_existing_lists_the_nearest_propositions_first
    source = node("Billing runs on Stripe #{@key}", embedding: [1.0, 0.0, 0.0])
    near = proposition("The billing system runs on Stripe #{@key}", [1.0, 0.0, 0.0])
    far = proposition("The office is in Berlin #{@key}", [0.0, 0.1, 0.9])
    node("Not a proposition #{@key}", embedding: [1.0, 0.0, 0.0])

    ours = Context.existing(source, limit: 10_000).select { it.include?(@key) }

    assert_equal [near.content, far.content], ours, "nearest first, propositions only, not the node itself"
    assert_equal [near.content], Context.existing(source, limit: 1)
  end

  def test_existing_is_empty_when_off_or_without_an_embedding
    source = node("Billing runs on Stripe #{@key}", embedding: [1.0, 0.0, 0.0])
    proposition("The billing system runs on Stripe #{@key}", [0.9, 0.1, 0.0])

    assert_empty Context.existing(source, limit: 0)
    assert_empty Context.existing(source), 'off by default'
    assert_empty Context.existing(@chunks[0], limit: 5), 'no embedding yet'
  end

  def test_existing_limit_defaults_to_the_configuration
    source = node("Billing runs on Stripe #{@key}", embedding: [1.0, 0.0, 0.0])
    near = proposition("The billing system runs on Stripe #{@key}", [1.0, 0.0, 0.0])
    HTM.configuration.proposition.existing_limit = 1

    assert_equal [near.content], Context.existing(source)
  end

  # for

  def test_for_gathers_everything_known_about_a_node
    chunk = @chunks[2]
    chunk.update(occurred_at: Time.utc(2026, 12, 15), metadata: Sequel.pg_jsonb('speaker' => 'user'))

    context = Context.for(chunk)

    assert_equal %i[preceding_context observed_on speaker existing], context.keys
    assert_equal @chunks[1].content, context[:preceding_context]
    assert_equal Time.utc(2026, 12, 15), context[:observed_on]
    assert_equal 'user', context[:speaker]
    assert_empty context[:existing]
  end

  private

  def node(content, embedding: nil, **columns)
    columns[:metadata] = Sequel.pg_jsonb(columns[:metadata]) if columns[:metadata]
    HTM::Models::Node.create(content:, token_count: 5, **columns).tap { embed(it, embedding) if embedding }
  end

  def proposition(content, embedding)
    node(content, embedding:, epistemic_status: 'extracted')
  end

  def embed(node, vector)
    node.update(embedding: HTM::SqlBuilder.sanitize_embedding(vector), embedding_dimension: vector.size)
  end
end
