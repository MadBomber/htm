# frozen_string_literal: true

require "stringio"
require_relative "../test_helper"
require_relative "../../examples/00_common"

# The parts of ExampleModels the two setup scripts share
class ExampleModelsTest < Minitest::Test
  # A terminal that answers +reply+
  class Terminal < StringIO
    def tty? = true
  end

  CHOICES = { tag: [:lms, "a"], proposition: %w[lms a], entity: [:claude_code, "b"], robots: [:lms, nil] }.freeze

  def test_wanted_groups_the_roles_of_one_providers_models
    wanted = ExampleModels.wanted(CHOICES.keys, provider: "lms") { |role| CHOICES.fetch(role) }

    assert_equal({ "a" => %i[tag proposition] }, wanted)
  end

  def test_confirmed_with_assume_yes_does_not_ask
    assert_output("") { assert ExampleModels.confirmed?("Go?", assume_yes: true, input: nil) }
  end

  def test_confirmed_is_false_without_a_terminal
    assert_output("") { refute ExampleModels.confirmed?("Go?", input: StringIO.new("y\n")) }
  end

  def test_confirmed_reads_the_answer
    answers = ["y\n", "YES\n", "n\n", ""].map do |reply|
      result = nil
      capture_io { result = ExampleModels.confirmed?("Go?", input: Terminal.new(reply)) }
      result
    end

    assert_equal [true, true, false, false], answers
  end
end
