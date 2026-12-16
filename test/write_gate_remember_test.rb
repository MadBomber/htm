# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'
require_relative 'write_gate_test_support'
require 'logger'
require 'stringio'
require 'tmpdir'

# The write gate on the ways into memory: HTM#remember, RememberWorkflow
# and file loading
class WriteGateRememberTest < Minitest::Test
  include EntityTestSupport
  include WriteGateTestSupport

  def setup
    super
    @htm = HTM.new(robot_name: "WriteGate #{@marker}")
  end

  def teardown
    HTM::Models::FileSource.where(Sequel.like(:file_path, "%#{@marker}%")).each do |source|
      HTM.db[:nodes].where(source_id: source.id).delete
      source.destroy
    end
    super
  end

  # ---- off ----

  def test_off_stores_everything_without_examining_it
    HTM::WriteGate.stub(:assess, ->(*, **) { flunk 'assessed with the gate off' }) do
      node = stored(@htm.remember(marked(RUBY_TRACE)))

      assert_equal marked(RUBY_TRACE).strip, node.content
      refute node.metadata.to_h.key?('write_gate')
    end
  end

  # ---- warn ----

  def test_warn_stores_logs_and_stamps
    with_write_gate(mode: :warn) do
      node = nil
      log = captured_log { node = stored(@htm.remember(marked(RUBY_TRACE), metadata: { source: 'robot' })) }

      stamp = node.metadata['write_gate']
      assert_equal ['looks like a stack trace'], stamp['reasons']
      assert_empty stamp['secrets']
      assert_operator stamp['score'], :>=, 0.7
      assert_match(/\A\d{4}-\d\d-\d\dT/, stamp['at'])
      assert_equal 'robot', node.metadata['source']
      assert_match(/WriteGate: Content was flagged.*stored anyway/, log)
    end
  end

  def test_warn_leaves_ordinary_content_unstamped
    with_write_gate(mode: :warn) do
      node = stored(@htm.remember(marked(PROSE)))

      refute node.metadata.to_h.key?('write_gate')
    end
  end

  # ---- strict ----

  def test_strict_rejects_noise_with_the_reasons_and_stores_nothing
    with_write_gate(mode: :strict) do
      error = assert_raises(HTM::RejectedError) { @htm.remember(marked(BUNDLE_OUTPUT)) }

      assert_equal ['looks like terminal or package-manager output'], error.reasons
      assert_equal 0, marked_nodes.count
    end
  end

  def test_strict_stores_what_is_worth_keeping
    with_write_gate(mode: :strict) do
      id = @htm.remember(marked('We decided to pin nokogiri to 1.16 because 1.17 breaks the ARM build'))

      assert_equal 1, marked_nodes.where(id:).count
    end
  end

  def test_strict_rejects_a_secret_before_any_provider_or_job
    calls = []
    with_write_gate(mode: :strict) do
      counting_providers(calls)
      HTM::JobAdapter.stub(:enqueue, ->(job, **) { calls << job }) do
        error = assert_raises(HTM::RejectedError) { @htm.remember(marked(secret_content('aws_access_key'))) }

        assert_equal ['aws_access_key'], error.secrets
      end
    end

    assert_empty calls
    assert_equal 0, marked_nodes.count
  end

  def test_the_providers_are_called_for_content_that_passes
    calls = []
    with_write_gate(mode: :strict) do
      counting_providers(calls)
      @htm.remember(marked(PROSE))
    end

    assert_includes calls, :embedding
    assert_includes calls, :tags
  end

  def test_gate_none_and_gate_secrets_narrow_what_is_examined
    with_write_gate(mode: :strict) do
      assert_kind_of Integer, @htm.remember(marked(RUBY_TRACE), gate: :secrets)
      assert_kind_of Integer, @htm.remember(marked(secret_content('jwt')), gate: :none)
      assert_raises(HTM::RejectedError) { @htm.remember(marked(secret_content('npm_token')), gate: :secrets) }
    end
  end

  def test_ignore_patterns_are_rejected_in_strict
    with_write_gate(mode: :strict, ignore_patterns: ['\Aheartbeat\b']) do
      error = assert_raises(HTM::RejectedError) { @htm.remember("heartbeat #{@marker}") }

      assert_equal ['matches one of write_gate.ignore_patterns'], error.reasons
    end
  end

  # ---- the secret itself is never repeated ----

  def test_strict_never_puts_the_secret_in_the_error
    with_write_gate(mode: :strict) do
      FAKE_SECRET_TEXT.each do |label, secret|
        error = assert_raises(HTM::RejectedError, label) { @htm.remember(marked(secret_content(label))) }

        said = [error.message, error.full_message, error.reasons, error.secrets, error.score].join(' ')
        refute_includes said, secret, label
        assert_includes said, label
      end
    end
  end

  def test_warn_never_puts_the_secret_in_the_log_or_the_metadata
    with_write_gate(mode: :warn) do
      FAKE_SECRET_TEXT.each do |label, secret|
        node = nil
        log = captured_log { node = stored(@htm.remember(marked(secret_content(label)))) }

        refute_includes log, secret, label
        assert_includes log, label
        refute_includes node.metadata.to_h.to_s, secret, label
        assert_equal [label], node.metadata['write_gate']['secrets']
      end
    end
  end

  # ---- RememberWorkflow ----

  def test_the_workflow_rejects_before_any_step_runs
    with_write_gate(mode: :strict) do
      workflow = HTM::Workflows::RememberWorkflow.new(@htm)

      assert_raises(HTM::RejectedError) { workflow.call(content: marked(secret_content('github_token'))) }
      assert_equal 0, marked_nodes.count
    end
  end

  def test_the_workflow_stamps_in_warn
    with_write_gate(mode: :warn) do
      id = nil
      captured_log { id = HTM::Workflows::RememberWorkflow.new(@htm).call(content: marked(RUBY_TRACE)) }

      assert_equal ['looks like a stack trace'], stored(id).metadata['write_gate']['reasons']
    end
  end

  # ---- file loading ----

  def test_a_file_is_never_noise
    with_write_gate(mode: :strict) do
      result = load_markdown("# Incident #{@marker}\n\nThe trace we saw:\n\n#{RUBY_TRACE}")

      assert_operator result[:chunks_created], :>=, 1
    end
  end

  def test_strict_refuses_a_file_with_a_secret_before_storing_a_chunk
    with_write_gate(mode: :strict) do
      error = assert_raises(HTM::RejectedError) do
        load_markdown("# Setup #{@marker}\n\nFirst paragraph.\n\n#{secret_content('connection_string_password')}\n")
      end

      assert_match(/\AFile .*notes\.md was flagged by the write gate: contains a secret \(connection_string_password\)/,
                   error.message)
      refute_includes error.message, FAKE_SECRET_TEXT['connection_string_password']
      assert_equal 0, marked_nodes.count
      assert_equal 0, HTM::Models::FileSource.where(Sequel.like(:file_path, "%#{@marker}%")).count
    end
  end

  def test_warn_loads_a_file_with_a_secret_and_stamps_the_chunk
    with_write_gate(mode: :warn) do
      captured_log { load_markdown("# Setup #{@marker}\n\n#{secret_content('slack_token')}\n") }

      stamps = marked_nodes.all.filter_map { it[:metadata].to_h['write_gate'] }
      assert_equal([['slack_token']], stamps.map { it['secrets'] })
    end
  end

  def test_check_files_off_loads_a_file_with_a_secret
    with_write_gate(mode: :strict, check_files: false) do
      result = load_markdown("# Examples #{@marker}\n\n#{secret_content('stripe_secret_key')}\n")

      assert_operator result[:chunks_created], :>=, 1
    end
  end

  def test_the_gate_off_never_screens_a_file
    HTM::WriteGate.stub(:assess, ->(*, **) { flunk 'assessed with the gate off' }) do
      result = load_markdown("# Setup #{@marker}\n\n#{secret_content('slack_token')}\n")

      assert_operator result[:chunks_created], :>=, 1
    end
  end

  private

  # Content carrying this test's marker (in prose, so it changes no score)
  def marked(text) = "#{text}\nNote #{@marker}."

  def marked_nodes = HTM.db[:nodes].where(Sequel.like(:content, "%#{@marker}%"))

  def stored(id) = HTM::Models::Node[id]

  # Replace every provider with one that records being called
  def counting_providers(calls)
    HTM.configure do |config|
      config.embedding_generator = ->(_text) { (calls << :embedding) && Array.new(768, 0.1) }
      config.tag_extractor = ->(_text, _ontology) { (calls << :tags) && [] }
      config.proposition_extractor = ->(_text) { (calls << :propositions) && [] }
      config.entity_extractor = ->(_text, _known) { (calls << :entities) && [] }
      config.proposition.enabled = true
      config.entity.enabled = true
    end
  end

  def load_markdown(text)
    Dir.mktmpdir("htm_gate_#{@marker}") do |dir|
      path = File.join(dir, 'notes.md')
      File.write(path, text)
      @htm.load_file(path)
    end
  end
end
