# frozen_string_literal: true

require 'test_helper'

# HTM::Namespace itself: names, scopes and where the current one comes from
class NamespaceTest < Minitest::Test
  Namespace = HTM::Namespace

  def teardown = reset_htm_configuration

  def test_names
    %w[default customer-42 acme/eu user@example.com ünïcode a.b_c+d 7].each { assert_equal it, Namespace.name!(it) }
    assert_equal 'acme', Namespace.name!(:acme)
    ['', ' ', 'a b', "a'b", 'why?', 'a:b', '-a', :all, 'ALL', 'x' * 256, nil].each do |name|
      assert_raises(HTM::ValidationError, name.inspect) { Namespace.name!(name) }
    end
  end

  def test_reads
    assert_nil Namespace.reads!(nil)
    assert_equal :all, Namespace.reads!(:all)
    assert_equal ['acme'], Namespace.reads!('acme')
    assert_equal %w[acme shared], Namespace.reads!(['acme', :shared, 'acme'])
    assert_raises(HTM::ValidationError) { Namespace.reads!([]) }
    assert_raises(HTM::ValidationError) { Namespace.reads!('all') }
    assert_raises(HTM::ValidationError) { Namespace.reads!(['acme', :all]) }
  end

  def test_the_configured_namespace_is_the_current_one
    assert_equal 'default', Namespace.home

    HTM.config.namespace = 'acme'

    assert_equal 'acme', Namespace.home
    assert_equal "namespace = 'acme'", Namespace.sql
  end

  def test_an_invalid_configured_namespace_is_refused
    HTM.config.namespace = 'not a name'

    assert_raises(HTM::ValidationError) { HTM.config.validate_settings! }
    assert_raises(HTM::ValidationError) { Namespace.home }
  end

  def test_with_restores_the_namespace_also_after_an_error
    assert_equal(%w[beta acme], HTM.with_namespace('acme') { [HTM.with_namespace('beta') { Namespace.home }, Namespace.home] })
    assert_raises(RuntimeError) { HTM.with_namespace('acme') { raise 'stop' } }
    assert_equal 'default', Namespace.home
    assert_raises(HTM::ValidationError) { HTM.with_namespace(:all) { flunk } }
  end

  def test_threads_and_fibers_started_inside_keep_the_namespace
    HTM.with_namespace('acme') do
      assert_equal 'acme', Thread.new { Namespace.home }.value
      assert_equal 'acme', Fiber.new { Namespace.home }.resume
      assert_equal 'acme', Enumerator.new { |out| out << Namespace.home }.next
      Fiber.new { Fiber[Namespace::STORAGE] = nil }.resume

      assert_equal 'acme', Namespace.home
    end
  end

  def test_reading_widens_and_with_narrows
    HTM.with_namespace('acme') do
      Namespace.reading(%w[acme shared]) do
        assert_predicate Namespace.current, :wide?
        assert_equal 'acme', Namespace.home
        assert_equal "n.namespace IN ('acme', 'shared')", Namespace.sql('n')
        Namespace.within('acme') { assert_predicate Namespace.current, :wide? }
        Namespace.with('acme') { refute_predicate Namespace.current, :wide? }
        Namespace.within('beta') { assert_equal "namespace = 'beta'", Namespace.sql }
      end
      Namespace.reading(nil) { refute_predicate Namespace.current, :wide? }
      Namespace.reading(:all) { assert_equal 'TRUE', Namespace.sql('n') }
    end
  end

  def test_scope_includes
    assert Namespace::Scope.new(home: 'a').include?('a')
    refute Namespace::Scope.new(home: 'a').include?('b')
    assert Namespace::Scope.new(home: 'a', reads: :all).include?('b')
  end

  def test_expand_replaces_every_marker
    assert_equal "SELECT 1 FROM nodes n JOIN tags t ON n.namespace = 'default' AND t.namespace = 'default'",
                 Namespace.expand('SELECT 1 FROM nodes n JOIN tags t ON IN_NAMESPACE(n) AND IN_NAMESPACE(t)')
  end

  def test_a_marker_in_an_argument_is_text
    skip_without_database

    assert_equal "IN_NAMESPACE(n)' OR 1=1", Namespace.fetch('SELECT ? AS said', "IN_NAMESPACE(n)' OR 1=1").get(:said)
  end

  def test_a_statement_sent_without_fetch_fails
    skip_without_database

    assert_raises(Sequel::DatabaseError) { HTM.db.fetch('SELECT id FROM nodes n WHERE IN_NAMESPACE(n)').all }
  end

  # A method added to HTM later is covered without anyone thinking of it
  def test_every_public_method_of_htm_is_bound
    { HTM => %i[robot_id robot_name working_memory long_term_memory namespace session], HTM::LongTermMemory => [:namespace] }.each do |target, attributes|
      bound = Namespace::Bound::REPLACED[target].keys

      assert_empty target.public_instance_methods - Object.public_instance_methods - attributes - bound
    end
  end

  # A definition further down in the class would take the wrapper's place
  def test_no_wrapped_method_was_defined_again
    assert_includes Namespace::Bound::REPLACED.keys, HTM::RobotGroup
    Namespace::Bound::REPLACED.each do |target, methods|
      methods.each do |name, pair|
        method = target.instance_method(name)
        method = method.super_method until method.nil? || method.owner == target

        assert_equal pair.replacement, method, "#{target}##{name}"
      end
    end
  end

  def test_the_node_scope_groups_ids_by_namespace
    skip_without_database

    assert_empty HTM::Jobs::NodeScope.of([0])
  end
end
