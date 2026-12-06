# frozen_string_literal: true

class HTM
  module Robots
    module Teams
      # Keeps one record per real-world entity: merges the records that
      # name the same person, organization, place, product or event.
      #
      # Candidates are pairs of entities of one type, each standing for
      # itself, with two names or aliases that pg_trgm finds similar
      # (entity_curator.min_similarity) or of which one is contained in the
      # other (HTM::Robots::EntityNames.contained?: "Acme" in "Acme Inc",
      # "Dr. Chen" and "A. Chen" in "Alice Chen"). Sharing a word is not
      # enough: "Alice Chen" and "Bob Chen" are not a candidate pair.
      # A pair whose names are obviously the same
      # (HTM::Robots::EntityNames.obvious_rule) is merged without an LLM
      # call, the less mentioned record into the more mentioned one, unless
      # the two already answer to names that are obviously different
      # (.family_conflict?: "Acme Inc" and "Acme Ltd" must not meet in
      # "Acme"); every other pair goes to a robot. Merges only set
      # merged_into_id, so HTM::Models::Entity#unmerge! undoes one.
      #
      # A reviewed pair is stamped in the metadata of its lower-id entity
      # (Actions::EntityPair#stamp) and is not examined again, whatever was
      # decided, so an undone merge stays undone.
      class EntityCurator < Team
        SLUG = 'entity_curator'

        SYSTEM_PROMPT = <<~TEXT.strip
          You curate the named entities of a memory store: people, organizations,
          places, products and events. Each real-world thing must have exactly one
          entity record. Two records are the same entity only when they name the same
          real-world thing: a name with and without a title, an abbreviation, a legal
          suffix, a spelling variant or a nickname. Merge such records into the one
          with the fuller, more conventional name; prefer the one mentioned more.
          Different things with similar names (two people who share a surname, a
          company and its product, a parent company and a subsidiary, two places with
          one name) must stay separate: say so with keep_entities_separate.
          Judge by the memories shown for each record. When they do not make it clear,
          keep the records separate: a wrong merge mixes up two identities.
        TEXT

        # One name contained in the other, as EntityNames.contained? has it:
        # a shared word, and one name's words all words or initials of the other's
        CONTAINED_SQL = '(a.key && b.key AND (a.key <@ b.reach OR b.key <@ a.reach))'

        # Pairs of entities of one type with similar or contained names that
        # the team has not reviewed: contained names first, then the most
        # similar. Each name and alias is folded as EntityNames.fold does and
        # loses what EntityNames::IGNORED lists for its type; key holds its
        # words, reach its words and their initials.
        # Binds: :team, :ignored (JSON), :min_similarity, :limit.
        PAIRS_SQL = <<~SQL.freeze
          WITH labels AS (
            SELECT e.id, e.entity_type, e.metadata, e.name, e.name AS label
            FROM entities e
            WHERE e.deleted_at IS NULL AND e.merged_into_id IS NULL
            UNION ALL
            SELECT e.id, e.entity_type, e.metadata, e.name, al.alias AS label
            FROM entities e
            JOIN entity_aliases al ON al.entity_id = e.id
            WHERE e.deleted_at IS NULL AND e.merged_into_id IS NULL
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
          )
          SELECT a.id AS a, b.id AS b, a.entity_type AS type, a.name AS a_name, b.name AS b_name,
                 MAX(similarity(a.label, b.label)) AS similarity,
                 bool_or(#{CONTAINED_SQL}) AS contained
          FROM names a
          JOIN names b ON b.entity_type = a.entity_type AND a.id < b.id
          WHERE NOT COALESCE(jsonb_exists(a.metadata->'robot_review'->:team, b.id::text), false)
            AND (similarity(a.label, b.label) >= :min_similarity OR #{CONTAINED_SQL})
          GROUP BY a.id, b.id, a.entity_type, a.name, b.name
          ORDER BY contained DESC, similarity DESC, a.id, b.id
          LIMIT :limit
        SQL

        # The rule by which a pair's names are obviously the same entity
        #
        # @param pair [Hash] :a_name, :b_name and :type, as #pending returns
        # @return [Symbol, nil] see HTM::Robots::EntityNames.obvious_rule
        def self.obvious_rule(pair)
          EntityNames.obvious_rule(pair[:a_name], pair[:b_name], type: pair[:type])
        end

        # Whether the two entities already answer to names that are obviously
        # different entities (EntityNames.families_conflict?): every name and
        # alias of each, and of what was merged into each, is compared. Two
        # legal forms must not meet in the bare name: with "Acme Inc" merged
        # into "Acme", "Acme Ltd" is no longer obviously "Acme".
        #
        # @param pair [Hash] :a, :b and :type, as #pending returns
        # @return [Boolean]
        def self.family_conflict?(pair)
          mine, others = pair.values_at(:a, :b).map { HTM::Models::Entity.family_names(it) }
          EntityNames.families_conflict?(mine, others, type: pair[:type])
        end

        # Which of two entities an obvious merge keeps: the one mentioned
        # more, the older one when they are mentioned equally
        #
        # @param entities [Array<HTM::Models::Entity>]
        # @return [Array<HTM::Models::Entity>] the one to keep first
        def self.keep_first(entities) = entities.sort_by { [-it.mention_count, it.id] }

        # @return [Hash, nil] the pair being handled right now (as #pending
        #   returned it); nil between cases
        attr_reader :current_case

        def tool_classes = [Tools::MergeEntities, Tools::AliasEntity, Tools::KeepEntitiesSeparate]

        # How a pair's names compare, as the robot is told
        #
        # @param pair [Hash] :similarity and :contained, as #pending returns
        # @return [String]
        def self.likeness(pair)
          similarity = "name similarity #{pair[:similarity].to_f.round(2)}"
          pair[:contained] ? "#{similarity}; one name is contained in the other" : similarity
        end

        # @return [Array<Hash>] :a and :b (entity ids, a < b), :type, :a_name, :b_name,
        #   :similarity (the best of their names and aliases), :contained (Boolean)
        def pending(limit)
          HTM.db.fetch(PAIRS_SQL, team: slug, ignored: EntityNames::IGNORED.to_json,
                                  min_similarity: setting(:min_similarity).to_f, limit: limit.to_i).all
        end

        # Refuses entities a robot was not asked about: its tools may act
        # only on the two entities of the case it was briefed on
        #
        # @param entity_ids [Array<Integer>] the ids a tool was called with
        # @return [nil]
        # @raise [ArgumentError] when one is not an entity of the current case
        def within_case!(entity_ids)
          pair = current_case or return
          allowed = pair.values_at(:a, :b)
          strangers = Array(entity_ids).map(&:to_i) - allowed
          return if strangers.empty?

          raise ArgumentError, "entity #{strangers.join(', ')} is not part of this case; act only on entities #{allowed.join(' and ')}"
        end

        # Called by the merge tool: refuses a merge that would join names the
        # obvious rules say are different entities, such as "Acme Inc" (merged
        # into "Acme") and "Acme Ltd" (see .family_conflict?)
        #
        # @param from_id [Integer]
        # @param into_id [Integer]
        # @return [nil]
        # @raise [ArgumentError] when the two families' names conflict
        def mergeable!(from_id, into_id)
          target = into_id.to_i
          pair = { a: from_id.to_i, b: target, type: HTM::Models::Entity.first(id: target)&.entity_type }
          return unless pair[:type] && self.class.family_conflict?(pair)

          raise ArgumentError, 'merging these would join names that are different entities ' \
                               '(such as two legal forms or two titled surnames); keep them separate'
        end

        def brief(pair)
          type, *ids = pair.values_at(:type, :a, :b)
          <<~TEXT
            Are these two #{type} records the same real-world #{type}? (#{self.class.likeness(pair)})

            #{entity_lines(ids)}
          TEXT
        end

        private

        # Handles a pair as the current case, so that the tools know which
        # two entities the robot was asked about
        def handle(pair)
          @current_case = pair
          super
        ensure
          @current_case = nil
        end

        # A pair whose names are obviously the same needs no robot, unless
        # merging it would join names that are obviously different
        def robot_case?(pair)
          curator = self.class
          curator.obvious_rule(pair).nil? || curator.family_conflict?(pair)
        end

        # Merges an obvious pair, the less mentioned entity into the other
        def settle(pair)
          curator = self.class
          keep, drop = curator.keep_first(HTM::Models::Entity.canonical.with_ids(pair.values_at(:a, :b)).all)
          return unless drop

          merged = Actions.merge_entities(from_id: drop.id, into_id: keep.id)
          record(:merge_entities, merged.merge(rule: curator.obvious_rule(pair)))
        end

        def mark_reviewed(pair) = Actions::EntityPair.of(pair.values_at(:a, :b)).stamp(slug)

        # The entities with +ids+ as the robot reads them (see EntityBrief)
        def entity_lines(ids) = EntityBrief.lines(ids)
      end
    end
  end
end
