# frozen_string_literal: true

require_relative 'test_helper'

# Reading one reply that tags several texts (HTM::TagBatch)
class TagBatchTest < Minitest::Test
  BATCH = HTM::TagBatch

  # what the case shows => [the reply, the lists for two texts]
  ACCEPTED = {
    'one line per text' => ["[1] a:b, c:d\n[2] e:f", [%w[a:b c:d], %w[e:f]]],
    'lines in another order' => ["[2] e:f\n[1] a:b", [%w[a:b], %w[e:f]]],
    'a text without tags' => ["[1] NONE\n[2] e:f", [%w[NONE], %w[e:f]]],
    'remarks and a colon after the number' => ["Here are the tags:\n[1]: a:b\n\n[2]: e:f\nDone.", [%w[a:b], %w[e:f]]],
    'lists from a custom extractor' => [[%w[a:b], []], [%w[a:b], []]]
  }.freeze

  # what is wrong => the reply
  REFUSED = {
    'a text is missing' => "[1] a:b",
    'a text is extra' => "[1] a:b\n[2] c:d\n[3] e:f",
    'a number is repeated' => "[1] a:b\n[1] c:d",
    'the numbers start at zero' => "[0] a:b\n[1] c:d",
    'an answer is empty' => "[1]\na:b\n[2] c:d",
    'no line has a number' => "a:b\nc:d",
    'there is no reply' => nil,
    'a custom extractor returns too few lists' => [%w[a:b]],
    'a custom extractor returns one flat list' => %w[a:b c:d]
  }.freeze

  ACCEPTED.each do |shown, (reply, lists)|
    define_method(:"test_accepts_#{shown.tr(' ', '_')}") { assert_equal lists, BATCH.lists(reply, 2) }
  end

  REFUSED.each do |shown, reply|
    define_method(:"test_refuses_a_reply_when_#{shown.tr(' ', '_')}") do
      error = assert_raises(HTM::TagError) { BATCH.lists(reply, 2) }

      assert_includes error.message, 'each of 2 texts'
    end
  end

  def test_texts_are_numbered_on_one_line_each
    assert_equal "[1] First fact.\n[2] Second fact.", BATCH.numbered(["First\n fact.", ' Second fact. '])
  end
end
