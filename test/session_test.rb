# frozen_string_literal: true

require 'namespace_test_support'

# Sessions: a loose grouping of the memories of one conversation
class SessionTest < Minitest::Test
  include NamespaceTestSupport

  def test_an_instance_puts_what_it_remembers_in_its_session
    assert_equal 'talk-1', @acme.htm.session
    assert_equal 'talk-1', @acme.own.session_id
    assert_nil session_of(@acme.htm.remember('PostgreSQL without a session', session: nil))
    assert_equal '42', session_of(@acme.htm.remember('PostgreSQL in another session', session: 42))
    assert_nil HTM.new(robot_name: 'shared-name', namespace: @acme.name).session
  end

  def test_repeated_content_keeps_its_first_session
    @acme.htm.remember(@acme.own.content, session: 'talk-2')

    assert_equal 'talk-1', session_of(@acme.own.id)

    id = @acme.htm.remember('PostgreSQL first without', session: nil)
    @acme.htm.remember('PostgreSQL first without', session: 'talk-3')

    assert_equal 'talk-3', session_of(id)
  end

  def test_session_nodes_in_the_order_remembered
    later = @acme.htm.remember('On 2 May 2020 we moved to PostgreSQL')

    assert_equal([@acme.common.id, @acme.own.id, later], @acme.htm.session_nodes('talk-1').map(&:id))
    assert_empty @acme.htm.session_nodes('no such session')
    assert_raises(HTM::ValidationError) { @acme.htm.session_nodes(' ') }
    assert_raises(HTM::ValidationError) { @acme.htm.session_nodes(nil) }
  end

  def test_recall_is_limited_to_a_session_only_when_told_to
    other = @acme.htm.remember('PostgreSQL of the second talk', session: 'talk-2')
    third = @acme.htm.remember('PostgreSQL of the third talk', session: 'talk-3')

    %i[fulltext vector hybrid].each do |strategy|
      assert_equal [other], found(strategy:, session: 'talk-2'), strategy
      assert_equal [other, third], found(strategy:, session: %w[talk-2 talk-3]), strategy
      assert_includes found(strategy:), other, strategy
    end
    assert_empty found(session: 'none')
    assert_equal [other], found(strategy: :vector, session: 'talk-2', with_relevance: true)
  end

  # A question mark or quote in a value is data, not a placeholder
  def test_a_session_and_metadata_may_hold_any_character
    odd = "what? it's :here"
    id  = @acme.htm.remember('PostgreSQL with an odd session', session: odd, metadata: { 'q' => 'why? :no' })

    %i[fulltext vector hybrid].product([false, true]).each do |strategy, with_relevance|
      assert_equal [id], found(strategy:, with_relevance:, session: odd), strategy
      assert_equal [id], found(strategy:, with_relevance:, metadata: { 'q' => 'why? :no' }), strategy
    end
  end

  def test_invalid_sessions_are_refused
    ['', ' ', 'x' * 256].each do |value|
      assert_raises(HTM::ValidationError) { @acme.htm.remember('x', session: value) }
      assert_raises(HTM::ValidationError) { @acme.htm.recall('x', session: value) }
      assert_raises(HTM::ValidationError) { HTM.new(namespace: @acme.name, session: value) }
    end
    assert_raises(HTM::ValidationError) { @acme.htm.recall('x', session: []) }
    assert_raises(HTM::ValidationError) { @acme.htm.recall('x', session: [nil]) }
  end

  def test_a_proposition_is_in_the_session_of_its_source_but_not_among_its_nodes
    fact = in_acme { HTM::Models::Node.create_proposition('PostgreSQL is what Globex runs', source: @acme.own, robot_id: @acme.htm.robot_id) }

    assert_equal 'talk-1', session_of(fact.id)
    refute_includes @acme.htm.session_nodes('talk-1').map(&:id), fact.id
    assert_includes found(session: 'talk-1'), fact.id
  end

  private

  def session_of(id) = HTM.db[:nodes].where(id:).get(:session_id)

  def found(**) = @acme.htm.recall(TOPIC, raw: true, limit: 50, **).map { it['id'] }.sort
end
