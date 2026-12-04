# frozen_string_literal: true

class HTM
  module Admin
    # The `asgard enrich ...` commands: catch up on, inspect and redo the
    # work HTM's background jobs do for each node (embeddings, tags,
    # propositions).
    module EnrichCommands
      # Nodes older than this without an embedding or tags count as failed
      STALE_AFTER = 3600

      # Existing tags offered to the tag extractor as ontology context
      ONTOLOGY_SIZE = 100

      module_function

      # @return [Sequel::Dataset] active nodes with no embedding
      def nodes_without_embeddings = HTM::Models::Node.where(embedding: nil)

      # @return [Sequel::Dataset] active nodes with no active tag link
      def nodes_without_tags
        HTM::Models::Node.where(Sequel.~(HTM::Models::NodeTag.where(Sequel[:node_tags][:node_id] => Sequel[:nodes][:id]).select(1).exists))
      end

      # @return [Array<Integer>] ids of nodes that already have proposition nodes
      def proposition_source_ids
        HTM::Models::Node
          .where(Sequel.lit("metadata->>'is_proposition' = ?", 'true'))
          .exclude(Sequel.lit("metadata->>'source_node_id' IS NULL"))
          .select_map(Sequel.lit("metadata->>'source_node_id'"))
          .map(&:to_i)
          .uniq
      end

      # @return [Sequel::Dataset] non-proposition nodes no proposition points back to
      def nodes_without_propositions(processed_ids = proposition_source_ids)
        HTM::Models::Node.non_propositions.exclude(id: processed_ids)
      end

      # @return [Hash{Integer => Integer}] tag count per depth (colons in the name), by depth
      def tag_depth_counts(names)
        names.map { it.count(':') }.tally.sort.to_h
      end

      # Print node and tag coverage
      def stats(out: $stdout)
        Admin.connect!
        total = HTM::Models::Node.count
        with_embeddings = HTM::Models::Node.exclude(embedding: nil).count
        with_tags = HTM::Models::Node.with_tags.count

        out.puts "HTM Async Job Statistics"
        out.puts "=" * 60
        out.puts "Total nodes: #{total}"
        print_share(out, "Nodes with embeddings", with_embeddings, total)
        print_share(out, "Nodes without embeddings", total - with_embeddings, total)
        print_share(out, "Nodes with tags", with_tags, total)
        print_share(out, "Nodes without tags", total - with_tags, total)
        print_tag_breakdown(HTM::Models::Tag.select_map(:name), with_tags, out)
      end

      def print_share(out, label, part, whole)
        out.puts "#{label}: #{part} (#{Admin.percentage(part, whole)}%)"
      end

      def print_tag_breakdown(names, nodes_with_tags, out)
        out.puts "\nTotal tags in ontology: #{names.size}"
        unless names.empty?
          out.puts "\nTag hierarchy breakdown:"
          tag_depth_counts(names).each { |depth, count| out.puts "  Depth #{depth}: #{count} tags" }
        end
        return unless nodes_with_tags.positive?

        out.puts "\nAverage tags per node: #{(HTM::Models::NodeTag.count.to_f / nodes_with_tags).round(2)}"
      end

      # Generate embeddings for nodes that have none
      #
      # @return [Hash, nil] { ok:, failed: }, nil when nothing was pending
      #
      def process_embeddings(out: $stdout)
        prepare!
        process(nodes_without_embeddings, 'Embeddings', "embedding", out) { |node, _bar| Admin.embed!(node) }
      end

      # Extract tags for nodes that have none
      #
      # @return [Hash, nil] { ok:, failed: }, nil when nothing was pending
      #
      def process_tags(out: $stdout)
        prepare!
        process(nodes_without_tags, 'Tags', "tag extraction", out) { |node, _bar| tag!(node) }
      end

      # Extract tags for +node+ (with recent tags as ontology context), link
      # them, and rebuild the node's tag co-occurrence links as
      # GenerateTagsJob does
      def tag!(node)
        ontology = HTM::Models::Tag.order(Sequel.desc(:created_at)).limit(ONTOLOGY_SIZE).select_map(:name)
        node.add_tags(HTM::TagService.extract(node.content, existing_ontology: ontology))
        HTM::Jobs::GenerateRelationshipsJob.perform(node_id: node.id)
      end

      # Extract propositions for nodes not yet processed
      #
      # @return [Hash, nil] { ok:, failed:, created: }, nil when nothing was pending
      #
      def process_propositions(out: $stdout)
        prepare!
        processed = proposition_source_ids
        pending = nodes_without_propositions(processed)
        return none_pending(out, "proposition extraction") if pending.none?

        out.puts "Processing #{pending.count} nodes for proposition extraction..."
        out.puts "(Nodes already processed: #{processed.size})\n"
        counts = DatabaseCommands.extract_all_propositions(pending, Admin.proposition_robot('proposition_extractor'), out)
        out.puts "\nCompleted:"
        out.puts "  Nodes processed: #{counts[:ok]}"
        out.puts "  Propositions created: #{counts[:created]}"
        out.puts "  Failed: #{counts[:failed]}"
        counts
      end

      # Run every process_* command in turn
      def process_all(out: $stdout)
        process_embeddings(out:)
        process_tags(out:)
        process_propositions(out:)
        out.puts "\nAll pending jobs processed!"
      end

      # Regenerate the embedding of every node, after confirmation
      #
      # @return [Hash, nil] { ok:, failed: }, nil when cancelled or there are no nodes
      #
      def reprocess_embeddings(input: $stdin, out: $stdout)
        prompt = "This will regenerate embeddings for ALL nodes. Are you sure? (yes/no): "
        return DatabaseCommands.cancelled(out) unless Admin.confirmed?(prompt, input:, out:)

        prepare!
        process(HTM::Models::Node.dataset, 'Embeddings', "embedding", out) { |node, _bar| Admin.embed!(node) }
      end

      # Print nodes older than STALE_AFTER still missing an embedding or tags
      def failed(out: $stdout, now: Time.now)
        Admin.connect!
        cutoff = Sequel.lit('created_at < ?', now - STALE_AFTER)
        out.puts "Nodes with Processing Issues"
        out.puts "=" * 60
        print_stale(nodes_without_embeddings.where(cutoff), "embeddings", out, now)
        print_stale(nodes_without_tags.where(cutoff), "tags", out, now)
      end

      def print_stale(dataset, missing, out, now)
        count = dataset.count
        if count.zero?
          out.puts "\n✓ No old nodes without #{missing}"
          return
        end

        out.puts "\nNodes without #{missing} (>1 hour old):"
        dataset.limit(10).each { out.puts "  Node #{it.id}: created #{Admin.time_ago(it.created_at, now:)}" }
        out.puts "  ... and #{count - 10} more" if count > 10
      end

      # Clear every embedding and tag, after confirmation
      #
      # @return [Boolean, nil] true once cleared, nil when cancelled
      #
      def clear_all(input: $stdin, out: $stdout)
        prompt = "This will clear ALL embeddings and tags. Are you sure? (yes/no): "
        return DatabaseCommands.cancelled(out) unless Admin.confirmed?(prompt, input:, out:)

        Admin.connect!
        out.puts "Clearing embeddings..."
        HTM::Models::Node.dataset.update(embedding: nil)
        out.puts "Clearing tags..."
        HTM::Models::NodeTag.dataset.delete
        HTM::Models::Tag.dataset.delete
        out.puts "Done! All embeddings and tags cleared."
        true
      end

      def prepare!
        Admin.connect!
        HTM.configure
      end

      # Run the block over +dataset+ under a progress bar and report the counts
      def process(dataset, title, what, out, &)
        return none_pending(out, what) if dataset.none?

        out.puts "Processing #{dataset.count} pending #{what} jobs...\n"
        counts = Admin.each_with_progress(dataset, title, out:, &)
        out.puts "\nCompleted:"
        out.puts "  Processed: #{counts[:ok]}"
        out.puts "  Failed: #{counts[:failed]}"
        counts
      end

      def none_pending(out, what)
        out.puts "No pending #{what} jobs"
        nil
      end
    end
  end
end
