# frozen_string_literal: true

require_relative 'test_helper'
require 'date'

# The proposition prompt and its placeholders (HTM::Config::Builder)
class PropositionPromptTest < Minitest::Test
  Builder = HTM::Config::Builder
  PLACEHOLDERS = %w[text preceding_context observed_on speaker existing].freeze

  def setup
    @config = HTM::Config.new
  end

  # Builder.observed_on

  def test_observed_on_shows_a_date_with_its_weekday
    assert_equal '2026-12-15 (Tuesday)', Builder.observed_on(Time.utc(2026, 12, 15, 9, 30))
    assert_equal '2026-12-15 (Tuesday)', Builder.observed_on(Date.new(2026, 12, 15))
  end

  def test_observed_on_shows_a_string_as_given_and_nothing_for_nil
    assert_equal 'mid December 2026', Builder.observed_on(' mid December 2026 ')
    assert_equal '', Builder.observed_on(nil)
  end

  # Builder.bullet_lines

  def test_bullet_lines_lists_each_item_on_its_line
    assert_equal "- First fact.\n- Second fact.", Builder.bullet_lines(['First fact.', ' ', nil, ' Second fact. '])
  end

  def test_bullet_lines_is_empty_without_items
    assert_equal '', Builder.bullet_lines(nil)
    assert_equal '', Builder.bullet_lines([])
  end

  # Builder.proposition_prompt_values

  def test_prompt_values_show_what_the_context_gives
    values = Builder.proposition_prompt_values(
      preceding_context: " Alice leads billing.\n", observed_on: Date.new(2026, 12, 15), speaker: 'user',
      existing: ['Billing runs on Stripe.']
    )

    assert_equal({ preceding_context: 'Alice leads billing.', observed_on: '2026-12-15 (Tuesday)', speaker: 'user',
                   existing: '- Billing runs on Stripe.' }, values)
  end

  def test_prompt_values_say_so_when_a_value_is_missing
    blanks = { preceding_context: '(none)', observed_on: '(unknown)', speaker: '(unknown)', existing: '(none)' }

    assert_equal blanks, Builder.proposition_prompt_values({})
    assert_equal blanks, Builder.proposition_prompt_values(nil)
    assert_equal blanks, Builder.proposition_prompt_values(preceding_context: ' ', observed_on: nil, speaker: '', existing: [])
  end

  def test_prompt_values_accept_string_keys
    assert_equal 'assistant', Builder.proposition_prompt_values('speaker' => 'assistant')[:speaker]
  end

  # the default template

  def test_default_template_has_every_placeholder
    template = @config.proposition.user_prompt_template

    PLACEHOLDERS.each { assert_includes template, "%{#{it}}" }
  end

  def test_default_template_states_the_new_rules
    template = @config.proposition.user_prompt_template

    ['[speaker: NAME]', 'Keep a change as ONE proposition', 'One date per proposition',
     'Extract what a document says', 'extract nothing from it', 'absolute dates'].each { assert_includes template, it }
  end

  def test_both_default_prompts_ask_for_none_when_there_are_no_facts
    assert_includes @config.build_proposition_system_prompt, "output exactly NONE"
    assert_includes @config.proposition.user_prompt_template, "return exactly NONE"
  end

  def test_proposition_limits_have_conservative_defaults
    assert_equal 1000, @config.proposition_context_limit
    assert_equal 0, @config.proposition_existing_limit
  end

  def test_proposition_limits_are_read_from_the_environment
    saved = %w[HTM_PROPOSITION__CONTEXT_LIMIT HTM_PROPOSITION__EXISTING_LIMIT].to_h { [it, ENV.fetch(it, nil)] }
    ENV['HTM_PROPOSITION__CONTEXT_LIMIT'] = '250'
    ENV['HTM_PROPOSITION__EXISTING_LIMIT'] = '4'
    config = HTM::Config.new

    assert_equal [250, 4], [config.proposition_context_limit, config.proposition_existing_limit]
  ensure
    saved.each { |name, value| value ? ENV[name] = value : ENV.delete(name) }
  end

  # build_proposition_extraction_prompt

  def test_prompt_fills_every_placeholder
    prompt = @config.build_proposition_extraction_prompt(
      'We did that yesterday, it broke the export.',
      preceding_context: 'Assistant: You could move the invoices to the new API.',
      observed_on: Date.new(2026, 12, 15), speaker: 'user', existing: ['The billing runs on Stripe.']
    )

    assert_includes prompt, 'TEXT: We did that yesterday, it broke the export.'
    assert_includes prompt, 'OBSERVED ON: 2026-12-15 (Tuesday)'
    assert_includes prompt, 'SPEAKER: user'
    assert_includes prompt, "PRECEDING CONTEXT (for resolving references only):\nAssistant: You could move the invoices"
    assert_includes prompt, "EXISTING PROPOSITIONS (already stored):\n- The billing runs on Stripe."
    refute_match(/%\{/, prompt)
  end

  def test_prompt_without_context_says_nothing_is_known
    prompt = @config.build_proposition_extraction_prompt('Billing runs on Stripe.')

    assert_includes prompt, 'OBSERVED ON: (unknown)'
    assert_includes prompt, "PRECEDING CONTEXT (for resolving references only):\n(none)"
    assert_includes prompt, "EXISTING PROPOSITIONS (already stored):\n(none)"
  end

  # The prompt templates are written with %{name} placeholders
  # rubocop:disable Style/FormatStringToken
  def test_a_custom_prompt_with_only_text_keeps_working
    @config.proposition.user_prompt_template = 'Facts please: %{text}'

    prompt = @config.build_proposition_extraction_prompt(
      'Billing runs on Stripe.', preceding_context: 'ignored', observed_on: Date.new(2026, 12, 15), existing: ['ignored']
    )

    assert_equal 'Facts please: Billing runs on Stripe.', prompt
  end

  def test_a_custom_prompt_may_use_some_placeholders
    @config.proposition.user_prompt_template = 'On %{observed_on}: %{text}'

    assert_equal 'On 2026-12-15 (Tuesday): Deployed.',
                 @config.build_proposition_extraction_prompt('Deployed.', observed_on: Date.new(2026, 12, 15))
  end

  def test_text_and_context_with_percent_signs_are_left_alone
    prompt = @config.build_proposition_extraction_prompt('CPU at 95% and %{text}', preceding_context: '100%s sure')

    assert_includes prompt, 'TEXT: CPU at 95% and %{text}'
    assert_includes prompt, '100%s sure'
  end

  # rubocop:enable Style/FormatStringToken

  # the default extractor

  def test_default_extractor_puts_the_context_in_the_prompt
    asked = []
    extractor = @config.build_default_proposition_extractor

    with_chat(asked, "- [speaker: user] The user moved the invoices on December 14, 2026.\n") do
      reply = extractor.call('We did that yesterday.', { observed_on: Date.new(2026, 12, 15), speaker: 'user' })

      assert_equal ['[speaker: user] The user moved the invoices on December 14, 2026.'], reply
    end
    assert_includes asked.first, 'OBSERVED ON: 2026-12-15 (Tuesday)'
    assert_includes asked.first, 'TEXT: We did that yesterday.'
  end

  def test_default_extractor_works_without_a_context
    asked = []

    with_chat(asked, '') { assert_empty @config.build_default_proposition_extractor.call('Billing runs on Stripe.') }
    assert_includes asked.first, 'OBSERVED ON: (unknown)'
  end

  def test_default_extractor_drops_the_remarks_around_the_list
    reply = "Here are the facts:\n- Billing runs on Stripe.\nLet me know if you need more."

    with_chat([], reply) do
      assert_equal ["Billing runs on Stripe."], @config.build_default_proposition_extractor.call("Billing runs on Stripe.")
    end
  end

  def test_default_extractor_reads_none_as_no_propositions
    with_chat([], "NONE") { assert_empty @config.build_default_proposition_extractor.call("Hi! How are you?") }
  end

  private

  # Runs the block with RubyLLM's chat replaced by one that records each
  # prompt in +asked+ and answers +reply+
  def with_chat(asked, reply, &)
    chat = Object.new
    chat.define_singleton_method(:chat) { |*, **| self }
    chat.define_singleton_method(:with_instructions) { |*| self }
    chat.define_singleton_method(:ask) { |prompt| asked << prompt and reply }

    HTM::Config.load_ruby_llm!
    RubyLLM.stub(:context, ->(*) { chat }, &)
  end
end
