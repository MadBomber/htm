# frozen_string_literal: true

class HTM
  module Admin
    # The `asgard db ...` commands that are more than one HTM::Database call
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

        admin = pg_connect(config, dbname: 'postgres')
        begin
          if database_exists?(admin, name)
            out.puts "✓ Database already exists: #{name}"
            return :exists
          end

          admin.exec("CREATE DATABASE #{PG::Connection.quote_ident(name)}")
          out.puts "✓ Database created: #{name}"
        ensure
          admin.close
        end

        enable_extensions(config)
        out.puts "✓ Extensions enabled (pgvector, pg_trgm)"
        :created
      rescue PG::Error => e
        raise Admin::Error, "✗ Error: #{e.message}"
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
        out.puts "Verifying HTM database connection (#{HTM.env})..."
        out.puts "  Host: #{config[:host]}"
        out.puts "  Port: #{config[:port]}"
        out.puts "  Database: #{config[:database]}"
        out.puts "  User: #{config[:username]}"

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
      def drop(confirm: false, input: $stdin, out: $stdout)
        return cancelled(out) unless confirm || Admin.confirmed?(DROP_PROMPT, input:, out:)

        HTM::Database.drop
        :dropped
      end

      # Drop all HTM tables and set the schema up again, asking first unless +confirm+
      #
      # @return [Symbol, nil] :reset, nil when cancelled
      #
      def reset(confirm: false, input: $stdin, out: $stdout)
        return cancelled(out) unless confirm || Admin.confirmed?(DROP_PROMPT, input:, out:)

        HTM::Database.drop
        HTM::Database.setup(dump_schema: true)
        :reset
      end

      # Report a cancelled command
      #
      # @return [nil]
      #
      def cancelled(out)
        out.puts "Cancelled."
        nil
      end

      # Row counts per HTM table, with a note for nodes
      #
      # @return [Array<Array(String, Integer, String)>] [table, count, note]
      #
      def table_counts
        nodes = HTM::Models::Node
        [
          ['robots', HTM::Models::Robot.count, ''],
          ['nodes', nodes.count,
           "  (active: #{nodes.count}, deleted: #{nodes.deleted.count}, " \
           "with embeddings: #{nodes.exclude(embedding: nil).count})"],
          ['tags', HTM::Models::Tag.count, ''],
          ['nodes_tags', HTM::Models::NodeTag.count, ''],
          ['file_sources', HTM::Models::FileSource.count, '']
        ]
      end

      # @return [Array<Array(String, Integer)>] robots with the most active nodes
      def top_robots(limit = 5)
        HTM::Models::RobotNode
          .join(:nodes, id: :node_id)
          .where(Sequel[:nodes][:deleted_at] => nil)
          .group_and_count(:robot_id)
          .all
          .map { [HTM::Models::Robot[it[:robot_id]]&.name || "Unknown (#{it[:robot_id]})", it[:count]] }
          .sort_by { -it.last }
          .first(limit)
      end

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

      # Print record counts for every HTM table, top robots and top root tags
      def stats(out: $stdout)
        Admin.connect!
        out.puts "\nHTM Database Statistics"
        out.puts "=" * 50
        print_table_counts(table_counts, out)
        out.puts "\nAdditional Statistics:"
        print_ranking("Top robots by node count:", top_robots, out)
        print_ranking("Top root tag categories:", top_root_tags, out)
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

      # Proposition source ids whose source node no longer exists, not even soft-deleted
      #
      # @return [Array<Integer>]
      #
      def missing_proposition_source_ids
        ids = HTM::Models::Node
              .where(Sequel.lit("metadata->>'is_proposition' = ?", 'true'))
              .exclude(Sequel.lit("metadata->>'source_node_id' IS NULL"))
              .select_map(Sequel.lit("(metadata->>'source_node_id')::integer"))
              .uniq
        ids - HTM::Models::Node.with_deleted.where(id: ids).select_map(:id)
      end

      # @return [Sequel::Dataset] proposition nodes whose source is in +source_ids+
      def propositions_from(source_ids)
        HTM::Models::Node
          .where(Sequel.lit("metadata->>'is_proposition' = ?", 'true'))
          .where(Sequel.lit("(metadata->>'source_node_id')::integer") => source_ids)
      end

      # @return [Sequel::Dataset] rows of +model+ (node_tags, robot_nodes) pointing to missing nodes
      def orphaned_links(model)
        table = model.table_name
        ids = model.with_deleted.left_join(:nodes, id: :node_id).where(Sequel[:nodes][:id] => nil).select_map(Sequel[table][:id])
        model.with_deleted.where(id: ids)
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
      def purge_counts(missing_source_ids = missing_proposition_source_ids)
        {
          deleted_nodes: HTM::Models::Node.deleted.count,
          deleted_node_tags: HTM::Models::NodeTag.deleted.count,
          deleted_robot_nodes: HTM::Models::RobotNode.deleted.count,
          orphaned_propositions: missing_source_ids.empty? ? 0 : propositions_from(missing_source_ids).count,
          orphaned_node_tags: orphaned_links(HTM::Models::NodeTag).count,
          orphaned_robot_nodes: orphaned_links(HTM::Models::RobotNode).count,
          orphaned_robots: orphaned_robots.count
        }
      end

      # Permanently delete soft-deleted and orphaned records, children first
      #
      # @return [Hash{Symbol => Integer}] rows deleted per kind
      #
      def purge!(missing_source_ids = missing_proposition_source_ids)
        purged = {}
        # Orphaned propositions first: deleting them orphans their join rows
        purged[:orphaned_propositions] = missing_source_ids.empty? ? 0 : propositions_from(missing_source_ids).delete
        purged[:orphaned_node_tags]    = orphaned_links(HTM::Models::NodeTag).delete
        purged[:deleted_node_tags]     = HTM::Models::NodeTag.deleted.delete
        purged[:orphaned_robot_nodes]  = orphaned_links(HTM::Models::RobotNode).delete
        purged[:deleted_robot_nodes]   = HTM::Models::RobotNode.deleted.delete
        purged[:deleted_nodes]         = HTM::Models::Node.deleted.delete
        purged[:orphaned_robots]       = orphaned_robots.delete
        purged
      end

      # Report what would be purged, ask, then purge
      #
      # @return [Hash, nil] rows deleted per kind, nil when nothing was purged
      #
      def purge_all(input: $stdin, out: $stdout)
        Admin.connect!
        out.puts "\nHTM Purge All Soft-Deleted Records"
        out.puts "=" * 60

        missing = missing_proposition_source_ids
        counts = purge_counts(missing)
        print_purge_counts(counts, out)

        if counts.values.sum.zero?
          out.puts "\nNo records to purge."
          return
        end

        out.puts "\nWARNING: This permanently deletes records and cannot be undone!"
        unless Admin.confirmed?("Type 'yes' to continue with hard delete: ", input:, out:)
          cancelled(out)
          return
        end

        out.puts "\nPurging records..."
        purged = purge!(missing)
        print_purged(purged, out)
        purged
      end

      def print_purge_counts(counts, out)
        out.puts "\nSoft-deleted records by table:"
        out.puts "  #{count_line('nodes', counts[:deleted_nodes], 20, gap: 1)}"
        out.puts "  #{count_line('node_tags', counts[:deleted_node_tags], 20, gap: 1)}"
        out.puts "  #{count_line('robot_nodes', counts[:deleted_robot_nodes], 20, gap: 1)}"
        out.puts "\nOrphaned records:"
        out.puts "  #{count_line('propositions', counts[:orphaned_propositions], 20, gap: 1)}  (source node no longer exists)"
        out.puts "  #{count_line('node_tags', counts[:orphaned_node_tags], 20, gap: 1)}  (pointing to missing nodes)"
        out.puts "  #{count_line('robot_nodes', counts[:orphaned_robot_nodes], 20, gap: 1)}  (pointing to missing nodes)"
        out.puts "  #{count_line('robots', counts[:orphaned_robots], 20, gap: 1)}  (no associated memory nodes)"
        out.puts "  #{'-' * 40}"
        out.puts "  #{count_line('Total', counts.values.sum, 20, gap: 1)}"
      end

      def print_purged(purged, out)
        out.puts "\nPurge complete!"
        purged.each { |kind, count| out.puts "  #{"#{kind.to_s.tr('_', ' ').capitalize} purged:".ljust(30)} #{count}" }
        out.puts "  #{'-' * 40}"
        out.puts "  #{'Total records purged:'.ljust(30)} #{purged.values.sum}"
      end

      # Clear every embedding and regenerate them all, after confirmation
      #
      # @return [Hash, nil] { ok:, failed: } or nil when aborted
      #
      def rebuild_embeddings(input: $stdin, out: $stdout)
        Admin.connect!
        nodes = HTM::Models::Node
        total = nodes.count
        with_embeddings = nodes.exclude(embedding: nil).count

        out.puts "\nHTM Embeddings Rebuild"
        out.puts "=" * 50
        out.puts "Current state:"
        out.puts "  Total active nodes: #{total}"
        out.puts "  With embeddings: #{with_embeddings}"
        out.puts "  Without embeddings: #{total - with_embeddings}"
        out.puts "\nThis will regenerate embeddings for ALL #{total} nodes."
        out.puts "This operation may take a long time depending on your LLM provider."
        return aborted(out) unless Admin.confirmed?("\nType 'yes' to confirm: ", input:, out:)

        out.puts "\nClearing existing embeddings..."
        out.puts "  Cleared #{nodes.exclude(embedding: nil).update(embedding: nil)} embeddings"
        out.puts "\nGenerating embeddings for #{total} nodes..."
        counts = Admin.each_with_progress(nodes.dataset, 'Embedding', out:) { |node, _bar| Admin.embed!(node) }

        out.puts "\nRebuild complete!"
        out.puts "  Nodes processed: #{total}"
        out.puts "  Successful: #{counts[:ok]}"
        out.puts "  Errors: #{counts[:failed]}"
        out.puts "  Nodes with embeddings: #{nodes.exclude(embedding: nil).count}"
        counts
      end

      # Delete every proposition node and extract them all again, after confirmation
      #
      # @return [Hash, nil] { ok:, failed:, created: } or nil when aborted
      #
      def rebuild_propositions(input: $stdin, out: $stdout)
        Admin.connect!
        sources = HTM::Models::Node.non_propositions
        existing = HTM::Models::Node.propositions.count

        out.puts "\nHTM Propositions Rebuild"
        out.puts "=" * 50
        out.puts "Current state:"
        out.puts "  Source nodes (non-propositions): #{sources.count}"
        out.puts "  Existing proposition nodes: #{existing}"
        out.puts "\nThis will extract propositions from ALL #{sources.count} source nodes."
        out.puts "Existing proposition nodes will be deleted and regenerated."
        out.puts "This operation may take a long time depending on your LLM provider."
        return aborted(out) unless Admin.confirmed?("\nType 'yes' to confirm: ", input:, out:)

        if existing.positive?
          out.puts "\nDeleting #{existing} existing proposition nodes..."
          out.puts "  Deleted #{HTM::Models::Node.propositions.delete} proposition nodes"
        end

        out.puts "\nExtracting propositions from #{sources.count} nodes..."
        counts = extract_all_propositions(sources, Admin.proposition_robot('proposition_rebuilder'), out)

        out.puts "\nRebuild complete!"
        out.puts "  Source nodes processed: #{counts[:ok]}"
        out.puts "  Propositions created: #{counts[:created]}"
        out.puts "  Errors: #{counts[:failed]}"
        out.puts "  Total proposition nodes: #{HTM::Models::Node.propositions.count}"
        counts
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

      def aborted(out)
        out.puts "Aborted."
        nil
      end
    end
  end
end
