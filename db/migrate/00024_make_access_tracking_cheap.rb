# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Lets PostgreSQL record a recall without touching the indexes of nodes.
#
# Every recall updates access_count and last_accessed on each node it
# returns. While those columns are indexed, each update writes a new entry
# into every index of nodes. In the HNSW index the entries are copies of the
# node's vector, and enough copies between two vacuums cut other nodes off
# from the search. No query looks nodes up by either column alone.
#
# The fillfactor leaves room on each page for the new row version, which
# PostgreSQL needs to skip the indexes (a HOT update). It applies to pages
# written from now on; VACUUM FULL nodes (which locks the table) rewrites
# the existing ones.
class MakeAccessTrackingCheap < HTM::Migration
  def up
    drop_index :nodes, :last_accessed, name: :idx_nodes_last_accessed
    drop_index :nodes, :access_count, name: :idx_nodes_access_count
    run 'ALTER TABLE nodes SET (fillfactor = 85)'
  end

  def down
    run 'ALTER TABLE nodes RESET (fillfactor)'
    add_index :nodes, :access_count, name: :idx_nodes_access_count
    add_index :nodes, :last_accessed, name: :idx_nodes_last_accessed
  end
end
