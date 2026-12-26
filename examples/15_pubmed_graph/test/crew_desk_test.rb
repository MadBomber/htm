# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../lib/atlas/app'
require_relative 'crew_fakes'
require 'tmpdir'

# What the page asks the server for: runs, pages, keeping, and the log
class CrewDeskTest < Minitest::Test
  include Rack::Test::Methods

  # Notes what it is asked to keep and forget
  class Shelf
    attr_reader :kept, :gone

    def initialize = (@kept, @gone = [], [])
    def keep(page) = @kept.push(page[:id]).size
    def let_go(id) = @gone << id
    def recall(_question) = []
  end

  def app = Atlas::App

  def setup
    @folder = Dir.mktmpdir
    @before = [Atlas::Crew.pages, Atlas::Crew.kept]
    Atlas::Crew.pages = Atlas::Crew::Pages.new(@folder)
    Atlas::Crew.kept  = @shelf = Shelf.new
  end

  def teardown
    Atlas::Crew.current&.stop!
    50.times { Atlas::Crew.current ? sleep(0.02) : break }
    Atlas::Crew.pages, Atlas::Crew.kept = @before
    Atlas::Crew.model = nil
    RobotLab::Audit::Hook.event_log = nil
    FileUtils.remove_entry(@folder)
  end

  def data = AtlasTestRows.dataset
  def silent = CrewFakes::Model.new(planner: ->(_) { { silent: true } })
  def send_json(path, body = {}) = post(path, JSON.generate(body), 'CONTENT_TYPE' => 'application/json')
  def answer = JSON.parse(last_response.body)

  def page(id = '20260101-120000-abcdef', verdict: 'supported', counts: { stated: 1 }, **more)
    claims = [{ text: 'It helps [1].', verdict:, cites: [1] }]
    Atlas::Crew.pages.save({ id:, question: 'Q', asked: 'Q', state: 'answered', at: '2026-01-01T12:00:00Z', answer: { blocks: [{ type: 'p', claims: }], article_ids: [1], counts: } }.compact.merge(more))
  end

  # ── one crew ──

  def test_one_question_at_a_time
    Atlas::Crew.model = silent
    run = Atlas::Crew.ask('What treats leukemia?', data:)

    assert_raises(Atlas::Crew::Busy) { Atlas::Crew.ask('Another?', data:) }
    run.follow { |name, payload| run.stop! if name == :robot && payload[:state] == 'working' }
    assert_nil Atlas::Crew.current
    assert_equal 'stopped', Atlas::Crew.pages.find(run.id)[:state]
  end

  def test_a_question_must_be_one
    assert_raises(Atlas::Crew::Refused) { Atlas::Crew.ask("  \n", data: nil) }
    assert_raises(Atlas::Crew::Refused) { Atlas::Crew.ask('a' * 501, data: nil) }
  end

  def test_the_crew_is_free_again_when_a_page_cannot_be_saved
    Atlas::Crew.model = CrewFakes::Model.new(gone: 'No model')
    Atlas::Crew.pages.define_singleton_method(:save) { |_| raise Errno::ENOSPC }
    Atlas::Crew.ask('What treats leukemia?', data:).follow { |_, _| nil }
    20.times { Atlas::Crew.current ? sleep(0.05) : break }

    assert_nil Atlas::Crew.current
  end

  # ── routes ──

  def test_stop_and_current
    get '/api/ask/current'
    assert_empty answer
    send_json '/api/ask/stop'
    refute answer['stopped']

    Atlas::Crew.model = silent
    run = Atlas::Crew.ask('What treats leukemia?', data:)
    get '/api/ask/current'
    assert_equal({ 'id' => run.id, 'question' => 'What treats leukemia?' }, answer)
    send_json '/api/ask', question: 'Another?'
    assert_equal 409, last_response.status
    assert_match 'still working', answer['error']
    send_json '/api/ask/stop'
    assert answer['stopped']
  end

  def test_what_cannot_be_asked_or_followed
    send_json '/api/ask', question: ' '
    assert_equal [400, 'Type a question first.'], [last_response.status, answer['error']]
    send_json '/api/ask/follow'
    assert_equal 404, last_response.status
  end

  def test_a_run_is_followed_to_its_end
    Atlas::Crew.model = silent
    run = Atlas::Crew.ask('What treats leukemia?', data:)
    Thread.new { sleep(0.1) && run.stop! }
    send_json '/api/ask/follow'

    assert_equal 'text/event-stream', last_response.media_type
    assert_equal %w[start robot page done], last_response.body.scan(/^event: (\w+)/).flatten.uniq
  end

  def test_pages_are_listed_opened_and_removed
    page
    get '/api/ask/pages'
    assert_equal [['20260101-120000-abcdef', 1]], answer.map { it.values_at('id', 'articles') }
    get '/api/ask/pages/20260101-120000-abcdef'
    assert_equal 'Q', answer['question']
    get '/api/ask/pages/Gemfile'
    assert_equal 404, last_response.status
    delete '/api/ask/pages/20260101-120000-abcdef'
    assert answer['removed']
    delete '/api/ask/pages/20260101-120000-abcdef'
    refute answer['removed']
    assert_empty @shelf.gone
  end

  def test_pages_are_found_by_an_id_and_by_nothing_else
    page

    assert_nil Atlas::Crew.pages.find('../../Gemfile')
    refute Atlas::Crew.pages.remove('../../Gemfile')
  end

  def test_what_an_older_page_calls_supported_is_not_checked
    page(counts: nil)
    found = Atlas::Crew.pages.find('20260101-120000-abcdef')

    assert_equal [1, 0, 1], found[:answer][:counts].values_at(:stated, :supported, :unchecked)
    assert_empty Atlas::Crew::Kept.sound(found[:answer])
  end

  def test_keep_and_let_go
    page
    send_json '/api/ask/pages/20260101-120000-abcdef/keep'
    assert_equal 1, answer['kept']
    send_json '/api/ask/pages/20260101-120000-abcdef/keep', keep: false
    assert_nil answer['kept']
    assert_equal [1], @shelf.gone
  end

  def test_only_what_held_up_can_be_kept
    page(verdict: 'partly')
    send_json '/api/ask/pages/20260101-120000-abcdef/keep'
    assert_equal 400, last_response.status
    page(state: 'stopped')
    send_json '/api/ask/pages/20260101-120000-abcdef/keep'
    assert_equal 400, last_response.status
    assert_empty @shelf.kept
  end

  def test_removing_a_kept_page_forgets_its_memory
    page(kept: 77)
    delete '/api/ask/pages/20260101-120000-abcdef'

    assert_equal [77], @shelf.gone
  end

  # ── the log ──

  # robot_lab-audit writes down what a step gives. A step that was stopped or
  # failed once gave everything it held, 3 GB of it.
  %i[planner librarian writer skeptic].each do |member|
    %i[silent broken].each do |way|
      define_method(:"test_the_log_stays_small_when_the_#{member}_is_#{way}") do
        script = way == :silent ? ->(_) { { silent: true } } : ->(_) { raise Faraday::ConnectionFailed, 'refused' }
        model  = CrewFakes::Model.new(planner: ->(_) { { tools: CrewFakes::PLAN } }, writer: ->(_) { { text: 'Cytarabine treats leukemia [11].' } }, member => script)
        log    = RobotLab::Audit::Hook.event_log = RobotLab::Audit::EventLog.new(db_path: File.join(@folder, 'audit.db'))
        run    = Atlas::Crew::Run.new('What treats leukemia?', data:, library: CrewFakes::Library.new(data), model:)
        thread = Thread.new { run.go }
        sleep 0.01 until model.asked[member].any?
        run.stop! if way == :silent

        assert thread.join(3)
        assert_equal 1, log.network_runs.size
        assert_operator log.network_runs.first[:result].size, :<, 200
        assert(log.events_for(log.network_runs.first[:run_id]).all? { it[:output].to_s.size < 5000 })
      end
    end
  end

  def test_runs_are_read_with_the_tokens_of_their_page
    log = RobotLab::Audit::EventLog.new(db_path: File.join(@folder, 'audit.db'))
    at  = { error_class: nil, error_message: nil, started_at: '2026-01-01T12:00:00Z', finished_at: '2026-01-01T12:00:01Z', duration_ms: 1000.4 }
    log.record_network_run(run_id: 'r', network_name: 'atlas_crew', input: '"What helps?"', result: nil, **at)
    log.record_event(run_id: 'r', event_type: 'robot_run', robot_name: 'writer', tool_name: nil, input: nil, output: nil, **at)
    log.record_event(run_id: 'r', event_type: 'tool_call', robot_name: 'librarian', tool_name: 'search_memory', input: '{"query":"x"}', output: "\"Found 2.\\nmore\"", **at)
    run = Atlas::Crew::RunLog.runs(log:, pages: [{ id: 'p', run_id: 'r', state: 'answered', crew: [{ robot: 'writer', tokens_in: 7, tokens_out: 3 }] }]).first

    assert_equal ['p', 'What helps?', 'answered', 1000], run.values_at(:page, :question, :state, :ms)
    assert_equal [['writer', 7, 3]], run[:robots].map { it.values_at(:name, :tokens_in, :tokens_out) }
    assert_equal [['search_memory', { 'query' => 'x' }, 'Found 2.']], run[:tools].map { it.values_at(:name, :arguments, :result) }
  end
end

# Keeping, with an HTM that only notes what it is told
class KeptTest < Minitest::Test
  # As robot_lab-durable's adapter, without a database
  class Durable
    attr_reader :htm, :told

    def initialize = @htm = self
    def remember(text, **given) = (@told = { text:, **given }) && 5
    def forget(_id) = raise(HTM::NotFoundError, 'gone')
  end

  # An HTM instance's private part that NoTags changes
  class Enriching
    def store(result) = enrich(result, tags: [], token_count: 1)

    private

    def enrich(_result, **) = raise('the model would make tags')
  end

  def kept(durable) = Atlas::Crew::Kept.new.tap { |kept| kept.define_singleton_method(:adapter) { |&block| block.call(durable) } }

  def claim(text, verdict, *cites) = { text:, verdict:, cites: }

  def test_only_supported_statements_are_kept_without_their_citations
    claims  = [claim('Yes, **it** helps [11][12].', 'supported', 11, 12), claim('It cures [12].', 'partly', 12), claim('Maybe [21].', nil, 21), claim('It is old [21].', 'corrected', 21)]
    durable = Durable.new
    answer  = { blocks: [{ type: 'p', claims: }], article_ids: [1, 2], counts: { stated: 4, supported: 1, corrected: 1, removed: 1 } }
    kept(durable).keep({ id: 'p', asked: 'Does it help?', answer: })

    assert_equal "Does it help?\n\nYes, it helps.\nIt is old.", durable.told[:text]
    assert_equal [:inferred, 0.4, [11, 12, 21]], [durable.told[:status], durable.told[:confidence], durable.told[:metadata]['memory_ids']]
    assert_includes durable.told[:metadata]['reasoning'], 'These 2 of its 5 statements were checked'
    assert durable.told[:metadata].dig('enrichment', 'tags')
  end

  def test_a_kept_answer_gets_an_embedding_and_no_tags
    jobs = []
    HTM::JobAdapter.stub(:enqueue, ->(job, **given) { jobs << [job, given] }) { Enriching.new.extend(Atlas::Crew::Kept::NoTags).store({ node_id: 5, is_new: true }) }

    assert_equal [[HTM::Jobs::GenerateEmbeddingJob, { node_id: 5 }]], jobs
  end

  def test_letting_go_of_what_is_gone_is_no_error
    assert_nil kept(Durable.new).let_go(5)
  end
end
