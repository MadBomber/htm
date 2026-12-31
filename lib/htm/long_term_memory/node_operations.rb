# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Node CRUD operations for LongTermMemory
    #
    # Handles creating, reading, updating, and deleting memory nodes with:
    # - Content deduplication via SHA-256 hash
    # - Soft delete restoration on duplicate content
    # - Robot-node linking with remember tracking
    # - Bulk access tracking, and the restated count of repeated content
    #
    module NodeOperations
      # Fiber storage key: set while searches leave no trace (see #unobserved)
      UNOBSERVED = :htm_unobserved

      # Add a node to long-term memory (with deduplication)
      #
      # If an active node holds the same content (by content_hash), links the
      # robot to it and adds one to the node's restated_count. A forgotten node with the same content is restored and
      # reused, unless a supersede, merge or archive retired it: that state is
      # history, so stating it again creates a new node (A, not A, A).
      #
      # @param content [String] Conversation message/utterance
      # @param token_count [Integer] Token count
      # @param robot_id [Integer] Robot identifier
      # @param embedding [Array<Float>, nil] Pre-generated embedding vector
      # @param metadata [Hash] Flexible metadata for the node (default: {})
      # @param event_time [Hash] event-time columns for a new node (occurred_at:,
      #   occurred_until:, valid_from:, valid_until:, time_source:; see
      #   HTM::EventTime.for_content). Ignored when the content is already stored.
      # @param epistemic_status [String] how the content is known (HTM::Epistemics::STATUSES);
      #   ignored when the content is already stored
      # @param confidence [Float, nil] confidence from 0 to 1; ignored when already stored
      # @param session_id [String, nil] session the content was remembered in; content already
      #   stored keeps the session it has
      # @return [Hash] { node_id:, is_new:, robot_node: }
      # @raise [ArgumentError] If metadata is not a Hash
      #
      def add(content:, robot_id:, token_count: 0, embedding: nil, metadata: {}, event_time: {},
              epistemic_status: 'asserted', confidence: nil, session_id: nil)
        raise ArgumentError, "metadata must be a Hash, got #{metadata.class}" unless metadata.is_a?(Hash)

        content_hash = HTM::Models::Node.generate_content_hash(content)

        # One transaction, so that all of it is stored or nothing, and one
        # caller at a time for the same content
        with_reusable_node(content_hash) do |existing_node|
          attributes = { content:, content_hash:, token_count:, metadata:, epistemic_status:, confidence:, session_id:, **event_time }
          node = existing_node ? reuse_node(existing_node, session_id) : store_new_node(attributes, embedding)

          { node_id: node.id, is_new: existing_node.nil?, robot_node: link_robot_to_node(robot_id:, node:) }
        end
      end

      # Yields the stored node to reuse for a text (see #reusable_node) while
      # no other caller stores that text.
      #
      # Restoring a forgotten node needs the merge lock, which comes before
      # the lock on the text (HTM::NodeMerge.lock_shared). Only the search
      # tells whether it is needed, so when it is, the text is let go and
      # the search made again with both locks.
      #
      # @param content_hash [String]
      # @param before [Proc, nil] takes the merge lock first, on the second try
      # @yieldparam node [HTM::Models::Node, nil]
      # @return [Object] the block's value
      #
      def with_reusable_node(content_hash, before: nil, &)
        HTM.db.transaction(savepoint: true) do
          before&.call
          HTM::CreationLock.hold(:node, content_hash) do
            node = reusable_node(content_hash)
            # rolling back to the savepoint releases the text
            raise Sequel::Rollback if node&.deleted? && !before

            return yield(node)
          end
        end
        with_reusable_node(content_hash, before: HTM::NodeMerge.method(:lock_shared), &)
      end

      # The active node holding this content, else the newest plainly
      # forgotten one (not retired by a history link). The active one is
      # locked, so it cannot be forgotten before the repeat is counted.
      #
      # @param content_hash [String]
      # @return [HTM::Models::Node, nil]
      #
      def reusable_node(content_hash)
        HTM::Models::Node.where(content_hash:).for_update.first ||
          HTM::Models::Node.deleted.unretired.where(content_hash:).order(Sequel.desc(:deleted_at)).first
      end

      # Link a robot to a node (create or update robot_node record)
      #
      # An existing link records that the robot remembered the node again; a
      # new link starts outside working memory.
      #
      # @param robot_id [Integer] Robot ID
      # @param node [HTM::Models::Node] Node to link
      # @return [HTM::Models::RobotNode] The robot_node link record
      #
      def link_robot_to_node(robot_id:, node:)
        node_id = node.id
        robot_node = HTM::Models::RobotNode.first(robot_id:, node_id:)
        return robot_node.tap(&:record_remember!) if robot_node

        now = Time.now
        HTM::Models::RobotNode.create(
          robot_id:,
          node_id:,
          first_remembered_at: now,
          last_remembered_at: now,
          remember_count: 1,
          working_memory: false
        )
      end

      # Retrieve a node by ID
      #
      # Automatically tracks access by incrementing access_count and updating last_accessed.
      # Uses a single UPDATE query instead of separate increment! and touch calls.
      #
      # @param node_id [Integer] Node database ID
      # @return [Hash, nil] Node data or nil
      #
      def retrieve(node_id)
        node = HTM::Models::Node.first(id: node_id)
        return nil unless node

        # Track access in a single UPDATE query (instead of separate operations)
        node.this.update(
          access_count: Sequel[:access_count] + 1,
          last_accessed: Time.now
        )

        # Reload to get updated values
        node.refresh.to_hash
      end

      # Update last_accessed timestamp, without touching updated_at (an
      # access is not a change to the memory)
      #
      # @param node_id [Integer] Node database ID
      # @return [void]
      #
      def update_last_accessed(node_id)
        HTM::Models::Node.where(id: node_id).update(last_accessed: Sequel.lit('NOW()'))
      end

      # Permanently delete a node, active or soft-deleted, and the
      # propositions extracted from it that nothing else supports
      #
      # @param node_id [Integer] Node database ID
      # @return [void]
      #
      def delete(node_id)
        forget_permanently([node_id])
        nil
      end

      # Soft-delete nodes and the propositions extracted from them that
      # nothing else supports (see HTM::Forgetting), and drop cached results
      #
      # @param node_ids [Array<Integer>]
      # @return [HTM::Forgetting::Forgotten] the ids removed
      #
      def forget(node_ids) = HTM::Forgetting.soft(node_ids).tap { clear_cache! }

      # .forget for good: deletes the rows, soft-deleted ones included
      #
      # @param node_ids [Array<Integer>]
      # @return [HTM::Forgetting::Forgotten] the ids removed
      #
      def forget_permanently(node_ids) = HTM::Forgetting.permanent(node_ids).tap { invalidate_search_cache }

      # Check if a node exists
      #
      # @param node_id [Integer] Node database ID
      # @return [Boolean] True if node exists
      #
      def exists?(node_id)
        HTM::Models::Node.where(id: node_id).any?
      end

      # Mark nodes as evicted from working memory
      #
      # Sets working_memory = false on the robot_nodes join table for the specified
      # robot and node IDs.
      #
      # @param robot_id [Integer] Robot ID whose working memory is being evicted
      # @param node_ids [Array<Integer>] Node IDs to mark as evicted
      # @return [void]
      #
      def mark_evicted(robot_id:, node_ids:)
        return if node_ids.empty?

        HTM::Models::RobotNode
          .where(robot_id: robot_id, node_id: node_ids)
          .update(working_memory: false)
      end

      # Mark nodes a robot recalled as in its working memory
      #
      # Nodes the robot has no link to stay unlinked, and links already
      # marked are left as they are.
      #
      # @param robot_id [Integer] Robot ID that recalled the nodes
      # @param node_ids [Array<Integer>] Node IDs now in its working memory
      # @return [void]
      #
      def mark_recalled(robot_id:, node_ids:)
        return if node_ids.empty?

        HTM::Models::RobotNode
          .where(robot_id:, node_id: node_ids, working_memory: false)
          .update(working_memory: true, updated_at: Time.now)
      end

      # Track access for multiple nodes (bulk operation)
      #
      # Updates access_count and last_accessed for all nodes in the array
      # with one UPDATE. It goes around the model, so updated_at stays as it
      # is: the robot teams read updated_at as "the content changed".
      #
      # @param node_ids [Array<Integer>] Node IDs that were accessed
      # @return [void]
      #
      def track_access(node_ids)
        return if node_ids.empty?

        # Atomic batch update
        HTM::Models::Node.where(id: node_ids).update(
          access_count: Sequel[:access_count] + 1,
          last_accessed: Sequel.lit('NOW()')
        )
      end

      # Record an access for each row a search returns
      #
      # Every public search (search, search_fulltext, search_hybrid,
      # search_with_relevance, search_by_tags) ends here, outside its cache
      # block: a result served from the cache is an access too, and only the
      # rows returned are counted. The rows carry the counts read before
      # this access.
      #
      # Inside #unobserved nothing is recorded.
      #
      # @param rows [Array<Hash>] search result rows with an 'id' key
      # @return [Array<Hash>] the rows
      #
      def accessed(rows)
        track_access(rows.map { it['id'] }) unless Fiber[UNOBSERVED]
        rows
      end

      # Run searches that leave no trace: the rows they return are not
      # counted as accessed (HTM#recall(observe: false))
      #
      # @yield the searches
      # @return [Object] what the block returns
      #
      def unobserved
        previous = Fiber[UNOBSERVED]
        Fiber[UNOBSERVED] = true
        yield
      ensure
        Fiber[UNOBSERVED] = previous
      end

      private

      # Add for content already stored: restore the node if it was forgotten,
      # touch its updated_at and count the restatement
      #
      # @param node [HTM::Models::Node] Node with the same content hash
      # @return [HTM::Models::Node] the node
      #
      def reuse_node(node, session_id = nil)
        restore_forgotten_node(node) if node.deleted?
        node.session_id ||= session_id
        node.restate!
      end

      # Restore a soft-deleted node; cached searches from while it was
      # forgotten are now stale
      #
      # @param node [HTM::Models::Node] Soft-deleted node
      # @return [void]
      #
      def restore_forgotten_node(node)
        node.restore!
        invalidate_search_cache
        log_restored_node(node)
      end

      # @param node [HTM::Models::Node] Node just restored
      # @return [void]
      #
      def log_restored_node(node) = HTM.logger.info("Restored soft-deleted node #{node.id} for content match")

      # Add for new content: create the node
      #
      # @param attributes [Hash] content:, content_hash:, token_count:, metadata:, and event-time columns
      # @param embedding [Array<Float>, nil] Pre-generated embedding vector
      # @return [HTM::Models::Node] the new node
      #
      def store_new_node(attributes, embedding)
        node = HTM::Models::Node.create(
          **attributes,
          embedding: embedding && HTM::SqlBuilder.sanitize_embedding(embedding),
          embedding_dimension: embedding&.length
        )
        invalidate_search_cache
        node
      end

      # Drop cached search results; other cached data, like tag queries, stays
      #
      # @return [void]
      #
      def invalidate_search_cache
        @cache&.invalidate_methods!(*HTM::QueryCache::SEARCHES)
      end
    end
  end
end
