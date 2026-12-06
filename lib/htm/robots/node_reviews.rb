# frozen_string_literal: true

class HTM
  module Robots
    # How a team remembers which nodes it has reviewed: a timestamp under
    # metadata.robot_review.<team slug>, written without touching
    # updated_at, so a node comes back only when it changes afterwards.
    # Mixed into Team; needs #slug.
    module NodeReviews
      private

      # Stamps nodes as reviewed by this team without changing updated_at
      def mark_nodes_reviewed(node_ids)
        stamp = Time.now.utc.iso8601(6)
        Array(node_ids).each do |id|
          HTM.db[:nodes].where(id: id).update(
            metadata: Sequel.lit(
              "jsonb_set(COALESCE(metadata, '{}'::jsonb), '{robot_review}', " \
              "COALESCE(metadata->'robot_review', '{}'::jsonb) || jsonb_build_object(?::text, ?::text))",
              slug, stamp
            )
          )
        end
      end

      # SQL condition: the node has not been reviewed by this team since it last changed
      def unreviewed_sql(table = 'n')
        Sequel.lit(
          "(#{table}.metadata->'robot_review'->>? IS NULL OR " \
          "(#{table}.metadata->'robot_review'->>?)::timestamptz < #{table}.updated_at)",
          slug, slug
        )
      end
    end
  end
end
