# frozen_string_literal: true

class HTM
  module Robots
    module Teams
      # Keeps the tag hierarchy free of near-duplicates: plurals, spelling
      # variants and the same concept filed under two parents.
      #
      # Candidates are pairs of active tags whose names pg_trgm finds similar.
      # Tags have no metadata column, so reviewed pairs are remembered for the
      # life of the process.
      class TagCurator < Team
        SLUG = 'tag_curator'

        def initialize(...)
          super
          @reviewed = Set.new
        end

        SYSTEM_PROMPT = <<~TEXT.strip
          You curate a hierarchical tag taxonomy. Tags are lowercase, hyphenated,
          singular, and colon-separated from broad to specific (domain:category:term).
          Each concept must have exactly one canonical tag.
          Merge two tags only when they name the same concept (a plural, a spelling
          variant, an abbreviation, or the same term filed under two parents). Merge
          into the clearer, more conventional, singular name; prefer the one used more.
          Tags for different concepts that merely look alike must stay separate.
        TEXT

        def tool_classes = [Tools::MergeTags]

        def pending(limit)
          similar_pairs(limit * 4).reject { @reviewed.include?(self.class.pair_key(it)) }.first(limit)
        end

        def brief(pair)
          <<~TEXT
            Are these two tags the same concept?

            #{HTM::Material.mark(pair.values_at(:a, :b).map { tag_line(it) }.join("\n"))}
          TEXT
        end

        # The same key for a pair whichever way round its tags come
        def self.pair_key(pair) = pair.values_at(:a, :b).sort.join('|')

        private

        def mark_reviewed(pair) = @reviewed << self.class.pair_key(pair)

        # Reserved tags begin alike, so thousands of them would be millions of pairs
        def similar_pairs(limit)
          own = %w[a b].map { "NOT #{HTM::ReservedTags.sql(it)}" }.join(' AND ')
          HTM::Namespace.fetch(<<~SQL, setting(:min_similarity).to_f, limit).all
            SELECT a.name AS a, b.name AS b, similarity(a.name, b.name) AS similarity
            FROM tags a
            JOIN tags b ON a.id < b.id
            WHERE a.deleted_at IS NULL AND b.deleted_at IS NULL AND IN_NAMESPACE(a) AND IN_NAMESPACE(b)
              AND (a.vocabulary_term_id IS NULL OR b.vocabulary_term_id IS NULL)
              AND #{own}
              AND similarity(a.name, b.name) >= ?
              AND b.name NOT LIKE a.name || ':%'
              AND a.name NOT LIKE b.name || ':%'
            ORDER BY similarity DESC
            LIMIT ?
          SQL
        end

        def tag_line(name)
          tag     = HTM::Models::Tag.first(name: name)
          samples = tag ? tag.nodes_dataset.limit(2).select_map(:content) : []
          example = samples.map { "\"#{NodeBrief.excerpt(it, 160)}\"" }.join('; ')
          "- #{name} (used by #{tag&.usage_count.to_i} memories) e.g. #{example}"
        end
      end
    end
  end
end
