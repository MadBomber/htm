# frozen_string_literal: true

module Atlas
  module Health
    # The numbers behind the findings, all about the namespace the articles
    # are in, except storage and namespaces. Reads only.
    class Numbers
      # @param db [Sequel::Database]
      def initialize(db = HTM.db) = @db = db

      # @return [Hash{Symbol => Object}]
      def read
        { hygiene:, identifiers:, authorities: HTM::Authority.stored, vocabulary:, coverage:, embeddings:, epistemics: count_by(:epistemic_status),
          rooted:, times: count_by(:time_source), merged: HTM::Models::Entity.merged.count, storage:, namespaces: }
      end

      def hygiene
        audit = HTM::Hygiene.audit
        secrets, noise = audit[:candidates].partition { it[:action] == :review }
        { scanned: audit[:scanned], noise: noise.size, secrets: secrets.size }
      end

      # could: entities without an identifier whose name an authority knows for one thing
      def identifiers
        entities = HTM::Models::Entity.canonical.select_map(%i[id name entity_type])
        known    = @db[:entity_identifiers].distinct.where(entity_id: entities.map(&:first)).select_map(:entity_id).to_set
        could    = entities.count { |id, name, type| !known.include?(id) && HTM::AuthorityMatch.new([name], type:).any? }
        { entities: entities.size, known: known.size, could:, records: @db[:authority_records].count }
      end

      # same: tags the model made whose last word is a MeSH term's name
      def vocabulary
        tags = @db[:tags].where(deleted_at: nil, namespace: HTM.config.namespace)
        own  = tags.where(vocabulary_term_id: nil).select_map(:name)
        names = @db.fetch("SELECT DISTINCT lower(name) AS name FROM vocabulary_terms, unnest(names || label) AS name").select_map(:name).to_set
        { own: own.size, same: own.count { names.include?(it.split(':').last.tr('-', ' ')) }, terms: @db[:vocabulary_terms].count,
          mesh: tags.exclude(vocabulary_term_id: nil).count }
      end

      # @return [Array<Hash>] what articles and propositions have: { id:, name:, articles: { have:, of: }, propositions: { have:, of: } }
      def coverage
        rows = @db.fetch(<<~SQL, HTM.config.namespace).to_hash(:kind)
          SELECT CASE epistemic_status WHEN 'extracted' THEN 'propositions' ELSE 'articles' END AS kind, count(*) AS every,
                 count(embedding) AS embedding,
                 count(*) FILTER (WHERE EXISTS (SELECT 1 FROM node_tags t WHERE t.node_id = n.id AND t.deleted_at IS NULL)) AS tags,
                 count(*) FILTER (WHERE EXISTS (SELECT 1 FROM node_tags t JOIN tags g ON g.id = t.tag_id AND g.vocabulary_term_id IS NOT NULL
                                                WHERE t.node_id = n.id AND t.deleted_at IS NULL)) AS mesh,
                 count(*) FILTER (WHERE EXISTS (SELECT 1 FROM node_entities e WHERE e.node_id = n.id)) AS entities,
                 count(*) FILTER (WHERE EXISTS (SELECT 1 FROM node_relationships r WHERE r.source_id = n.id)) AS related
          FROM nodes n
          WHERE n.deleted_at IS NULL AND n.namespace = ? AND n.epistemic_status IN ('asserted', 'extracted')
          GROUP BY 1
        SQL
        COVERED.map do |id, name|
          { id: id.to_s, name:, **%i[articles propositions].to_h { |kind| [kind, rows[kind.to_s]&.then { { have: it[id], of: it[:every] } } || { have: 0, of: 0 }] } }
        end
      end

      COVERED = { embedding: 'A vector', related: 'Links to memories like it', tags: 'Tags', mesh: 'MeSH terms', entities: 'Entities' }.freeze

      def embeddings
        profiles = @db.fetch(<<~SQL, HTM.config.namespace).all
          SELECT metadata->'enrichment'->'embedding'->>'model' AS model, metadata->'enrichment'->'embedding'->>'prefix' AS prefix, count(*) AS count
          FROM nodes WHERE deleted_at IS NULL AND embedding IS NOT NULL AND namespace = ? GROUP BY 1, 2 ORDER BY 3 DESC
        SQL
        { with: profiles.sum { it[:count] }, stale: HTM::EmbeddingProfile.stale.count, profiles: }
      end

      # Propositions whose article is still there
      def rooted
        @db.get(Sequel.lit(<<~SQL, HTM.config.namespace))
          (SELECT count(DISTINCT p.id) FROM nodes p JOIN node_links l ON l.from_node_id = p.id AND l.kind = 'derived_from'
           JOIN nodes a ON a.id = l.to_node_id AND a.deleted_at IS NULL
           WHERE p.epistemic_status = 'extracted' AND p.deleted_at IS NULL AND p.namespace = ?)
        SQL
      end

      # @return [Array<Hash>] the tables and what they weigh, heaviest first
      def storage
        rows = @db.fetch(<<~SQL).all
          SELECT relname AS name, pg_total_relation_size(relid) AS bytes, pg_indexes_size(relid) AS indexes FROM pg_stat_user_tables ORDER BY 2 DESC
        SQL
        rows.group_by { |row| TABLES.find { |_, names| names.include?(row[:name]) }&.first || 'Everything else' }
            .map { |name, list| { name:, bytes: list.sum { it[:bytes] }, indexes: list.sum { it[:indexes] } } }.sort_by { -it[:bytes] }
      end

      TABLES = { 'Memories and their vectors' => %w[nodes], 'Links between memories' => %w[node_relationships node_links], 'MeSH terms' => %w[vocabulary_terms],
                 'Lists of genes, diseases and more' => %w[authority_records entity_identifiers], 'Tags' => %w[tags node_tags],
                 'Entities' => %w[entities entity_aliases node_entities profile_entries], 'Recalls' => %w[recall_logs robot_nodes robots] }.freeze

      # @return [Array<Hash>] { name:, memories:, forgotten: }
      def namespaces
        @db[:nodes].select_group(:namespace).select_append { [count(:id).as(:all), count(:deleted_at).as(:forgotten)] }.order(Sequel.desc(:all)).all
                   .map { { name: it[:namespace], memories: it[:all] - it[:forgotten], forgotten: it[:forgotten] } }
      end

      private

      def count_by(column)
        @db[:nodes].where(deleted_at: nil, namespace: HTM.config.namespace).group_and_count(column).to_hash(column, :count)
      end
    end
  end
end
