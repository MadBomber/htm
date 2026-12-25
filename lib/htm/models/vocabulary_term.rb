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

      dataset_module do
        # @param name [String, Symbol] a vocabulary's name
        def of(name) = where(vocabulary: name.to_s)
      end
    end
  end
end
