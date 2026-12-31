# frozen_string_literal: true

class HTM
  module Robots
    # The query behind the entity curator's candidates
    module EntityPairs
      # One name contained in the other, as EntityNames.contained? has it:
      # a shared word, and one name's words all words or initials of the other's
      CONTAINED_SQL = '(a.key && b.key AND (a.key <@ b.reach OR b.key <@ a.reach))'

      # Whether the team has reviewed the entities a and b
      REVIEWED_SQL = "COALESCE(jsonb_exists(a.metadata->'robot_review'->:team, b.id::text), false)"

      # Two entities, x and y, with one identifier of one authority
      SHARED_IDENTIFIER_SQL = 'identifiers x JOIN identifiers y ON y.authority = x.authority AND y.external_id = x.external_id'

      # Pairs of entities of one type with similar or contained names that
      # the team has not reviewed: contained names first, then the most
      # similar. Each name and alias is folded as EntityNames.fold does and
      # loses what EntityNames::IGNORED lists for its type; key holds its
      # words, reach its words and their initials. identifiers holds what
      # each entity's family is called in each authority.
      # Binds: :team, :ignored (JSON), :min_similarity, :limit.
      SQL = <<~SQL.freeze
        WITH RECURSIVE roots(id, root_id) AS (
          SELECT id, id FROM entities WHERE merged_into_id IS NULL AND deleted_at IS NULL AND IN_NAMESPACE(entities)
          UNION ALL
          SELECT e.id, r.root_id FROM entities e JOIN roots r ON e.merged_into_id = r.id
        ),
        identifiers AS (
          SELECT DISTINCT r.root_id AS id, i.authority, i.external_id FROM roots r JOIN entity_identifiers i ON i.entity_id = r.id
        ),
        labels AS (
          SELECT e.id, e.entity_type, e.metadata, e.name, e.name AS label
          FROM entities e
          WHERE e.deleted_at IS NULL AND e.merged_into_id IS NULL AND IN_NAMESPACE(e)
          UNION ALL
          SELECT e.id, e.entity_type, e.metadata, e.name, al.alias AS label
          FROM entities e
          JOIN entity_aliases al ON al.entity_id = e.id
          WHERE e.deleted_at IS NULL AND e.merged_into_id IS NULL AND IN_NAMESPACE(e)
        ),
        names AS (
          SELECT l.*, k.key, k.key || ARRAY(SELECT left(word, 1) FROM unnest(k.key) AS word) AS reach
          FROM labels l
          CROSS JOIN LATERAL (
            SELECT string_to_array(
              regexp_replace(
                btrim(regexp_replace(regexp_replace(lower(normalize(l.label, NFKC)), '[.''’]', '', 'g'),
                                     '[^[:alnum:]]+', ' ', 'g')),
                COALESCE(:ignored::jsonb ->> l.entity_type, '^$'), ''
              ), ' '
            ) AS key
          ) k
        ),
        pairs AS (
          SELECT a.id AS a, b.id AS b, a.entity_type AS type, a.name AS a_name, b.name AS b_name,
                 similarity(a.label, b.label) AS similarity, #{CONTAINED_SQL} AS contained, false AS same_identifier
          FROM names a
          JOIN names b ON b.entity_type = a.entity_type AND a.id < b.id
          WHERE NOT #{REVIEWED_SQL} AND (similarity(a.label, b.label) >= :min_similarity OR #{CONTAINED_SQL})
          UNION ALL
          SELECT a.id, b.id, a.entity_type, a.name, b.name, similarity(a.name, b.name), false, true
          FROM #{SHARED_IDENTIFIER_SQL}
          JOIN entities a ON a.id = x.id
          JOIN entities b ON b.id = y.id AND b.entity_type = a.entity_type AND a.id < b.id
          WHERE NOT #{REVIEWED_SQL}
        )
        SELECT p.a, p.b, p.type, p.a_name, p.b_name, MAX(p.similarity) AS similarity,
               bool_or(p.contained) AS contained, bool_or(p.same_identifier) AS same_identifier
        FROM pairs p
        WHERE p.same_identifier
           OR EXISTS (SELECT 1 FROM #{SHARED_IDENTIFIER_SQL} WHERE x.id = p.a AND y.id = p.b)
           OR NOT EXISTS (SELECT 1 FROM identifiers x JOIN identifiers y ON y.authority = x.authority WHERE x.id = p.a AND y.id = p.b)
        GROUP BY p.a, p.b, p.type, p.a_name, p.b_name
        ORDER BY same_identifier DESC, contained DESC, similarity DESC, p.a, p.b
        LIMIT :limit
      SQL
    end
  end
end
