# frozen_string_literal: true

class HTM
  # Tagging from the vocabularies of the active domain profiles, when
  # tag.mode is controlled or mixed
  #
  # A vocabulary has tens of thousands of terms, far too many for a prompt.
  # So PostgreSQL first finds the few that a text may be about (candidates),
  # and the tag extractor then chooses among them.
  module TagVocabulary
    # Longest name looked for in a text, in words
    MAX_PHRASE_WORDS = 6
    # A shorter name ("as", "it") says nothing about a text
    MIN_PHRASE_LENGTH = 3
    # Rows read of a term
    COLUMNS = %i[id label path names].freeze

    # The terms a text may be about, the best first
    Shortlist = Data.define(:terms) do
      # @return [Boolean]
      def empty? = terms.empty?

      # @return [Array<String>] marked HTM::Domain::TermNames: what the tag extractor is given
      def names = terms.map { it[:path] }.extend(Domain::TermNames)

      # The terms among the extractor's answers. A small model may answer with
      # a term's label or its last level, which is taken as the term.
      #
      # @param answers [Array<String>]
      # @return [Hash{String => String}] answer => tag name
      def accept(answers) = answers.to_h { [it, tag_for(it)] }.compact

      # @param answer [String]
      # @return [String, nil]
      def tag_for(answer)
        spellings.values_at(answer.sub(/\A[-*•]\s+/, ''), Domain::Slug.level(answer)).compact.first
      end

      # @return [Hash{String => String}] what stands for a term => its tag name;
      #   a tag name before a label or a last level, a better term before a lesser one
      def spellings
        loose = terms.reverse.flat_map do |term|
          path = term[:path]
          [Domain::Slug.level(term[:label]), path[/[^:]+\z/]].map { [it, path] }
        end
        loose.to_h.merge(names.to_h { [it, it] })
      end
    end

    class << self
      # @return [Boolean] whether tags of the current namespace come from a
      #   vocabulary at all: tag.mode asks for it and the namespace's domain has one
      def enabled? = HTM.config.tag_mode != :free && sources.any?

      # @return [Array<String>] names of the active profiles' vocabularies
      def names = sources.map(&:name)

      # @param text [String] a memory or a query
      # @param limit [Integer] most terms returned
      # @return [Shortlist] first the terms whose label or synonym is in the
      #   text, the longest name first; then those whose label's words are all
      #   in it, in any form and order
      def candidates(text, limit: HTM.config.tag_candidate_limit)
        phrases = phrases(text)
        named   = by_length(allowed { it.named_in(phrases) }, phrases).first(limit)
        missing = limit - named.size
        named += worded(text, named.map { it[:id] }, missing) if missing.positive? && phrases.any?
        Shortlist.new(terms: named)
      end

      # The term a subject heading names, within the limits of the profile
      # that takes its tags from the vocabulary
      #
      # @param text [String] a label, a synonym or an identifier, also as
      #   indexers write it with a qualifier: "Down Syndrome/genetics*"
      # @param vocabulary [String]
      # @return [HTM::Models::VocabularyTerm, nil]
      def heading(text, vocabulary)
        source  = sources.find { it.name == vocabulary } || Domain::TagSource.new(name: vocabulary)
        offered = Models::VocabularyTerm.offered(**source.to_h)
        [text, text[%r{\A[^/]+}]].compact.uniq.lazy.filter_map { offered.titled(it) }.first
      end

      # Record which term each of the tags stands for
      #
      # @param tag_names [Array<String>]
      # @return [Integer] tags changed; 0 without a query when tag.mode is free
      def link(tag_names)
        return 0 if !enabled? || tag_names.empty?

        HTM::Namespace.fetch(<<~SQL, vocabularies: names, names: tag_names).update
          UPDATE tags SET vocabulary_term_id = terms.id
          FROM vocabulary_terms terms
          WHERE terms.path = tags.name AND terms.vocabulary IN :vocabularies
          AND tags.name IN :names AND tags.vocabulary_term_id IS NULL AND IN_NAMESPACE(tags)
        SQL
      end

      # @param tag_names [Array<String>]
      # @return [Array(Array<String>, Array<String>)] the terms of the active vocabularies
      #   among them, and the rest (all of them, without a query, when tag.mode is free)
      def split(tag_names)
        return [[], tag_names] if !enabled? || tag_names.empty?

        terms = Models::VocabularyTerm.where(vocabulary: names, path: tag_names).distinct.select_map(:path)
        [terms, tag_names - terms]
      end

      # The stored tags that are one of the terms or below one, also by
      # another position of the tag's term
      #
      # @param paths [Array<String>]
      # @param limit [Integer]
      # @return [Array<String>] tag names, the most general first
      def tags_under(paths, limit:)
        return [] if paths.empty?

        db     = Models::Tag.db
        wanted = db.values(paths.map { [it] }).as(:wanted, [:name])
        Models::Tag.where(db.from(wanted).where(Sequel.lit(under_sql('tags', 'wanted.name'))).select(1).exists)
                   .order(Sequel.function(:length, :name), :name).limit(limit).select_map(:name)
      end

      # SQL condition: a tag is the wanted tag or below it. With a vocabulary
      # it also is when another position of its term is: Down syndrome, filed
      # under abnormalities, is found under chromosome disorders too.
      #
      # @param tags_sql [String] the name or alias of the tags table
      # @param wanted_sql [String] SQL expression of the tag asked for
      # @return [String]
      def under_sql(tags_sql, wanted_sql)
        own = Models::Tag.under_sql("#{tags_sql}.name", wanted_sql)
        enabled? ? "(#{own} OR #{elsewhere_sql(tags_sql, Models::Tag.under_sql('extra.path', wanted_sql))})" : own
      end

      # SQL for every name a tag is found under_sql by: its own and, with a
      # vocabulary, the other positions of its term
      #
      # @param tags_sql [String] the name or alias of the tags table
      # @return [String] SQL expression, a text[]
      def positions_sql(tags_sql)
        own = "ARRAY[#{tags_sql}.name]"
        return own unless enabled?

        "(#{own} || COALESCE((SELECT terms.extra_paths FROM vocabulary_terms terms " \
          "WHERE terms.id = #{tags_sql}.vocabulary_term_id), '{}'))"
      end

      # SQL condition: another position of a tag's term meets +condition+
      #
      # @param tags_sql [String] the name or alias of the tags table
      # @param condition [String] SQL on extra.path
      # @return [String]
      def elsewhere_sql(tags_sql, condition)
        "EXISTS (SELECT 1 FROM vocabulary_terms terms CROSS JOIN LATERAL unnest(terms.extra_paths) AS extra(path) " \
          "WHERE terms.id = #{tags_sql}.vocabulary_term_id AND #{condition})"
      end

      # The phrases of a text that could be a name, as names are compared
      #
      # @param text [String]
      # @return [Array<String>] each once
      def phrases(text)
        words = Domain::Slug.fold(text).split
        (1..MAX_PHRASE_WORDS).flat_map { |size| words.each_cons(size).map { it.join(' ') } }
                             .reject { it.length < MIN_PHRASE_LENGTH }.uniq
      end

      private

      def sources = HTM::Domain.active.tag_sources

      # Terms of every active vocabulary that its profile allows
      #
      # @yieldparam terms [Sequel::Dataset] of one vocabulary
      # @yieldreturn [Sequel::Dataset]
      # @return [Array<Hash>]
      def allowed = sources.flat_map { |source| yield(Models::VocabularyTerm.offered(**source.to_h)).select(*COLUMNS).naked.all }

      # @param terms [Array<Hash>]
      # @param phrases [Array<String>] of the text
      # @return [Array<Hash>] the term with the longest name in the text first
      def by_length(terms, phrases)
        found = phrases.to_set
        terms.sort_by { |term| [-term[:names].select { found.include?(it) }.map(&:length).max, term[:path]] }
      end

      # Terms whose label's words are all in the text
      #
      # @param text [String]
      # @param taken [Array<Integer>] term ids not to return again
      # @param limit [Integer]
      # @return [Array<Hash>] the labels with the most words first
      def worded(text, taken, limit)
        rows = allowed do |terms|
          terms.exclude(id: taken).worded_in(text).limit(limit)
        end
        rows.first(limit)
      end
    end
  end
end
