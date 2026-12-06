# frozen_string_literal: true

class HTM
  module Admin
    # The `htm enrich ...` commands: catch up on, inspect and redo the
    # work HTM's background jobs do for each node (embeddings, tags,
    # entities, propositions).
    module EnrichCommands
      # Nodes older than this without an embedding or tags count as failed
      STALE_AFTER = 3600

      # Existing tags offered to the tag extractor as ontology context
      ONTOLOGY_SIZE = 100

      # What process_all says instead of extracting entities while entity.enabled is off
      ENTITIES_OFF = "Skipping entity extraction: entity.enabled is off " \
                     "(`htm enrich process_entities` extracts them anyway)"

      module_function

      # @return [Sequel::Dataset] active nodes with no embedding
      def nodes_without_embeddings = HTM::Models::Node.where(embedding: nil)

      # @return [Sequel::Dataset] active nodes with no active tag link
      def nodes_without_tags
        HTM::Models::Node.where(Sequel.~(HTM::Models::NodeTag.where(Sequel[:node_tags][:node_id] => Sequel[:nodes][:id]).select(1).exists))
      end

      # @return [Array<Integer>] ids of nodes that already have proposition nodes
      def proposition_source_ids = HTM::Models::Node.proposition_source_ids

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
        coverage_shares(total, with_embeddings, with_tags).merge(entity_shares)
                                                          .each { |label, part| print_share(out, label, part, total) }
        print_tag_breakdown(HTM::Models::Tag.select_map(:name), with_tags, out)
      end

      # @return [Hash{String => Integer}] node counts with and without embeddings and tags, by label
      def coverage_shares(total, with_embeddings, with_tags)
        {
          "Nodes with embeddings" => with_embeddings,
          "Nodes without embeddings" => total - with_embeddings,
          "Nodes with tags" => with_tags,
          "Nodes without tags" => total - with_tags
        }
      end

      # @return [Hash{String => Integer}] nodes that mention an entity, and nodes process_entities
      #   would extract from (no mention, not yet examined, not a proposition), by label
      def entity_shares
        {
          "Nodes with entities" => EntityCommands.nodes_with_entities,
          "Nodes awaiting entity extraction" => EntityCommands.nodes_awaiting_entities.count
        }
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
        process(nodes_without_embeddings, 'Embeddings', "embedding", out) { |node, _bar| embed!(node) }
      end

      # Embed +node+ and link it to its nearest neighbors, as GenerateEmbeddingJob does
      def embed!(node)
        Admin.embed!(node)
        HTM::Jobs::GenerateRelationshipsJob.relate(node.id)
      end

      # Extract tags for nodes that have none
      #
      # @return [Hash, nil] { ok:, failed: }, nil when nothing was pending
      #
      def process_tags(out: $stdout)
        prepare!
        process(nodes_without_tags, 'Tags', "tag extraction", out) { |node, _bar| tag!(node) }
      end

      # Extract tags for +node+ (with recent tags as ontology context) and
      # link them, as GenerateTagsJob does
      def tag!(node)
        ontology = HTM::Models::Tag.order(Sequel.desc(:created_at)).limit(ONTOLOGY_SIZE).select_map(:name)
        node.add_tags(HTM::TagService.extract(node.content, existing_ontology: ontology))
      end

      # Extract entities for the nodes that mention none and have not been
      # examined yet (propositions inherit theirs). A node found to name no
      # entity is stamped as examined and is not tried again.
      #
      # It runs whether or not entity.enabled is on: asking for it by name is enough.
      #
      # @return [Hash, nil] { ok:, failed: }, nil when nothing was pending
      #
      def process_entities(out: $stdout)
        prepare!
        process(EntityCommands.nodes_awaiting_entities, 'Entities', "entity extraction", out) do |node, _bar|
          EntityCommands.extract!(node)
        end
      end

      # process_entities as a step of process_all: skipped, with a line saying so, while entity.enabled is off
      #
      # @return [Hash, nil] { ok:, failed: }, nil when nothing was pending or the step was skipped
      #
      def process_enabled_entities(out: $stdout)
        prepare!
        HTM.config.extract_entities ? process_entities(out:) : Admin.say(out, ENTITIES_OFF)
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
        Admin.print_counts("\nCompleted:", {
          'Nodes processed' => counts[:ok],
          'Propositions created' => counts[:created],
          'Failed' => counts[:failed]
        }, out:)
        counts
      end

      # Run every process_* command in turn
      #
      # @return [Array<Hash, nil>] each step's counts ({ ok:, failed: }; nil when it had nothing to do)
      #
      def process_all(out: $stdout)
        steps = [process_embeddings(out:), process_tags(out:), process_enabled_entities(out:), process_propositions(out:)]
        out.puts "\nAll pending jobs processed!"
        steps
      end

      # Runs the process command +name+ and checks what it did (see succeeded!)
      #
      # @param name [Symbol] :process_tags, :process_all, :reprocess_embeddings, ...
      # @return [Hash, nil, Array<Hash, nil>] the command's counts
      # @raise [HTM::Admin::Error] when it failed on every node
      #
      def checked(name) = succeeded!(public_send(name))

      # Checks what process commands returned: one that processed no node
      # and failed on at least one did not do its work
      #
      # @param results [Hash, nil, Array<Hash, nil>] a command's counts ({ ok:, failed: }), or several commands'
      # @return [Hash, nil, Array<Hash, nil>] +results+
      # @raise [HTM::Admin::Error] when a command failed on every node
      #
      def succeeded!(results)
        fruitless = [results].flatten.grep(Hash).find { it[:ok].zero? && it[:failed].positive? }
        return results unless fruitless

        raise Admin::Error, "Error: nothing was processed: all #{fruitless[:failed]} nodes failed (see the errors above)"
      end

      # Regenerate the embedding of every node, after confirmation
      #
      # @return [Hash, nil] { ok:, failed: }, nil when cancelled or there are no nodes
      #
      def reprocess_embeddings(input: $stdin, out: $stdout)
        prompt = "This will regenerate embeddings for ALL nodes. Are you sure? (yes/no): "
        return Admin.cancelled(out) unless Admin.confirmed?(prompt, input:, out:)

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
        return Admin.cancelled(out) unless Admin.confirmed?(prompt, input:, out:)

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
        Admin.print_counts("\nCompleted:", {
          'Processed' => counts[:ok],
          'Failed' => counts[:failed]
        }, out:)
        counts
      end

      def none_pending(out, what)
        out.puts "No pending #{what} jobs"
        nil
      end
    end
  end
end
