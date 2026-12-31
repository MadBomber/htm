# frozen_string_literal: true

module Atlas
  module Knowledge
    # Reads a predicate from the wording between two entity mentions. No model:
    # a cue phrase and its direction decide the predicate, and HTM::Domain says
    # whether the two types may join by it (checked by the Extractor, not here).
    #
    # A rule is tried in order; the first whose cue is found in the text between
    # the two mentions (and whose direction the Extractor can satisfy) wins.
    # Direction is which mention is the subject: :forward means the earlier one,
    # :reverse the later one. The same cue list serves both orders of a pair, so
    # "X treats Y" and "treatment of Y with X" both read as treats(X, Y).
    #
    # These methods take plain strings and are tested without a database.
    module Rules
      # One candidate reading of a pair: a predicate, which mention is subject,
      # and whether the sentence denies it.
      Match = Data.define(:predicate, :subject, :negated) # subject: :first | :second

      # A cue and the direction it implies, tested against the between-text.
      Cue = Data.define(:predicate, :direction, :pattern) # direction: :forward | :reverse

      # Words that flip a cue to a denial when they sit in the between-text.
      NEGATION = /\b(?:no|not|n't|without|neither|nor|fail(?:s|ed)?|lack(?:s|ing|ed)?|
                     absence|unrelated|unlikely|did\s+not|does\s+not|was\s+not|were\s+not|
                     insufficient|unchanged|unaffected|unable)\b/x

      # Cohort wording: a disease named as the people studied, not as a finding.
      # The disease after such a phrase is the one the sentence is "about".
      COHORT = /\b(?:patients?|children|adults?|individuals?|people|persons?|women|men|
                    infants?|subjects?|participants?|cases?|mice|models?|population|
                    newborns?|youth|toddlers?|girls?|boys?|volunteers?)\b
                 [\s,]*(?:with|and|who\s+had)\s+\z/xi

      # In priority order: a surer cue beats a vaguer one for the same pair.
      CUES = [
        # causes: the subject brings the disease about
        Cue.new(:causes, :forward, /\A\W*(?:caus\w*|induc\w*|triggers?|brings?\s+about|
                                       leads?\s+to|lead\s+to|result\w*\s+in|responsible\s+for|
                                       gives?\s+rise\s+to)\b/x),
        Cue.new(:causes, :reverse, /\b(?:caused\s+by|due\s+to|induced\s+by|results?\s+from|
                                      resulting\s+from|attributable\s+to|secondary\s+to|
                                      driven\s+by|arising\s+from)\b/x),

        # predisposes_to_condition: raises the chance of the disease
        Cue.new(:predisposes_to_condition, :forward,
                /\b(?:risk\s+factor\s+for|increases?\s+the\s+risk\s+of|predispos\w*|
                    raises?\s+the\s+risk)\b/x),

        # biomarker_for: measuring the subject tells about the disease
        Cue.new(:biomarker_for, :forward,
                /\b(?:is\s+a\s+)?biomarker(?:s)?\s+(?:for|of|in)|
                    marker\s+(?:for|of)|predict\w*\s+(?:of|the)|
                    (?:is\s+|was\s+|were\s+|significantly\s+)?(?:elevated|increased|higher|raised|
                        upregulated|up-regulated|lower|reduced)\s+(?:in|among)\b/x),
        Cue.new(:biomarker_for, :reverse,
                /\b(?:had|have|has|showed|show|exhibit\w*|with)\s+(?:significantly\s+|markedly\s+)?
                    (?:elevated|increased|higher|raised|lower|reduced)\b/x),

        # gene_associated_with_condition: linked, short of causing
        Cue.new(:gene_associated_with_condition, :forward,
                /\b(?:associated\s+with|linked\s+to|candidate\s+(?:risk\s+)?(?:gene|snp)|
                    confers?\s+risk)\b/x),
        Cue.new(:gene_associated_with_condition, :reverse,
                /\b(?:associated\s+with|linked\s+to|harbou?r\w*|carries?|
                    (?:somatic\s+|germline\s+)?mutations?\s+in)\b/x),

        # treats: used against the disease or improves it
        Cue.new(:treats, :forward,
                /\b(?:treats?|treated|treatment\s+of|therapy\s+for|used\s+(?:to\s+treat|against)|
                    efficacy\s+(?:in|against|of)|improv\w*|ameliorat\w*|alleviat\w*|
                    prevent\w*|protect\w*\s+against|reduc\w*|attenuat\w*|
                    administered\b.*\btreatment\s+of|vaccine\s+(?:against|for|in)|
                    stabilis\w*\s+and\s+improv\w*)\b/x),
        Cue.new(:treats, :reverse,
                /\b(?:treated\s+with|treatment\s+with|managed\s+with|therapy\s+with|
                    received|dosed\s+with|respond\w*\s+to|salvage\s+therapy)\b/x),

        # has_phenotype: a disease shows a finding or symptom. Direction is set
        # by the cohort wording when there is one (see Extractor); these cues are
        # only the explicit ones, kept narrow so the direction is not guessed.
        Cue.new(:has_phenotype, :reverse,
                /\b(?:is\s+(?:a\s+)?(?:feature|symptom|manifestation|comorbidity|complication|
                        finding|sign|hallmark)\b|
                    common\s+in|prevalent\s+in|frequent\s+in|comorbidity\s+(?:of|in|associated))\b/x),
        Cue.new(:has_phenotype, :forward,
                /\b(?:characteri[sz]ed\s+by|manifest\w*\s+as|presents?\s+with|
                    complicated\s+by|accompanie[sd]|accompanied\s+by)\b/x),

        # regulates: raises or lowers the object's activity
        Cue.new(:regulates, :forward,
                /\b(?:regulat\w*|up-?regulat\w*|down-?regulat\w*|up-?modulat\w*|down-?modulat\w*|
                    inhibit\w*|activat\w*|suppress\w*|stimulat\w*|modulat\w*|
                    enhanc\w*|block\w*|restore\w*|phosphorylat\w*)\b/x),

        # interacts_with: the two act on or bind each other. Only strong cues:
        # being named together in one regimen ("plus", "combined with") is not an
        # interaction and was dropped.
        Cue.new(:interacts_with, :forward,
                /\b(?:binds?|bind\s+to|interacts?\s+with|synergy\s+with|
                    exhibits?\s+synergy\s+with|synergi[sz]e\w*\s+with)\b/x),

        # expressed_in: the gene is active in the tissue or cell
        Cue.new(:expressed_in, :forward,
                /\b(?:express\w*\s+in|expression\s+in|found\s+in|present\s+in|
                    enriched\s+in|localiz\w*\s+(?:to|in))\b/x),
        Cue.new(:expressed_in, :reverse,
                /\b(?:express\w*|positive\s+for)\b/x),

        # part_of: a component or a step of the object
        Cue.new(:part_of, :forward,
                /\b(?:part\s+of|component\s+of|subunit\s+of|step\s+(?:in|of)|contained\s+in)\b/x)
      ].freeze

      module_function

      # Reads the possible predicates between two mentions, best first.
      #
      # @param between [String] the text from the end of the first mention to
      #   the start of the second, as written
      # @param before [String] the text just before the first mention (for the
      #   cohort test); the last ~48 characters are enough
      # @return [Array<Match>] one per cue found, in priority order; empty when
      #   the wording supports nothing
      def read(between, before = '')
        gap = between.to_s
        low = gap.downcase
        negated = NEGATION.match?(low)
        CUES.filter_map do |cue|
          next unless cue.pattern.match?(low)

          Match.new(predicate: cue.predicate, subject: cue.direction == :forward ? :first : :second, negated:)
        end
      end

      # Is the earlier of the two mentions named as the population studied?
      # Used to point has_phenotype from the whole-patient disease to the finding.
      #
      # @param before_first [String] text before the earlier mention
      # @return [Boolean]
      def cohort?(before_first) = COHORT.match?(before_first.to_s)
    end
  end
end
