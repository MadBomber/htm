# frozen_string_literal: true

class HTM
  module Admin
    # The `htm db ...` commands that are more than one HTM::Database call
    module DatabaseCommands
      DROP_PROMPT = "Are you sure you want to drop all tables? This cannot be undone! (yes/no): "

      module_function

      # Open a PG connection from an HTM database config
      #
      # @param config [Hash] HTM::SequelConfig.load_database_config
      # @param dbname [String] Database to connect to
      # @return [PG::Connection]
      #
      def pg_connect(config, dbname: config[:database])
        require 'pg'
        PG.connect(host: config[:host], port: config[:port], dbname:,
                   user: config[:username], password: config[:password])
      end

      # Create the configured database (with pgvector and pg_trgm) unless it exists
      #
      # @return [Symbol] :created or :exists
      # @raise [HTM::Admin::Error] when PostgreSQL refuses
      #
      def create(config = HTM::SequelConfig.load_database_config, out: $stdout)
        name = config[:database]
        out.puts "Creating database: #{name} (#{HTM.env})"
        unless create_database(config)
          out.puts "✓ Database already exists: #{name}"
          return :exists
        end

        out.puts "✓ Database created: #{name}"
        enable_extensions(config)
        out.puts "✓ Extensions enabled (pgvector, pg_trgm)"
        :created
      rescue PG::Error => e
        raise Admin::Error, "✗ Error: #{e.message}"
      end

      # Create the configured database unless the server already has it
      #
      # @param config [Hash] HTM::SequelConfig.load_database_config
      # @return [Boolean] true when created, false when it already existed
      #
      def create_database(config)
        name = config[:database]
        admin = pg_connect(config, dbname: 'postgres')
        return false if database_exists?(admin, name)

        admin.exec("CREATE DATABASE #{PG::Connection.quote_ident(name)}")
        true
      ensure
        admin&.close
      end

      # @return [Boolean] whether the server behind +conn+ has database +name+
      def database_exists?(conn, name)
        conn.exec_params("SELECT 1 FROM pg_database WHERE datname = $1", [name]).ntuples.positive?
      end

      # Enable the extensions HTM needs in the configured database
      def enable_extensions(config, extensions: %w[vector pg_trgm])
        conn = pg_connect(config)
        extensions.each { conn.exec("CREATE EXTENSION IF NOT EXISTS #{it}") }
      ensure
        conn&.close
      end

      # Connect to the configured database and report pgvector
      #
      # @return [true]
      # @raise [HTM::Admin::Error] when the connection fails
      #
      def verify(config = HTM::SequelConfig.load_database_config, out: $stdout)
        Admin.print_counts("Verifying HTM database connection (#{HTM.env})...", {
          'Host' => config[:host],
          'Port' => config[:port],
          'Database' => config[:database],
          'User' => config[:username]
        }, out:)

        conn = pg_connect(config)
        version = pgvector_version(conn)
        conn.close
        out.puts version ? "  ✓ pgvector version: #{version}" : "  ⚠ Warning: pgvector extension not found"
        out.puts "✓ Connection successful!"
        true
      rescue PG::Error => e
        raise Admin::Error, "✗ Connection failed: #{e.message}"
      end

      # @return [String, nil] the installed pgvector version, nil when absent
      def pgvector_version(conn)
        conn.exec("SELECT extversion FROM pg_extension WHERE extname='vector'").first&.fetch('extversion')
      end

      # @return [Array<String>] the psql command line for the configured database
      def console_command(config = HTM::SequelConfig.load_database_config)
        ["psql", "-h", config[:host].to_s, "-p", config[:port].to_s, "-U", config[:username].to_s, "-d", config[:database].to_s]
      end

      # Drop all HTM tables, asking first unless +confirm+
      #
      # @return [Symbol, nil] :dropped, nil when cancelled
      #
      def drop(confirm: nil) = Console.new(assume_yes: confirm).drop

      # Drop all HTM tables and set the schema up again, asking first unless +confirm+
      #
      # @return [Symbol, nil] :reset, nil when cancelled
      #
      def reset(confirm: nil) = Console.new(assume_yes: confirm).reset

      # Report what would be purged, ask, then purge (see Console#purge_all)
      def purge_all = Console.new.purge_all

      # Clear every embedding and regenerate them all, after confirmation (see Console#rebuild_embeddings)
      def rebuild_embeddings = Console.new.rebuild_embeddings

      # Delete every proposition node and extract them all again, after confirmation
      # (see Console#rebuild_propositions)
      def rebuild_propositions = Console.new.rebuild_propositions

      # Delete the edges GenerateRelationshipsJob wrote and compute them again
      # for every active node (see Console#rebuild_relationships)
      def rebuild_relationships = Console.new.rebuild_relationships

      # Row counts per HTM table, with a note for nodes
      #
      # @return [Array<Array(String, Integer, String)>] [table, count, note]
      #
      def table_counts
        nodes = HTM::Models::Node
        active = nodes.count
        [
          ['robots', HTM::Models::Robot.count, ''],
          ['nodes', active,
           "  (active: #{active}, deleted: #{nodes.deleted.count}, " \
           "with embeddings: #{nodes.exclude(embedding: nil).count})"],
          ['tags', HTM::Models::Tag.count, ''],
          ['nodes_tags', HTM::Models::NodeTag.count, ''],
          ['file_sources', HTM::Models::FileSource.count, ''],
          *entity_table_counts(EntityCommands.counts)
        ]
      end

      # @param counts [Hash] EntityCommands.counts
      # @return [Array<Array(String, Integer, String)>] [table, count, note] for the entity tables
      def entity_table_counts(counts)
        standing, merged = counts.values_at(:total, :merged)
        [
          ['entities', standing + merged, "  (standing: #{standing}, merged: #{merged})"],
          ['entity_aliases', counts[:aliases], ''],
          ['node_entities', counts[:mentions], '  (mentions on active nodes)']
        ]
      end

      # @return [Array<Array(String, Integer)>] robots with the most active nodes
      def top_robots(limit = 5)
        HTM::Models::RobotNode
          .join(:nodes, id: :node_id)
          .where(Sequel[:nodes][:deleted_at] => nil)
          .group_and_count(:robot_id)
          .all
          .map { [robot_label(it[:robot_id]), it[:count]] }
          .sort_by { -it.last }
          .first(limit)
      end

      # @return [String] the name of robot +id+, or "Unknown (id)" when it is gone
      def robot_label(id) = HTM::Models::Robot[id]&.name || "Unknown (#{id})"

      # @return [Array<Array(String, Integer)>] root tag names with the most tags under them
      def top_root_tags(limit = 5)
        root = Sequel.lit("split_part(name, ':', 1)")
        HTM.db[:tags]
           .select(Sequel.as(root, :root), Sequel.function(:count, Sequel.lit('*')).as(:cnt))
           .group(root)
           .order(Sequel.desc(:cnt))
           .limit(limit)
           .all
           .map { [it[:root], it[:cnt]] }
      end

      # Print record counts for every HTM table, top robots, top root tags and entities by type
      def stats(out: $stdout)
        Admin.connect!
        out.puts "\nHTM Database Statistics"
        out.puts "=" * 50
        print_table_counts(table_counts, out)
        out.puts "\nAdditional Statistics:"
        print_ranking("Top robots by node count:", top_robots, out)
        print_ranking("Top root tag categories:", top_root_tags, out)
        print_ranking("Entities by type:", EntityCommands.counts[:by_type].to_a, out)
        out.puts
      end

      def print_table_counts(rows, out)
        width = rows.map { it.first.length }.max
        rows.each { |name, count, note| out.puts "  #{count_line(name, count, width)}#{note}" }
        out.puts "-" * 50
        out.puts "  #{count_line('Total', rows.sum { it[1] }, width)}"
      end

      # @return [String] +label+ padded to +width+ and +count+ right-aligned in 8 columns
      def count_line(label, count, width, gap: 2) = "#{label.to_s.ljust(width)}#{' ' * gap}#{count.to_s.rjust(8)}"

      def print_ranking(title, rows, out)
        return if rows.empty?

        out.puts "  #{title}"
        rows.each { |name, count| out.puts "    #{name}: #{count}" }
      end

      # Proposition nodes (active or soft-deleted) with no derived_from link:
      # their source node was purged, which cascades away the link
      #
      # @return [Sequel::Dataset]
      #
      def orphaned_propositions
        linked = HTM::Models::NodeLink.of_kind(:derived_from).where(from_node_id: Sequel[:nodes][:id]).select(1)
        HTM::Models::Node.with_deleted.propositions.exclude(linked.exists)
      end

      # @return [Sequel::Dataset] rows of +model+ (node_tags, robot_nodes) pointing to missing nodes
      def orphaned_links(model)
        rows = model.with_deleted
        ids = rows.left_join(:nodes, id: :node_id).where(Sequel[:nodes][:id] => nil).select_map(Sequel[model.table_name][:id])
        rows.where(id: ids)
      end

      # @return [Sequel::Dataset] robots with no memory nodes
      def orphaned_robots
        linked = HTM::Models::RobotNode.where(Sequel[:robot_nodes][:robot_id] => Sequel[:robots][:id]).select(1)
        HTM::Models::Robot.where(Sequel.~(Sequel.exists(linked)))
      end

      # What purge_all would delete
      #
      # @return [Hash{Symbol => Integer}]
      #
      def purge_counts
        {
          deleted_nodes: HTM::Models::Node.deleted.count,
          deleted_node_tags: HTM::Models::NodeTag.deleted.count,
          deleted_robot_nodes: HTM::Models::RobotNode.deleted.count,
          orphaned_propositions: orphaned_propositions.count,
          orphaned_node_tags: orphaned_links(HTM::Models::NodeTag).count,
          orphaned_robot_nodes: orphaned_links(HTM::Models::RobotNode).count,
          orphaned_robots: orphaned_robots.count
        }
      end

      # Permanently delete soft-deleted and orphaned records, children first
      #
      # @return [Hash{Symbol => Integer}] rows deleted per kind
      #
      def purge!
        purged = {}
        # Orphaned propositions first: deleting them orphans their join rows
        purged[:orphaned_propositions] = orphaned_propositions.delete
        purged[:orphaned_node_tags]    = orphaned_links(HTM::Models::NodeTag).delete
        purged[:deleted_node_tags]     = HTM::Models::NodeTag.deleted.delete
        purged[:orphaned_robot_nodes]  = orphaned_links(HTM::Models::RobotNode).delete
        purged[:deleted_robot_nodes]   = HTM::Models::RobotNode.deleted.delete
        purged[:deleted_nodes]         = HTM::Models::Node.deleted.delete
        purged[:orphaned_robots]       = orphaned_robots.delete
        purged
      end

      # Labels, purge_counts keys and notes of the soft-deleted rows purge_all reports
      SOFT_DELETED_ROWS = [
        ['nodes', :deleted_nodes, ''],
        ['node_tags', :deleted_node_tags, ''],
        ['robot_nodes', :deleted_robot_nodes, '']
      ].freeze

      # Labels, purge_counts keys and notes of the orphaned rows purge_all reports
      ORPHANED_ROWS = [
        ['propositions', :orphaned_propositions, '  (source node no longer exists)'],
        ['node_tags', :orphaned_node_tags, '  (pointing to missing nodes)'],
        ['robot_nodes', :orphaned_robot_nodes, '  (pointing to missing nodes)'],
        ['robots', :orphaned_robots, '  (no associated memory nodes)']
      ].freeze

      def print_purge_counts(counts, out)
        out.puts "\nSoft-deleted records by table:"
        print_purge_rows(SOFT_DELETED_ROWS, counts, out)
        out.puts "\nOrphaned records:"
        print_purge_rows(ORPHANED_ROWS, counts, out)
        out.puts "  #{'-' * 40}"
        out.puts "  #{count_line('Total', counts.values.sum, 20, gap: 1)}"
      end

      # Print one line per [label, key, note] of +specs+ with its count from +counts+
      def print_purge_rows(specs, counts, out)
        specs.each { |label, key, note| out.puts "  #{count_line(label, counts[key], 20, gap: 1)}#{note}" }
      end

      def print_purged(purged, out)
        out.puts "\nPurge complete!"
        purged.each { |kind, count| out.puts "  #{"#{kind.to_s.tr('_', ' ').capitalize} purged:".ljust(30)} #{count}" }
        out.puts "  #{'-' * 40}"
        out.puts "  #{'Total records purged:'.ljust(30)} #{purged.values.sum}"
      end

      # Extract propositions for every node of +sources+ under a progress bar
      #
      # @return [Hash] { ok:, failed:, created: }
      #
      def extract_all_propositions(sources, robot, out)
        created = 0
        counts = Admin.each_with_progress(sources, 'Extracting', out:) do |node, bar|
          created += Admin.extract_propositions!(node, robot, warn: bar.method(:log))
        end
        counts.merge(created:)
      end

      # The `htm db ...` commands that ask before they destroy anything
      #
      # @example
      #   HTM::Admin::DatabaseCommands::Console.new(input: StringIO.new("yes\n")).purge_all
      #
      class Console < Admin::Console
        LONG_RUNNING = "This operation may take a long time depending on your LLM provider."

        # Drop all HTM tables, asking first
        #
        # @return [Symbol, nil] :dropped, nil when cancelled
        #
        def drop
          return cancelled unless confirmed?(DROP_PROMPT)

          HTM::Database.drop
          :dropped
        end

        # Drop all HTM tables and set the schema up again, asking first
        #
        # @return [Symbol, nil] :reset, nil when cancelled
        #
        def reset
          return cancelled unless confirmed?(DROP_PROMPT)

          HTM::Database.drop
          HTM::Database.setup(dump_schema: true)
          :reset
        end

        # Report what would be purged, ask, then purge
        #
        # @return [Hash, nil] rows deleted per kind, nil when nothing was purged
        #
        def purge_all
          Admin.connect!
          heading("HTM Purge All Soft-Deleted Records", 60)
          counts = DatabaseCommands.purge_counts
          DatabaseCommands.print_purge_counts(counts, out)
          return say("\nNo records to purge.") if counts.values.sum.zero?

          out.puts "\nWARNING: This permanently deletes records and cannot be undone!"
          return cancelled unless confirmed?("Type 'yes' to continue with hard delete: ")

          purge
        end

        # Clear every embedding and regenerate them all, after confirmation,
        # then rebuild the relationship edges the new embeddings give
        #
        # @return [Hash, nil] { ok:, failed: } or nil when aborted
        #
        def rebuild_embeddings
          Admin.connect!
          total = HTM::Models::Node.count
          embedded = HTM::Models::Node.exclude(embedding: nil)
          announce_embeddings_rebuild(total, embedded.count)
          return aborted unless proceed?

          out.puts "\nClearing existing embeddings..."
          out.puts "  Cleared #{embedded.update(embedding: nil)} embeddings"
          regenerate_embeddings(total, embedded).tap { rebuild_relationships }
        end

        # Delete every proposition node and extract them all again, after confirmation
        #
        # @return [Hash, nil] { ok:, failed:, created: } or nil when aborted
        #
        def rebuild_propositions
          Admin.connect!
          sources = HTM::Models::Node.non_propositions
          propositions = HTM::Models::Node.propositions
          source_count = sources.count
          existing = propositions.count
          announce_propositions_rebuild(source_count, existing)
          return aborted unless proceed?

          delete_propositions(propositions, existing)
          regenerate_propositions(sources, source_count, propositions)
        end

        # Delete the edges GenerateRelationshipsJob wrote and compute them
        # again for every active node. No LLM is called (the edges come from
        # the stored embeddings and entity mentions), so it does not ask first.
        #
        # @return [Hash] { ok:, failed: } nodes processed
        #
        def rebuild_relationships
          Admin.connect!
          job = HTM::Jobs::GenerateRelationshipsJob
          edges = HTM::Models::NodeRelationship.where(origin: job::ORIGINS)
          heading("HTM Relationships Rebuild")
          out.puts "Deleted #{edges.delete} edges"
          counts = each_with_progress(HTM::Models::Node.dataset, 'Relationships') { |node, _bar| job.relate(node.id) }
          print_counts("\nRebuild complete!", { 'Nodes processed' => counts[:ok], 'Errors' => counts[:failed], 'Edges' => edges.count })
          counts
        end

        private

        def purge
          out.puts "\nPurging records..."
          purged = DatabaseCommands.purge!
          DatabaseCommands.print_purged(purged, out)
          purged
        end

        def announce_embeddings_rebuild(total, with_embeddings)
          heading("HTM Embeddings Rebuild")
          print_counts("Current state:", {
            'Total active nodes' => total,
            'With embeddings' => with_embeddings,
            'Without embeddings' => total - with_embeddings
          })
          out.puts "\nThis will regenerate embeddings for ALL #{total} nodes."
          out.puts LONG_RUNNING
        end

        # @param embedded [Sequel::Dataset] the nodes with an embedding
        # @return [Hash] { ok:, failed: }
        def regenerate_embeddings(total, embedded)
          out.puts "\nGenerating embeddings for #{total} nodes..."
          counts = each_with_progress(HTM::Models::Node.dataset, 'Embedding') { |node, _bar| Admin.embed!(node) }
          print_counts("\nRebuild complete!", {
            'Nodes processed' => total,
            'Successful' => counts[:ok],
            'Errors' => counts[:failed],
            'Nodes with embeddings' => embedded.count
          })
          counts
        end

        def announce_propositions_rebuild(source_count, existing)
          heading("HTM Propositions Rebuild")
          print_counts("Current state:", {
            'Source nodes (non-propositions)' => source_count,
            'Existing proposition nodes' => existing
          })
          out.puts "\nThis will extract propositions from ALL #{source_count} source nodes."
          out.puts "Existing proposition nodes will be deleted and regenerated."
          out.puts LONG_RUNNING
        end

        def delete_propositions(propositions, existing)
          return unless existing.positive?

          out.puts "\nDeleting #{existing} existing proposition nodes..."
          out.puts "  Deleted #{propositions.delete} proposition nodes"
        end

        # @return [Hash] { ok:, failed:, created: }
        def regenerate_propositions(sources, source_count, propositions)
          out.puts "\nExtracting propositions from #{source_count} nodes..."
          counts = DatabaseCommands.extract_all_propositions(sources, Admin.proposition_robot('proposition_rebuilder'), out)
          print_counts("\nRebuild complete!", {
            'Source nodes processed' => counts[:ok],
            'Propositions created' => counts[:created],
            'Errors' => counts[:failed],
            'Total proposition nodes' => propositions.count
          })
          counts
        end
      end
    end
  end
end
