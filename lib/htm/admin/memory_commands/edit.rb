# frozen_string_literal: true

class HTM
  module Admin
    module MemoryCommands
      # Commands that change memory: remember, forget, restore, purge and
      # tagging. Permanent deletes ask first unless assume_yes.
      #
      # @example
      #   HTM::Admin::MemoryCommands::Edit.new.remember("We use pgvector", tags: ["database:postgresql"])
      #
      class Edit < Base
        # Store +content+ as a memory; its embedding and tags (and
        # propositions, when enabled) are generated before this returns
        #
        # @param details [Hash] occurred_at:, occurred_until:, valid_from:,
        #   valid_until: (ISO8601 or natural language) and entities: ([{ name:, type: }],
        #   the entities the memory is known to mention); see HTM#remember
        # @param supersedes [Array<Integer>] nodes this memory replaces (kept in its timeline)
        # @param reason [String, nil] why they are wrong now
        # @param transition [String, nil] removed, restored or changed
        # @param status [String] asserted, extracted, inferred or hypothesis
        # @param confidence [Float, String, nil] 0 to 1
        # @param evidence [Array<Integer>] nodes the memory rests on
        # @return [Hash] { node_id:, robot_name:, superseded:, epistemic_status:, confidence:, evidence:,
        #   tags:, entities:, occurred_at:, created_at:, content: }
        #
        def remember(content, tags: [], metadata: {}, supersedes: [], reason: nil, transition: nil, status: 'asserted',
                     confidence: nil, evidence: [], **details)
          node_id = memory.remember(content, tags:, metadata:, supersedes:, reason:, transition:, status:, confidence:,
                                             evidence:, **details.compact)
          node    = NodeView.find_node!(node_id)
          entry   = { node_id:, robot_name: memory.robot_name, superseded: supersedes,
                      **NodeView.knowledge(node).except(:conflicts), **NodeView.node_summary(node).except(:id) }
          report(entry) { out.puts "Remembered node #{node_id}", Text.remembered_lines(entry) }
        end

        # Confirm a memory: upgrade it to asserted on the strength of +evidence+
        #
        # @param node_id [Integer]
        # @param evidence [Array<Integer>] nodes that confirm it
        # @param reason [String, nil]
        # @param confidence [Float, String, nil] its new confidence
        # @return [Hash] { node_id:, epistemic_status:, prior_status:, confidence:, evidence: }
        #
        def confirm(node_id, evidence:, reason: nil, confidence: nil)
          result = memory.confirm(node_id, evidence:, reason:, confidence:)
          report(result) do
            out.puts "Confirmed node #{node_id} (was #{HTM::Epistemics::WORDS.fetch(result[:prior_status])}) " \
                     "by #{MemoryCommands.id_list(result[:evidence])}"
          end
        end

        # Forget nodes by id: soft delete (restorable), or permanently after confirmation
        #
        # @param node_ids [Array<Integer>]
        # @return [Hash, nil] { node_ids:, permanent: }, nil when cancelled
        #
        def forget(node_ids, permanent: nil)
          return cancelled if permanent && !proceed_with?("Permanently delete #{plural(node_ids.size, 'node')}?")

          soft = !permanent
          node_ids.each { memory.forget(it, soft:, confirm: :confirmed) }
          forgot({ node_ids:, permanent: !soft })
        end

        # Forget every node whose content contains +text+ (case-insensitive)
        #
        # @return [Hash, nil] { content:, node_ids:, permanent: }, nil when cancelled
        #
        def forget_matching(text, permanent: nil)
          return cancelled if permanent && !proceed_with?("Permanently delete every node containing #{text.inspect}?")

          soft = !permanent
          forgot({ content: text, node_ids: memory.forget_content(text, soft:, confirm: :confirmed), permanent: !soft })
        end

        # Forget an entity: soft delete every node mentioning it, after
        # confirmation. `htm restore ID` brings a node back.
        #
        # @param name [String] the entity's name, alias or id
        # @param type [String, nil] entity type, for a name several types share
        # @return [Hash, nil] { entity:, node_ids:, permanent: false }, nil when cancelled
        # @raise [HTM::NotFoundError, HTM::Admin::Error] for an unknown or shared name
        #
        def forget_entity(name, type: nil)
          entity = entity_named(name, type, option: '--entity-type')
          about  = brief(entity)
          count  = entity.mention_count
          return cancelled if count.positive? && !proceed_with?(EntityLines.forget_question(about, count))

          forgot({ entity: about, node_ids: memory.forget_entity(entity, confirm: :confirmed), permanent: false })
        end

        # Restore soft-deleted nodes
        #
        # @return [Hash] { node_ids: }
        # @raise [HTM::ValidationError] when a node is not soft-deleted
        #
        def restore(node_ids)
          node_ids.each { memory.restore(it) }
          report({ node_ids: }) { out.puts "Restored #{plural(node_ids.size, 'node')}: #{node_ids.join(', ')}" }
        end

        # Soft-deleted nodes, newest deletions first
        #
        # @return [Hash] { count:, nodes: }
        #
        def deleted(limit: 20)
          Admin.connect!
          nodes = NodeView.deleted_entries(limit:)
          report({ count: nodes.length, nodes: }) do
            print_entries(nodes, 'No soft-deleted memories.')
          end
        end

        # Permanently delete the nodes soft-deleted before +cutoff+, after confirmation
        #
        # @param cutoff [Time]
        # @return [Hash, nil] { older_than:, purged: }, nil when cancelled
        #
        def purge(cutoff)
          return cancelled unless proceed_with?("Permanently delete every memory soft-deleted before #{cutoff}?")

          purged = memory.purge_deleted(older_than: cutoff, confirm: :confirmed)
          report({ older_than: cutoff.iso8601, purged: }) { out.puts "Purged #{plural(purged, 'node')}." }
        end

        # Add hierarchical tags to a node (parents are created too)
        #
        # @return [Hash] { node_id:, tags: } with every tag the node now has
        #
        def tag(node_id, tags)
          HTM::InputValidator.tags!(tags)
          node = node_for_tagging(node_id)
          node.add_tags(tags)
          tags_changed(node_id, node.tag_names)
        end

        # Remove one tag from a node (its parent and child tags stay)
        #
        # @return [Hash] { node_id:, tags: }
        # @raise [HTM::Admin::Error] when the node does not carry +tag+
        #
        def untag(node_id, tag)
          node  = node_for_tagging(node_id)
          names = node.tag_names
          raise Admin::Error, "Error: node #{node_id} is not tagged '#{tag}'" unless names.include?(tag)

          node.remove_tag(tag)
          tags_changed(node_id, names - [tag])
        end

        private

        def proceed_with?(question) = confirmed?("#{question} Type 'yes' to confirm: ")

        def plural(...) = MemoryCommands.plural(...)

        def forgot(result) = report(result) { out.puts Text.forgot(result) }

        def node_for_tagging(node_id)
          memory
          NodeView.find_node!(node_id)
        end

        def tags_changed(node_id, names)
          long_term_memory.clear_cache!
          tags = names.sort
          report({ node_id:, tags: }) { out.puts "Node #{node_id} tags: #{tags.empty? ? '(none)' : tags.join(', ')}" }
        end
      end
    end
  end
end
