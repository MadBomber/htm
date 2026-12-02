# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# HTM::DatabaseDocs's database-free parts; the pgdd run itself needs a live
# database and Graphviz, and is exercised by `asgard doc db`.
class DatabaseDocsTest < Minitest::Test
  CONFIG = { host: "localhost", port: 5432, dbname: "htm_test", user: "me", password: nil, sslmode: "prefer" }.freeze

  def test_active_record_config_maps_pg_keys
    expected = { adapter: "postgresql", host: "localhost", port: 5432, database: "htm_test",
                 username: "me", sslmode: "prefer" }

    assert_equal expected, HTM::DatabaseDocs.active_record_config(CONFIG)
  end

  def test_requires_a_config
    assert_raises(ArgumentError) { HTM::DatabaseDocs.new(nil) }
  end

  def test_stale_files_spares_new_and_hand_written_pages
    Dir.mktmpdir do |dir|
      %w[public.nodes.md public.nodes.svg schema.json nodes.md naming-convention.md notes.txt].each do |name|
        File.write(File.join(dir, name), "")
      end

      stale = HTM::DatabaseDocs.stale_files(dir, %w[nodes.md]).map { File.basename(it) }

      assert_equal %w[public.nodes.md public.nodes.svg schema.json], stale.sort
    end
  end
end
