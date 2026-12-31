# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'crew_fakes'

class CrewTest < Minitest::Test
  include Atlas::Crew

  PLAN    = CrewFakes::PLAN
  ANSWER  = "Cytarabine treats leukemia [11].\n\n- GATA1 variants cause it [12][999].\n- It cures 90 percent [11]."

  # Articles whose abstracts say what the facts taken from them say
  def data
    @data ||= begin
      memories = AtlasTestRows.rows[:memories]
      facts    = { 1 => 'Cytarabine treats leukemia. GATA1 variants cause leukemia.', 2 => 'Exercise improves strength.' }
      AtlasTestRows.dataset(memories: memories.map { |row| facts[row[:id]] ? row.merge(content: "#{row[:content]} #{facts[row[:id]]}") : row })
    end
  end

  # A skeptic that finds each claim in its first source, copies from it and says yes
  APPROVES = lambda do |message|
    id, text = message.match(/^Source (.+?): (.{8,40}?)(?=[ .])/).captures
    { text: "all of it | #{id} | \"#{text}\" | yes\nverdict | supported" }
  end

  def scripts(**changes)
    { planner: ->(_) { { tools: PLAN } }, librarian: ->(_) { { tools: { shelve: [{ ids: [11, 12], search_again: '' }] } } },
      cataloguer: ->(_) { { tools: { enough: [{ reason: 'All there' }] } } }, writer: ->(_) { { text: ANSWER } }, skeptic: APPROVES }.merge(changes)
  end

  def run_of(question = 'What treats leukemia?', model: CrewFakes::Model.new(**scripts), **)
    Run.new(question, data:, library: CrewFakes::Library.new(data), model:, **)
  end

  # What the page shows after a writer who writes +text+ and a skeptic who follows +skeptic+
  def page_of(text, skeptic = APPROVES) = run_of(model: CrewFakes::Model.new(**scripts(writer: ->(_) { { text: } }, skeptic:))).go.page

  def shown(page) = page[:answer][:blocks].flat_map { it[:claims] }

  def events_of(run) = [].tap { |list| run.follow { |name, payload| list << [name, payload] } }

  def answer(text, charts: [])
    pool = Pool.new
    pool.add([11, 12, 21, 1].map { Evidence.of(it, data) })
    Answer.new(text, pool:, charts:)
  end

  # ── citations ──
  def test_a_percentage_is_the_same_with_and_without_a_zero_after_the_point
    assert_equal %w[75 100 0.05 1093 10.2], Atlas::Crew::Text.numbers('75.0% of 100, p = 0.050, 1,093 and 10.20')
  end

  def test_a_citation_nobody_found_is_dropped_and_reported
    made = answer('Cytarabine treats leukemia [11][999].')

    assert_equal [999], made.dropped
    assert_equal 'Cytarabine treats leukemia [11].', made.claims.first.text
    assert_equal [11], made.cited_ids
  end

  def test_every_sentence_is_a_claim_with_its_own_citations
    made = answer("Cytarabine treats it [11]. GATA1 causes it [12, 11].\n\n- Exercise helps [21].")

    assert_equal [[11], [12, 11], [21]], made.claims.map(&:cites)
    assert_equal %w[p li], made.blocks.map(&:type)
  end

  def test_a_chart_is_cited_only_when_there_is_one
    made = answer('There are two [chart 1]. And three [chart 2].', charts: [1])

    assert_equal [[1], []], made.claims.map(&:charts)
    assert_equal ['chart 2'], made.dropped
  end

  def test_a_number_that_no_source_has_is_marked_whatever_the_skeptic_says
    made = answer('It cures 90 of them [11].').judge({ 1 => { verdict: 'supported' } })

    assert_equal 'partly', made.claims.first.verdict
    assert_match '90 is not in what it cites', made.claims.first.why
  end

  def test_the_year_of_a_source_and_the_number_in_a_name_are_no_strange_numbers
    made = answer('In 2024 trisomy 21 was studied with 4 others [11].')

    assert_equal ['4'], made.strange_numbers(made.claims.first)
  end

  def test_a_number_that_happens_to_be_in_a_chart_does_not_make_the_chart_a_source
    made = answer('It is in 4 articles [11].', charts: [1]).judge({ 1 => { verdict: 'supported' } }, 1 => 'cytarabine: 4 articles')

    assert_empty made.claims.first.charts
    assert_equal 'partly', made.claims.first.verdict
  end

  def test_numbers_may_be_written_out_in_a_source
    assert_equal %w[27 4 30], Text.spelled('Twenty-seven adults did four sets in thirty minutes.')
  end

  def test_an_answer_written_from_one_chart_only_cites_it_throughout
    pool = Pool.new
    made = Answer.new('Exercise leads. Leukemia follows [chart 1].', pool:, charts: [1], only: 1)

    assert_equal [[1], [1]], made.claims.map(&:charts)
    assert_equal 'Exercise leads [chart 1].', made.claims.first.text
  end

  def test_unsupported_claims_go_and_what_nobody_checked_is_counted
    made = answer('Cytarabine treats it [11]. Exercise cures it [21]. GATA1 too [12].').judge({ 1 => { verdict: 'supported' }, 2 => { verdict: 'unsupported', why: 'Strength only.' } })

    assert_equal ['Cytarabine treats it [11].', 'GATA1 too [12].'], made.claims.map(&:text)
    assert_equal ['Strength only.'], made.removed.map(&:why)
    assert_equal({ stated: 2, supported: 1, corrected: 0, partly: 0, unchecked: 1, removed: 1 }, made.counts)
  end

  def test_a_correction_may_not_bring_a_new_number
    judged = ->(text) { answer('Exercise cures everyone [21].').judge({ 1 => { verdict: 'corrected', why: 'Too strong.', text: } }).claims.first }

    assert_equal ['corrected', 'Exercise cures everyone [21].', [21]], judged['Exercise improves strength [21].'].then { [it.verdict, it.was, it.cites] }
    assert_equal ['partly', 'Exercise cures everyone [21].'], judged['Exercise improves strength by 40 percent [21].'].then { [it.verdict, it.text] }
  end

  def test_what_the_memory_lacks_is_no_answer
    ['**Answer:** The memories do not compare survival.', 'None of the available memories address this.', 'No memory reports it [11].', 'The memory does not answer this. It has more.'].each do |text|
      assert_predicate answer(text), :unknown?, text
      assert_equal Answer::UNKNOWN, answer(text).opening.text
    end
    refute_predicate answer('Memory improved with exercise [21].'), :unknown?
    assert_equal 'Cytarabine treats it [11].', answer('**Answer:** Cytarabine treats it [11].').opening.text
  end

  def test_each_citation_has_the_sentence_of_its_own_claim
    text = 'Trisomy and leukemia'
    pool = Pool.new.tap { it.add([Evidence.new(id: 1, kind: 'article', status: 'asserted', title: text, article_id: 1, text: "#{text}. Boys were taller. Girls ran faster.")]) }
    made = Answer.new('Boys were taller [1]. Girls ran faster [1].', pool:).judge({ 2 => { verdict: 'supported', quotes: { 1 => 'girls ran faster' } } })

    assert_equal ['Boys were taller.', 'Girls ran faster.'], made.to_h[:blocks].first[:claims].map { it[:quotes][1] }
  end

  def test_memories_of_one_article_share_a_number_on_the_page_and_in_a_copy
    made = answer('Exercise helps [21]. Cytarabine treats it [11][12].')

    assert_equal({ 21 => 1, 11 => 2, 12 => 2 }, made.to_h[:numbers])
    assert_includes made.markdown('What helps?'), 'Exercise helps [1]. **(not checked)** Cytarabine treats it [2].'
  end

  def test_the_weakest_status_of_its_sources_is_the_status_of_a_claim
    assert_equal %w[asserted extracted inferred], answer('One [1]. Two [1][11]. Three.').claims.map(&:status)
  end

  def test_markdown_says_what_is_not_certain
    made = answer("Cytarabine treats it [11][12].\n\n- Exercise cures it [21].\n- It is old [11].").judge({ 1 => { verdict: 'supported' }, 2 => { verdict: 'partly', why: 'Strength only.' } })
    text = made.markdown('What helps?')

    assert_includes text, "Cytarabine treats it [1].\n"
    assert_includes text, '- Exercise cures it [2]. **(only partly supported: Strength only)**'
    assert_includes text, '- It is old [1]. **(not checked)**'
    assert_includes text, '1 of 3 statements were checked against the sources and supported, 1 only in part, 1 not checked.'
    assert_includes text, "1. Trisomy and leukemia. Blood, 2024. https://pubmed.ncbi.nlm.nih.gov/1/\n2. Trisomy and exercise"
  end

  # ── what the skeptic wrote ──

  SOURCES = { 5 => 'Forty children with DS were randomly divided. Balance improved (P < 0.0001).', 'chart 1' => 'exercise rose from 15% to 25%' }.freeze

  def test_supported_stands_only_with_words_that_are_in_the_source
    assert_predicate Check.read(%(who | 5 | "Forty children with DS" | yes\nverdict | supported), SOURCES), :supported?
    assert_predicate Check.read(%(| Part | Source | Words | Yes/No |\n|---|---|---|---|\n| change | chart 1 | "rose from 15% … 25%" | yes |\n**verdict**: supported\nproblem | (none)), SOURCES), :supported?

    made_up = Check.read(%(who | 5 | "Forty adults with DS" | yes\nverdict | supported), SOURCES)
    refute_predicate made_up, :supported?
    assert made_up.loose
    refute_predicate Check.read('verdict | supported', SOURCES), :supported?
  end

  def test_one_part_that_is_not_there_is_enough_for_partly
    check = Check.read(%(balance | 5 | "Balance improved" | yes\nin adults | 5 | | no\nverdict | supported\nproblem | -\nfixed | N/A), SOURCES)

    assert_equal ['partly', 'Its sources do not say this: in adults.', nil, false], [check.verdict, check.why, check.fixed, check.loose]
    assert_nil Check.read('I am not sure.', SOURCES)
  end

  def test_the_line_about_the_question_is_no_part_of_the_claim
    check = Check.read(%(balance | 5 | "Balance improved" | yes\nAnswers the question about strength | 5 | | no\nverdict | supported), SOURCES)

    assert_equal ['supported', false], [check.verdict, check.answers]
  end

  def test_a_comparison_may_quote_two_charts
    charts = { 'chart 1' => '19 articles about leukemia', 'chart 2' => '35 articles about exercise' }

    assert_predicate Check.read(%(more on exercise | both | "35 articles about exercise" vs "19 articles about leukemia" | yes\nverdict | supported), charts), :supported?
    refute_predicate Check.read(%(more on exercise | chart 1, chart 2 | "36 articles about exercise" "19 articles about leukemia" | yes\nverdict | supported), charts), :supported?
  end

  def test_what_a_strict_reader_finds
    assert_nil Check.fault("- Given: fine\nverdict | fine")
    assert_equal({ why: 'It was a combination.', fixed: 'A plus B helped.' }, Check.fault("**verdict** | wrong\nproblem | It was a combination.\nfixed | A plus B helped."))
  end

  def test_an_opening_that_a_strict_reader_calls_wrong_is_put_right
    skeptic = ->(message) { message.match?(/^Sentence: /) ? { text: "verdict | wrong\nproblem | Only in part\nfixed | Cytarabine treats some leukemia" } : APPROVES[message] }

    assert_equal ['corrected', 'Cytarabine treats some leukemia [11].', 'Only in part'], shown(page_of('Cytarabine treats leukemia [11].', skeptic)).first.values_at(:verdict, :text, :why)
  end

  def test_placeholders_are_no_correction
    ['-', '—', 'N/A', 'None', '(no change needed)', 'none, it is fine', ''].each { |said| assert_nil Check.read("a | 5 | | no\nverdict | partly\nfixed | #{said}", SOURCES).fixed, said }
    assert_equal 'Balance improved in children', Check.read("a | 5 | | no\nverdict | partly\n**fixed:** ** Balance improved in children", SOURCES).fixed
  end

  # ── charts ──

  def test_ruby_counts_the_articles_of_a_chart
    chart = Chart.build(data, shows: 'articles_by_year', about: 'leukemia')

    assert_equal [1], chart.article_ids
    assert_includes chart.facts, '2024: 1'
    refute_includes chart.card, :facts
  end

  def test_a_chart_of_entities_has_the_articles_behind_each_bar
    chart = Chart.build(data, shows: 'entities', about: 'leukemia', type: 'chemical')
    rows  = JSON.parse(JSON.generate(chart.spec)).dig('data', 'values')

    assert_equal [['cytarabine', 1, [1]]], rows.map { it.values_at('name', 'articles', 'ids') }
  end

  def test_the_most_common_diseases_are_counted_in_all_articles
    assert_equal 2, Chart.build(data, shows: 'articles_by_year', about: 'diseases').article_ids.size
  end

  def test_a_long_list_says_what_it_leaves_out
    entities = (1..15).map { { id: it, name: "drug#{it.to_s.rjust(2, '0')}", entity_type: 'chemical', merged_into_id: nil } }
    many     = AtlasTestRows.dataset(entities:, aliases: [], mentions: entities.map { { node_id: 1, entity_id: it[:id] } })
    chart    = Chart.build(many, shows: 'entities', type: 'chemical')

    assert_includes chart.caption, 'The 12 in the most articles, of 15.'
    assert_includes chart.facts, 'the 12 of 15 drugs and chemicals'
    assert_includes chart.facts, 'The other 3 are in 1 or fewer each'
  end

  def test_ruby_says_how_something_changed
    articles = [2016, 2016, 2017, 2018, 2019, 2019].each_with_index.map { |year, i| AtlasTestRows.article(i + 1, i < 4 ? 'On leukemia' : 'On exercise', occurred_at: Time.new(year, 2, 2)) }
    facts    = Chart.build(AtlasTestRows.dataset(memories: articles, entities: [], aliases: [], mentions: [], tags: []), shows: 'articles_by_year', about: 'exercise').facts

    assert_includes facts, 'the share of articles about exercise rose, from 0% (0 of the 3 articles of 2016 to 2017) to 67% (2 of the 3 of 2018 to 2019)'
    assert_includes facts, 'Most in one year: 2, in 2019. Fewest: 0, in 2016, 2017 and 2018.'
  end

  def test_a_subject_is_not_made_narrower_than_the_question
    assert_equal 'leukemia', Text.as_asked('acute myeloid leukemia', 'Which drugs are studied in leukemia?')
    assert_equal 'acute myeloid leukemia', Text.as_asked('acute myeloid leukemia', 'Which drugs are studied in blood cancer?')
  end

  def test_only_what_is_on_the_menu_can_be_drawn
    assert_raises(ArgumentError) { Chart.build(data, shows: 'DROP TABLE nodes') }
    assert_raises(ArgumentError) { Chart.build(data, shows: 'entities', type: 'person') }
    assert_nil Chart.build(data, shows: 'entities', about: 'zebrafish', type: 'gene')
  end

  # ── a run ──

  def test_the_events_come_in_the_order_of_the_work
    run    = run_of.go
    events = events_of(run)
    names  = events.map(&:first)
    done   = events.select { |name, payload| name == :robot && payload[:state] != 'working' }.map { it.last[:robot] }

    assert_equal %i[start page], [names.first, names.last]
    assert_equal :planner, done.first
    assert_equal %i[writer skeptic], done.last(2)
    assert_operator names.index(:plan), :<, names.index(:evidence)
    assert_operator names.rindex(:evidence), :<, names.index(:delta)
    assert_operator names.rindex(:delta), :<, names.index(:answer)
    assert_equal [false, true], events.select { it.first == :answer }.map { it.last[:final] }
    assert_equal events.count { it.first == :tool }, events.count { it.first == :tool_result }
    assert_equal events[..-2].map { it.last[:at] }.sort, events[..-2].map { it.last[:at] }
  end

  def test_the_page_has_what_the_checks_found
    page = run_of.go.page

    assert_equal 'answered', page[:state]
    assert_equal [999], page[:answer][:dropped]
    assert_equal %w[supported supported partly], shown(page).map { it[:verdict] }
    refute_includes page[:answer], :confidence
    assert_equal [1], page[:answer][:article_ids]
    assert_equal 'skipped', page[:crew].find { it[:robot] == :analyst }[:state]
    assert(page[:evidence].first(2).all? { it[:cited] })
    JSON.generate(page)
  end

  def test_the_skeptic_gets_one_claim_at_a_time_and_the_question_with_the_opening
    model = CrewFakes::Model.new(**scripts(writer: ->(_) { { text: "Cytarabine treats leukemia [11].\n- GATA1 variants cause it [12]." } }))
    run_of(model:).go

    # the opening is read twice, the second time by the strict reader
    assert_equal [0, 1, 0], (model.asked[:skeptic].map { it.scan('opens the answer to this question').size })
  end

  def test_a_skeptic_who_says_nothing_leaves_the_claims_marked_as_not_checked
    page = page_of(ANSWER, ->(_) { { text: 'Looks fine to me.' } })

    assert_equal [nil, nil, nil], shown(page).map { it[:verdict] }
    assert_equal 3, page[:answer][:counts][:unchecked]
    assert_empty Kept.sound(page[:answer])
  end

  def test_an_opening_that_nothing_supports_is_replaced_by_the_truth
    denies = ->(message) { { text: message.start_with?('Question:') ? 'NONE' : "cure | 11 | | no\nverdict | unsupported\nproblem | Not said" } }
    page   = page_of('Trisomy 21 is cured by vitamin C.', denies)

    assert_equal ['unknown', [Answer::UNKNOWN]], [page[:state], shown(page).map { it[:text] }]
    assert_equal 1, page[:answer][:removed].size
  end

  def test_an_opening_without_a_source_is_held_against_all_and_gets_the_one_it_has
    page = page_of("Cytarabine treats leukemia.\n\n- GATA1 variants cause leukemia [12].\n- It treats it [11].", lambda do |message|
      claim = message[/^(?:Claim|Sentence): (.*)/, 1]
      source = claim.start_with?('GATA1') ? 'GATA1 variants cause leukemia' : 'Cytarabine treats leukemia'
      { text: %(all | #{source.start_with?('GATA1') ? 12 : 11} | "#{source}" | yes\nverdict | supported\nanswers | yes) }
    end)

    # 11 and 12 are facts of one article
    assert_equal ['corrected', 'Cytarabine treats leukemia [12].'], shown(page).first.values_at(:verdict, :text)
  end

  def test_an_opening_that_is_true_but_answers_something_else_goes
    aside = ->(message) { { text: message.start_with?('Question:') ? 'NONE' : "#{APPROVES[message][:text]}\nanswers | no" } }
    page  = page_of("Exercise improves strength [21].\n\n- Cytarabine treats leukemia [11].", aside)

    assert_equal 'unknown', page[:state]
    assert_equal [Answer::UNKNOWN, 'Cytarabine treats leukemia [11].'], shown(page).map { it[:text] }
    assert_match 'does not answer the question', page[:answer][:removed].first[:why]
  end

  def test_no_answer_does_not_stand_above_one
    skeptic = ->(message) { message.start_with?('Question:') ? { text: 'Cytarabine treats leukemia [11].' } : APPROVES[message] }
    page    = page_of("The memory does not answer this.\n\n- Low-dose cytarabine treats leukemia [11].", skeptic)

    assert_equal ['answered', 'Cytarabine treats leukemia [11].'], [page[:state], shown(page).first[:text]]
    assert_match 'The writer saw no answer', shown(page).first[:why]
  end

  def test_a_correction_is_checked_as_strictly_as_the_claim
    skeptic = lambda do |message|
      claim = message[/^(?:Claim|Sentence): (.*)/, 1]
      next { text: "strength | 21 | \"improves strength\" | yes\ncure | 21 | | no\nverdict | partly\nproblem | Too strong\nfixed | Exercise makes everyone young" } if claim.match?(/cures/)
      next { text: "young | 21 | | no\nverdict | unsupported" } if claim.match?(/young/)

      APPROVES[message]
    end
    page = page_of("Cytarabine treats leukemia [11].\n\n- Exercise cures strength [21].", skeptic)

    assert_equal ['partly', 'Exercise cures strength [21].', 'Too strong'], shown(page).last.values_at(:verdict, :text, :why)
  end

  def test_a_writer_who_thinks_aloud_writes_again
    said   = ["Let me write: Cytarabine treats leukemia [11].\n\nPick 5.\n\nCytarabine treats leukemia [11].", 'Cytarabine treats leukemia [11].']
    writer = ->(_) { { text: said.size > 1 ? said.shift : said.first } }

    assert_equal ['Cytarabine treats leukemia [11].'], shown(run_of(model: CrewFakes::Model.new(**scripts(writer:))).go.page).map { it[:text] }
  end

  def test_talk_is_taken_out_when_it_does_not_stop
    talk = "Wait, the format.\n\nIt helps [1].\n\nBullets:\n- Boys were taller [1].\n- That's 6 bullets; limit is 5.\n- Boys were taller [1]."

    assert Answer.rambling?(talk)
    assert_equal "It helps [1].\n- Boys were taller [1].", Answer.sober(talk)
    refute Answer.rambling?("Exercise helps [1].\n\n- First-line drugs were given [2].\n- Only 5 of 10 children answered the questions [3].")
  end

  def test_words_without_a_source_are_not_given_one_they_have_nothing_to_do_with
    refute Text.akin?('Format: first sentence, then bullets.', 'cytarabine treats leukemia')
    assert Text.akin?('Cytarabine is a treatment of leukemia.', 'cytarabine treats leukemia')
  end

  # A model took the fact from the article, and may have left out half of it
  def test_a_single_fact_is_held_against_its_whole_article
    fact = Evidence.of(11, data)

    assert_equal 'Cytarabine treats leukemia.', fact.text
    assert_includes fact.whole, 'GATA1 variants cause leukemia'
    refute_includes fact.card('x'), :whole
  end

  def test_that_trial_must_be_the_one_of_the_statement_before
    made = answer('Exercise helps [21]. In that trial, GATA1 was found [12]. The same study used cytarabine [11].')

    assert_equal ['In that trial', 'The same study'].first, made.astray(made.claims[1])
    assert_nil made.astray(made.claims[2]), 'both are of article 1'
    assert_nil made.astray(made.claims[0])
  end

  def test_a_statement_that_points_to_the_wrong_study_is_not_supported
    page = page_of("Cytarabine treats leukemia [11].\n\n- In that trial, exercise improves strength [21].")

    assert_equal 'partly', shown(page).last[:verdict]
    assert_match '“In that trial” would be the study of the statement before', shown(page).last[:why]
  end

  def test_no_answer_is_said_only_after_whole_articles_were_read
    said   = ['The memory does not answer this.', 'Cytarabine treats leukemia [1].']
    writer = ->(_) { { text: said.size > 1 ? said.shift : said.first } }
    model  = CrewFakes::Model.new(**scripts(writer:))
    page   = run_of(model:).go.page

    assert_equal 2, model.asked[:writer].size
    assert_includes model.asked[:writer].last, 'GATA1 variants cause leukemia'
    assert_equal ['answered', 'supported'], [page[:state], shown(page).first[:verdict]]
  end

  def test_when_whole_articles_do_not_help_the_first_draft_stands
    said  = ["The memory does not answer this.\n\nNo memory reports it. Cytarabine treats leukemia [11].", "The memory does not answer this.\n\nExercise improves strength [2]."]
    texts = shown(run_of(model: CrewFakes::Model.new(**scripts(writer: ->(_) { { text: said.shift } }))).go.page).map { it[:text] }

    assert_equal [Answer::UNKNOWN, 'Cytarabine treats leukemia [11].'], texts
  end

  def test_two_robots_who_draw_the_same_chart_share_it
    run    = run_of
    charts = Array.new(2) { run.draw { |number| Chart.build(data, shows: 'entities', about: 'leukemia', type: 'gene', number:) } }

    assert_equal [1, 1], charts.map(&:number)
    assert_equal 1, run.charts.size
  end

  def test_a_sentence_copied_from_its_source_needs_no_model
    model = CrewFakes::Model.new(**scripts(writer: ->(_) { { text: "Cytarabine treats leukemia [11].\n\n- GATA1 variants cause leukemia [12]." } }))
    page  = run_of(model:).go.page

    assert_equal 2, model.asked[:skeptic].size # both for the opening
    assert_equal %w[supported supported], shown(page).map { it[:verdict] }
  end

  def test_a_follow_up_that_the_planner_left_as_it_was_gets_the_earlier_question
    parent = run_of.go.page
    plan   = { plan: [{ question: 'Which of these are genes?', searches: ['genes'], names: ['leukemia'], chart: false }] }
    page   = run_of('Which of these are genes?', model: CrewFakes::Model.new(**scripts(planner: ->(_) { { tools: plan } })), parent:).go.page

    assert_equal 'Which of these are genes? (After: What treats leukemia?)', page[:asked]
    assert_equal ['genes leukemia'], page[:plan][:searches]
  end

  def test_an_error_of_the_skeptic_does_not_hide_the_answer
    page = page_of(ANSWER, ->(_) { raise Faraday::ConnectionFailed, 'refused' })

    assert_equal 'answered', page[:state]
    assert_match 'The skeptic could not finish', page[:message]
    assert_equal 3, page[:answer][:counts][:unchecked]
  end

  def test_an_earlier_answer_is_shown_beside_the_page_and_is_no_source
    library = CrewFakes::Library.new(data)
    library.define_singleton_method(:kept) { |_| [Earlier.new(id: 900, question: 'What helps?', text: 'Vitamin C.', page: 'p', memory_ids: [21, 777])] }
    model = CrewFakes::Model.new(**scripts(writer: ->(_) { { text: 'Vitamin C helps [900].' } }))
    page  = Run.new('What treats leukemia?', data:, library:, model:).go.page

    assert_equal [900], page[:earlier].map { it[:id] }
    refute_includes page[:evidence].map { it[:id] }, 900
    assert_includes page[:evidence].map { it[:id] }, 21
    assert_equal [900], page[:answer][:dropped]
  end

  def test_a_robot_that_calls_no_tool_does_not_stop_the_crew
    page = run_of(model: CrewFakes::Model.new(**scripts(planner: ->(_) { {} }, librarian: ->(_) { {} }))).go.page

    assert_equal ['What treats leukemia?'], page[:plan][:searches]
    assert_equal 'answered', page[:state]
  end

  def test_the_analyst_draws_when_the_plan_wants_a_chart
    plan   = { plan: [PLAN[:plan].first.merge(chart: true)] }
    model  = CrewFakes::Model.new(**scripts(writer: ->(_) { { text: 'There is 1 article.' } }, planner: ->(_) { { tools: plan } }, analyst: ->(_) { { tools: { draw_chart: [{ shows: 'articles_by_year', about: 'leukemia' }] } } }))
    events = events_of(run_of(model:).go)

    assert_equal 'Articles about leukemia by year', events.assoc(:chart).last[:title]
    assert_equal 1, events.last.last[:charts].size
    assert_equal '[chart 1]', shown(events.last.last).first[:text][/\[.*\]/]
    assert_equal [1], events.last.last[:answer][:article_ids]
  end

  def test_no_memory_is_said_and_is_no_answer
    page = run_of(model: CrewFakes::Model.new(**scripts(writer: ->(_) { { text: 'The memory does not answer this. Cytarabine treats leukemia [11].' } }))).go.page

    assert_equal 'unknown', page[:state]
    assert page[:answer][:unknown]
  end

  def test_a_follow_up_tells_the_planner_what_was_said
    parent = run_of.go.page
    model  = CrewFakes::Model.new(**scripts)
    run_of('Does it help children?', model:, parent:).go

    assert_includes model.asked[:planner].first, 'Earlier question: What treats leukemia?'
    assert_includes model.asked[:planner].first, 'Cytarabine treats leukemia'
  end

  def test_stop_reaches_the_robot_at_work_and_the_rest_never_begins
    model  = CrewFakes::Model.new(**scripts(writer: ->(_) { { text: 'Cytarabine ', wait: true } }))
    run    = run_of(model:)
    thread = Thread.new { run.go }
    run.follow { |name, _| run.stop! if name == :delta }

    assert thread.join(5)
    assert_equal 'stopped', run.page[:state]
    assert_empty model.asked[:skeptic]
    refute_empty run.page[:evidence]
    assert_nil run.stop!
  end

  # The model has not said a word, and does not notice that it was cancelled
  %i[planner librarian cataloguer writer skeptic].each do |member|
    define_method(:"test_stop_reaches_a_silent_#{member}") do
      model  = CrewFakes::Model.new(**scripts(member => ->(_) { { silent: true } }))
      run    = run_of(model:)
      thread = Thread.new { run.go }
      sleep 0.01 until model.asked[member].any?
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      run.stop!

      assert thread.join(2), "#{member} went on"
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1
      assert_equal 'stopped', run.page[:state]
      assert_equal 'stopped', run.page[:crew].find { it[:robot] == member }[:state]
    end
  end

  def test_whoever_follows_hears_a_beat_while_nothing_happens
    model  = CrewFakes::Model.new(**scripts(planner: ->(_) { { silent: true } }))
    run    = run_of(model:)
    thread = Thread.new { run.go }
    heard  = []
    run.follow(beat: 0.05) { |name, _| heard << name; run.stop! if heard.count(:beat) == 2 }

    assert thread.join(2)
    assert_equal :page, heard.last
  end

  def test_nothing_that_holds_the_dataset_shows_it
    run     = run_of.go
    library = CrewFakes::Library.new(data)
    [run, library, Tools::Enough.new(run), Writer.new(:writer, run, nil), Charting.new(data, '', nil, 1, 'analyst')].each { assert_operator it.inspect.size, :<, 80 }
  end

  def test_without_a_model_the_evidence_is_still_there
    page = run_of(model: CrewFakes::Model.new(gone: 'Start LM Studio.')).go.page

    assert_equal ['offline', 'Start LM Studio.', nil], page.values_at(:state, :message, :answer)
    refute_empty page[:evidence]
  end

  def test_a_model_that_dies_halfway_ends_the_run
    page = run_of(model: CrewFakes::Model.new(**scripts(writer: ->(_) { raise Faraday::ConnectionFailed, 'refused' }))).go.page

    assert_equal 'offline', page[:state]
    assert_match 'The model stopped answering', page[:message]
  end
end
