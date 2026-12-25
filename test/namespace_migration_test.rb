# frozen_string_literal: true

require 'test_helper'
require 'securerandom'
require_relative '../db/migrate/00023_add_namespace_and_session'

# Migration 00023, run back and forth in a transaction that is rolled back
class NamespaceMigrationTest < Minitest::Test
  TABLES = AddNamespaceAndSession::TABLES

  def setup
    skip_without_database
    @migration = AddNamespaceAndSession.new(HTM.db)
  end

  def test_rows_written_before_are_in_the_default_namespace
    path = "/tmp/before-#{SecureRandom.hex(4)}.md"
    undone do
      TABLES.each { HTM.db[it].exclude(namespace: 'default').delete }
      before = shape
      @migration.down

      assert_empty(TABLES.select { columns(it).include?('namespace') })
      HTM.db[:file_sources].insert(file_path: path)
      @migration.up

      assert_equal 'default', HTM.db[:file_sources].where(file_path: path).get(:namespace)
      assert_equal before, shape
    end
  end

  def test_going_back_is_refused_while_another_namespace_holds_rows
    undone do
      HTM.db[:tags].insert(name: "t#{SecureRandom.hex(4)}", namespace: 'acme')
      error = assert_raises(RuntimeError) { @migration.down }

      assert_match(/tags.* hold rows outside the namespace 'default'/, error.message)
      assert_includes columns(:tags), 'namespace'
    end
  end

  private

  def undone(&) = HTM.db.transaction(rollback: :always, savepoint: true, &)

  def columns(table)
    HTM.db[Sequel[:information_schema][:columns]].where(table_schema: 'public', table_name: table.to_s).select_map(:column_name)
  end

  # Every column and index of the tables
  def shape
    indexes = HTM.db[:pg_indexes].where(schemaname: 'public', tablename: TABLES.map(&:to_s)).select_order_map(:indexdef)
    [TABLES.to_h { [it, columns(it).sort] }, indexes]
  end
end
