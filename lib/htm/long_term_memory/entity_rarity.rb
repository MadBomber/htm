# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Rarity weighting of hybrid search's entity source (entity.rarity_weighting)
    #
    # Without it the entity source ranks a node by how many of the entities
    # the query names it mentions, so an entity mentioned in most of the
    # corpus counts as much as one mentioned in three nodes. With it each
    # named entity has a weight that falls as its mention count rises, and a
    # node is ranked by the sum of the weights of the named entities it
    # mentions.
    #
    # The weight is a smoothed inverse document frequency:
    #
    #   weight = ln(1 + total / mentions)
    #
    # - total: the active nodes in memory
    # - mentions: the active nodes mentioning the entity's family (the
    #   entity and everything merged into it), counted as htm.entities
    #   counts them (HTM::Models::Entity::MENTIONS_SQL)
    #
    # An entity every node mentions still weighs ln(2), never zero, so no
    # named entity is dropped and a node mentioning two of them outranks a
    # node mentioning one. Both numbers describe the whole active corpus,
    # not the filters of one recall, so a weight is the same in every recall.
    # The arithmetic is numeric, not floating point: nodes mentioning the
    # same entities get exactly the same sum and share a rank.
    #
    # Everything here builds SQL for the one hybrid search statement; nothing
    # runs a query of its own.
    #
    module EntityRarity
      # The column of entity_candidates the entity source ranks on
      WEIGHT_COLUMN = 'entity_weight'

      class << self
        # @param total [String, Integer] SQL for the number of active nodes
        # @param mentions [String, Integer] SQL for the number of them mentioning the entity (1 or more)
        # @return [String] SQL for the entity's weight, a numeric above ln(2) - 1e-16
        #
        def weight_sql(total, mentions) = "ln(1 + #{total}::numeric / #{mentions})"

        # @param entity_values [String] "(member id, entity id), ..." rows, see EntitySignal.values
        # @return [String] the entity_named CTE: each member of a named
        #   entity's family with that entity
        #
        def named_cte(entity_values)
          <<~SQL.chomp
            entity_named AS (
              SELECT * FROM (VALUES #{entity_values}) AS named(member_id, entity_id)
            )
          SQL
        end

        # MATERIALIZED, so each weight is computed once per entity, not once
        # per mention the candidates read.
        #
        # @return [String] the entity_weights CTE: the weight of each named
        #   entity an active node mentions, read from entity_named
        #
        def weights_cte
          <<~SQL.chomp
            entity_weights AS MATERIALIZED (
              SELECT m.root_id as entity_id, #{weight_sql('corpus.total', 'm.mention_count')} as weight
              FROM (
                #{mention_counts_sql}
              ) m
              CROSS JOIN (SELECT count(*) as total FROM nodes WHERE deleted_at IS NULL AND #{HTM::Namespace.sql('nodes')}) corpus
            )
          SQL
        end

        # @return [String] SQL giving root_id and mention_count for each
        #   named entity, by the definition HTM::Models::Entity uses
        #
        def mention_counts_sql
          HTM::Namespace.expand(format(HTM::Models::Entity::MENTIONS_SQL, members: 'entity_named AS r(id, root_id)', columns: ''))
        end

        # The nodes mentioning the named entities, the heaviest first, so the
        # LIMIT keeps the nodes of rare entities when a common one has more
        # nodes than fit. A node counts each named entity once, however many
        # of its family's names it writes.
        #
        # @param additional_sql_n [String] Extra WHERE conditions (with 'n.' alias)
        # @param candidate_limit [Integer] Max candidates
        # @return [String] the entity_candidates CTE, with entity_matches (how
        #   many named entities the node mentions) and entity_weight
        #
        def candidates_cte(additional_sql_n:, candidate_limit:)
          <<~SQL.chomp
            entity_candidates AS (
              SELECT n.id, count(*) as entity_matches, sum(m.weight) as #{WEIGHT_COLUMN}
              FROM nodes n
              JOIN (
                SELECT DISTINCT ne.node_id, w.entity_id, w.weight
                FROM node_entities ne
                JOIN entity_named named ON named.member_id = ne.entity_id
                JOIN entity_weights w ON w.entity_id = named.entity_id
              ) m ON m.node_id = n.id
              WHERE n.deleted_at IS NULL
              #{additional_sql_n}
              GROUP BY n.id
              ORDER BY #{WEIGHT_COLUMN} DESC, n.id DESC
              LIMIT #{candidate_limit.to_i}
            )
          SQL
        end

        # @param entity_values [String] see #named_cte
        # @param additional_sql_n [String] see #candidates_cte
        # @param candidate_limit [Integer] see #candidates_cte
        # @return [String] entity_named, entity_weights and entity_candidates,
        #   as one entry of a WITH list
        #
        def ctes(entity_values:, additional_sql_n:, candidate_limit:)
          [named_cte(entity_values), weights_cte, candidates_cte(additional_sql_n:, candidate_limit:)].join(",\n")
        end
      end
    end
  end
end
