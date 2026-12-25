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

  # what the case shows => [the reply, the lines kept]
  READINGS = {
    "only list items count when there are any" => [
      "Here are the propositions:\n- Alice leads billing.\n  - Billing runs on Stripe.\nLet me know if you need more.",
      ["Alice leads billing.", "Billing runs on Stripe."]
    ],
    "every kind of list marker is removed" => [
      "-Alice leads.\n*   Bob leads.\n• Carol leads.\n1. Dan leads.\n2) Eve leads.\n- 3. Fay leads.",
      ["Alice leads.", "Bob leads.", "Carol leads.", "Dan leads.", "Eve leads.", "Fay leads."]
    ],
    "a number is part of the fact in a list" => ["- 3.5 million people live here.", ["3.5 million people live here."]],
    "a number is part of the fact outside a list" => ["3.5 million people live here.", ["3.5 million people live here."]],
    "bold text and rules are not list items" => ["**Propositions:**\n---\n- Alice leads.", ["Alice leads."]],
    "a reply without a list is read line by line" => ["Alice leads.\n\n Bob leads. \n", ["Alice leads.", "Bob leads."]],
    "NONE among facts drops only itself" => ["- Alice leads.\n- NONE", ["Alice leads."]],
    "NONE is an empty reply" => ["NONE", []],
    "NONE may be in lowercase" => [" none ", []],
    "NONE may be a list item" => ["- None.\n", []],
    "remarks after NONE are not propositions" => ["NONE\n\nThe text contains only a question about the weekend.", []],
    "an empty reply has no lines" => ["", []],
    "a missing reply has no lines" => [nil, []]
  }.freeze

  READINGS.each do |shown, (reply, kept)|
    define_method(:"test_#{shown.downcase.tr(" ", "_")}") { assert_equal kept, Reply.lines(reply) }
  end

  def test_dropped_lines_are_logged_at_debug
    log = StringIO.new
    HTM.stub(:logger, Logger.new(log)) { Reply.lines("Here they are:\n- Alice leads billing.") }

    assert_match(/DEBUG.*Not a list item, skipping: Here they are:/, log.string)
    assert_equal 1, log.string.lines.size
  end
end
