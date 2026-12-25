# frozen_string_literal: true

require_relative 'test_helper'
require 'stringio'

# Reading a proposition model's reply (HTM::PropositionReply)
class PropositionReplyTest < Minitest::Test
  Reply = HTM::PropositionReply

  NON_ANSWERS = [
    'NONE',
    'None.',
    'NO FACTS TO EXTRACT.',
    '**NONE**',
    'NONE - the text is a greeting.',
    'Nothing to extract — the text contains only questions…',
    'There is nothing to extract from this text.',
    'No facts to extract.',
    'No extractable facts found in the text.',
    'No atomic propositions can be extracted from the given text.',
    'No factual information is present.',
    'There are no facts in this text.',
    'There are no extractable propositions because the text is a greeting.',
    'I cannot extract any facts from this text.',
    'Unable to extract propositions from the provided text.',
    'The text contains no factual statements.',
    'The provided text does not contain any extractable facts.',
    'The text contains only questions and no facts.',
    'This text is just a greeting.'
  ].freeze

  FACTS = [
    'There are no backups of the staging database.',
    'The report contains only questions from customers.',
    'There are no propositions on the California ballot in 2026.',
    'No facts were disputed at the trial of John Smith.',
    'There are no facts, only interpretations, according to Friedrich Nietzsche.',
    'None of the servers run PostgreSQL 15.',
    'Nothing to extract was left in the coal mine by 1974.',
    'The build log says there is nothing to extract from the archive.',
    'The text contains only questions that Alice wrote for the survey.',
    'The user said there are no facts in the marketing brochure.',
    'The parser cannot extract facts from scanned documents.'
  ].freeze

  def test_non_answers_are_recognized
    assert_empty(NON_ANSWERS.reject { Reply.non_answer?(it) })
  end

  def test_facts_that_resemble_non_answers_are_kept
    assert_empty(FACTS.select { Reply.non_answer?(it) })
  end

  def test_only_list_items_count_when_there_are_any
    reply = "Here are the propositions:\n- Alice leads billing.\n  - Billing runs on Stripe.\nLet me know if you need more."

    assert_equal ['Alice leads billing.', 'Billing runs on Stripe.'], Reply.lines(reply)
  end

  def test_every_kind_of_list_marker_is_removed
    reply = "-Alice leads billing.\n*   Bob leads support.\n• Carol leads sales.\n1. Dan leads design.\n2) Eve leads data.\n- 3. Fay leads ops."

    assert_equal ['Alice leads billing.', 'Bob leads support.', 'Carol leads sales.', 'Dan leads design.',
                  'Eve leads data.', 'Fay leads ops.'], Reply.lines(reply)
  end

  def test_a_number_that_belongs_to_the_fact_is_kept
    assert_equal ['3.5 million people live in Berlin.'], Reply.lines('- 3.5 million people live in Berlin.')
    assert_equal ['3.5 million people live in Berlin.'], Reply.lines('3.5 million people live in Berlin.')
  end

  def test_bold_text_and_rules_are_not_list_items
    assert_equal ['Alice leads billing.'], Reply.lines("**Propositions:**\n---\n- Alice leads billing.")
  end

  def test_a_reply_without_a_list_is_read_line_by_line
    assert_equal ['Alice leads billing.', 'Billing runs on Stripe.'],
                 Reply.lines("Alice leads billing.\n\n Billing runs on Stripe. \n")
  end

  def test_none_is_an_empty_reply
    ['NONE', ' none ', '- NONE', "- None.\n", "NONE\n\nThe text contains only a question about the weekend.", '', nil].each do |reply|
      assert_empty Reply.lines(reply), reply.inspect
    end
  end

  def test_none_among_facts_drops_only_itself
    assert_equal ['Alice leads billing.'], Reply.lines("- Alice leads billing.\n- NONE")
  end

  def test_dropped_lines_are_logged_at_debug
    log = StringIO.new
    HTM.stub(:logger, Logger.new(log)) { Reply.lines("Here they are:\n- Alice leads billing.") }

    assert_match(/DEBUG.*Not a list item, skipping: Here they are:/, log.string)
  end
end
