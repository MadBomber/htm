# frozen_string_literal: true

class HTM
  module Models
    # VocabularyTerm: one term of an imported taxonomy (see HTM::Vocabulary)
    #
    # path is the term's one tag name. extra_paths are the tag names of its
    # other positions in the taxonomy, names its label and synonyms as they
    # are compared with a text (HTM::Domain::Slug.fold).
    class VocabularyTerm < Sequel::Model(:vocabulary_terms)
      one_to_many :tags, class: 'HTM::Models::Tag', key: :vocabulary_term_id

      plugin :validation_helpers
      plugin :timestamps, update_on_create: true

      def validate
        super
        validates_presence %i[vocabulary external_id label path]
      end

      # Record that this term's tag stands for it, unless it already stands for a term
      #
      # @return [Integer] tags changed
      def claim_tag = HTM::Models::Tag.where(name: path, vocabulary_term_id: nil).update(vocabulary_term_id: id)

      dataset_module do
        # @param name [String, Symbol] a vocabulary's name
        def of(name) = where(vocabulary: name.to_s)

        # A vocabulary's terms without those a profile rules out
        # (the parts of an HTM::Domain::TagSource)
        #
        # @param name [String]
        # @param max_depth [Integer, nil]
        # @param stop [Array<String>] labels and identifiers
        # @return [Sequel::Dataset]
        def offered(name:, max_depth: nil, stop: [])
          depth  = max_depth ? Sequel.lit("cardinality(string_to_array(path, ':')) <= ?", max_depth) : true
          terms  = of(name).where(depth)
          folded = stop.map { HTM::Domain::Slug.fold(it) }
          folded.empty? ? terms : terms.exclude(external_id: stop).exclude(Sequel.lit('names[1]') => folded)
        end

        # The term a heading names: by identifier, else by label, else by synonym
        #
        # @param text [String]
        # @return [VocabularyTerm, nil]
        def titled(text)
          name = HTM::Domain::Slug.fold(text)
          first(external_id: text.strip) ||
            where(Sequel.lit('names @> ARRAY[?]::text[]', name)).order(Sequel.lit('names[1] = ? DESC', name), :path).first
        end

        # The terms with one of the phrases as a name. Each phrase is looked
        # up in the index by itself: for "names && phrases" PostgreSQL expects
        # half the table to match and reads all of it.
        #
        # @param phrases [Array<String>] as names are stored
        # @return [Sequel::Dataset]
        def named_in(phrases)
          where(Sequel.lit(<<~SQL, Sequel.pg_array(phrases, :text)))
            id IN (SELECT hit.id FROM unnest(?) AS phrase(name)
                   CROSS JOIN LATERAL (SELECT id FROM vocabulary_terms named WHERE named.names @> ARRAY[phrase.name] OFFSET 0) hit)
          SQL
        end

        # The terms whose label has no word that +text+ lacks, whatever the
        # form and order of the words, those with the most words first
        #
        # @param text [String]
        # @return [Sequel::Dataset]
        def worded_in(text)
          label = "to_tsvector('english', label)"
          where(Sequel.lit("#{label} @@ (SELECT replace(plainto_tsquery('english', ?)::text, '&', '|')::tsquery)", text))
            .where(Sequel.lit("tsvector_to_array(#{label}) <@ (SELECT tsvector_to_array(to_tsvector('english', ?)))", text))
            .order(Sequel.lit("length(#{label}) DESC"), :path)
        end
      end
    end
  end
end
