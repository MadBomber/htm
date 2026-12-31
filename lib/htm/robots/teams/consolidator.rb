# frozen_string_literal: true

class HTM
  module Robots
    module Teams
      # Folds near-duplicate memories into one.
      #
      # Each unreviewed node is paired with its nearest neighbor by embedding;
      # only pairs closer than consolidator.max_distance (cosine) reach a robot.
      # A proposition is never compared with the node it was extracted from.
      # A close pair whose entities disagree (each memory names an entity of a
      # type that the other does not, see HTM::EntityAgreement) is about different
      # things and is cleared without a robot.
      class Consolidator < Team
        SLUG = 'consolidator'

        SYSTEM_PROMPT = <<~TEXT.strip
          You consolidate duplicate memories. Two memories are duplicates when they
          state the same facts, even in different words. Merge duplicates, keeping the
          clearer or more complete one, and prefer keeping a stated memory over an
          inferred one or a hypothesis; if each adds a detail the other lacks, write
          merged content that keeps every fact and drops nothing that is true
          (rewritten content is recorded as inferred from the memories it merges).
          Memories that are related but say different things are not duplicates.
        TEXT

        def tool_classes = [Tools::MergeNodes]

        def pending(limit)
          Robots::Neighbors.unreviewed_with_nearest(unreviewed_sql, limit: limit, neighbors: 1)
                           .map { %i[node_id other_id distance].zip(it.values_at(:node_id, :neighbor_id, :distance)).to_h }
        end

        def brief(pair)
          node_id, other_id, distance = pair.values_at(:node_id, :other_id, :distance)
          <<~TEXT
            Are these memories duplicates? (cosine distance #{distance.to_f.round(3)})

            #{node_lines([node_id, other_id])}
          TEXT
        end

        private

        # Only a pair closer than consolidator.max_distance may be duplicates,
        # and not one whose entities say the memories are about different things
        def robot_case?(pair) = close?(pair) && !HTM::EntityAgreement.nodes_disagree?(*pair.values_at(:node_id, :other_id))

        def close?(pair)
          other_id, distance = pair.values_at(:other_id, :distance)
          !other_id.nil? && distance.to_f <= setting(:max_distance).to_f
        end

        def mark_reviewed(pair) = mark_nodes_reviewed([pair[:node_id]])
      end
    end
  end
end
