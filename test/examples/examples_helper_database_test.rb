# frozen_string_literal: true

require_relative '../test_helper'
require 'open3'
require 'rbconfig'

# An example that cannot use its database says why: the real error, then
# the fix. Each case runs in its own process, because examples_helper
# switches HTM to the examples environment. None changes a database.
class ExamplesHelperDatabaseTest < Minitest::Test
  ROOT = File.expand_path('../..', __dir__)

  def test_a_missing_database_is_named
    output, status = run_helper('ExamplesHelper.require_database!', { 'HTM_SERVICE__NAME' => 'htm_nosuch' })

    refute_predicate status, :success?
    assert_match(/^Sequel::DatabaseConnectionError: .*database "htm_nosuch_examples" does not exist/, output)
    refute_includes output, 'terminated with exception'
    assert_includes output, 'asgard examples setup'
  end

  def test_the_error_of_a_missing_table_is_shown
    output, status = run_helper(<<~CODE)
      HTM::SequelConfig.define_singleton_method(:establish_connection!) do |**|
        raise Sequel::DatabaseError, 'relation "recall_logs" does not exist'
      end
      puts "ready: \#{ExamplesHelper.database_ready?}"
      ExamplesHelper.require_database!
    CODE

    refute_predicate status, :success?
    assert_includes output, 'ready: false'
    assert_includes output, 'Sequel::DatabaseError: relation "recall_logs" does not exist'
  end

  def test_a_usable_database_has_no_error
    output, status = run_helper(<<~CODE)
      HTM::SequelConfig.define_singleton_method(:establish_connection!) { |**| nil }
      HTM::SequelConfig.define_singleton_method(:connected?) { true }
      ExamplesHelper.require_database!
      p [ExamplesHelper.database_error, ExamplesHelper.database_ready?]
    CODE

    assert_predicate status, :success?, output
    assert_includes output, '[nil, true]'
  end

  def test_an_example_can_have_an_environment_of_its_own
    output, status = run_helper(<<~CODE, {}, before: "EXAMPLES_ENV = 'pubmed'")
      puts [ENV.fetch('HTM_ENV'), HTM.config.actual_database_name, HTM.config.expected_database_name].join(' ')
    CODE

    assert_predicate status, :success?, output
    assert_includes output, 'pubmed htm_pubmed htm_pubmed'
  end

  def test_an_existing_database_is_not_created_again
    output, status = run_helper(<<~CODE)
      ExamplesHelper.define_singleton_method(:database_names) { |_| ['htm_examples'] }
      ExamplesHelper.define_singleton_method(:system) { |*command| abort "ran \#{command}" }
      ExamplesHelper.create_database_if_missing!
    CODE

    assert_predicate status, :success?, output
  end

  private

  def run_helper(code, env = {}, before: '')
    clean = { 'HTM_DATABASE__URL' => nil, 'HTM_SERVICE__NAME' => nil, 'EXAMPLES_MODELS' => nil }
    Open3.capture2e(clean.merge(env), RbConfig.ruby, '-e', "#{before}\nrequire './examples/examples_helper'\n#{code}", chdir: ROOT)
  end
end
