# frozen_string_literal: true

require_relative 'rules'

module Atlas
  module Knowledge
    # Turns one proposition into typed triples. For each pair of entities it
    # names, it reads the wording between their mentions (Rules), decides which
    # is subject, checks the pair against negation and the cohort wording, and
    # keeps the reading only when HTM::Domain allows those two types to join by
    # that predicate.
    #
    # It takes mentions as plain data, so it is tested without a database:
    #   Mention.new(entity_id:, type:, surface:, at:)   # at: character offset
    #
    # +allows+ is injected (defaults to HTM::Domain.allows?) so a test can pass
    # its own predicate table.
    class Extractor
      # Where an entity is named in a proposition, and what type it is.
      Mention = Data.define(:entity_id, :type, :surface, :at)

      # A read relation: subject and object are entity ids.
      Triple = Data.define(:subject_id, :subject_type, :predicate, :object_id, :object_type, :negated, :cue_text)

      DEFAULT_ALLOWS = ->(subject, predicate, object) { HTM::Domain.allows?(subject, predicate, object) }

      # Entities that are controls or bare group labels, never a real subject.
      SKIP_SUBJECT = /\A(?:placebo|control|usual care|saline|vehicle|sham)\b/i

      # The most words that may sit between two mentions for a cue to still read
      # as relating them. Past this they are usually in a list or a long clause,
      # and the togetherness is better left to the untyped relation.
      MAX_GAP_WORDS = 6

      # Between-text that breaks a cohort reading: a comma or "or" (an
      # enumeration of conditions, not one having another), a second "... with"
      # cohort (two separate groups), or a word that sets the two apart rather
      # than relates them.
      NOT_PHENOTYPE = %r{,|/|\bor\b|
                        \b(?:and|or)\s+(?:people|patients|those|individuals|adults|children|women|men)\s+with\b|
                        \b(?:independent\s+of|regardless|rather\s+than|compared\s+(?:with|to)|
                            versus|vs\.?|without|exclud\w+|than|background)\b}x

      # A cohort noun right after a mention: "Down syndrome patients", the
      # adjectival form that names the base condition of the people studied.
      COHORT_AFTER = /\A[\s,]*(?:patients?|children|adults?|individuals?|people|persons?|cases?|
                                 participants?|subjects?)\b/xi

      # @param allows [#call] call(subject_type, predicate, object_type) -> Boolean
      def initialize(allows: DEFAULT_ALLOWS) = (@allows = allows)

      # Reads every triple a proposition supports.
      #
      # @param text [String] the proposition, as written
      # @param mentions [Array<Mention>] its entity mentions (any order)
      # @return [Array<Triple>] one per entity pair the wording and the domain
      #   both accept; a pair with no clear reading yields nothing
      def triples(text, mentions)
        kept = one_per_entity(mentions).sort_by { it.at || 0 }
        kept.combination(2).filter_map { |first, second| read_pair(text, first, second) }
      end

      private

      # A proposition may name one entity several times; keep its first mention.
      def one_per_entity(mentions)
        mentions.group_by(&:entity_id).map { |_id, group| group.min_by(&:at) }
      end

      # @return [Triple, nil]
      def read_pair(text, first, second)
        return nil if same_family?(first.surface, second.surface) # a name and its own sub/superstring
        return nil if comparison?(text, first, second) # "with X ... without X": a trial contrast, not a relation

        between = text[(first.at + first.surface.length)...second.at].to_s

        # A disease named as the people studied has the other disease as a
        # finding; the cohort wording settles the direction with no cue needed.
        cohort = cohort_subject(text, first, second)
        if cohort && !NOT_PHENOTYPE.match?(between.downcase) && word_count(between) <= MAX_GAP_WORDS &&
           @allows.call(cohort.type, :has_phenotype, other(cohort, first, second).type)
          object = other(cohort, first, second)
          return make(cohort, :has_phenotype, object, Rules::NEGATION.match?(between.downcase), between)
        end

        return nil if word_count(between) > MAX_GAP_WORDS # too far apart to read a cue

        Rules.read(between).each do |match|
          subject, object = match.subject == :first ? [first, second] : [second, first]
          next if SKIP_SUBJECT.match?(subject.surface)
          next unless @allows.call(subject.type, match.predicate, object.type)

          return make(subject, match.predicate, object, match.negated, between)
        end
        nil
      end

      # The disease (of a disease-disease pair) that is the population studied.
      # A mention is the population when a cohort noun sits just before it
      # ("patients with X") or just after it ("X patients"). When both diseases
      # qualify, the one in the adjectival form ("X patients") is the base
      # condition and so the subject; the one after "with" is the finding.
      #
      # @return [Mention, nil]
      def cohort_subject(text, first, second)
        return nil unless first.type == 'disease' && second.type == 'disease'

        first_after  = after_cohort?(text, first)
        second_after = after_cohort?(text, second)

        # "DiGeorge syndrome and Down syndrome patients": one trailing cohort
        # noun over two diseases joined by "and" — two base conditions studied
        # together, neither a finding of the other.
        between = text[(first.at + first.surface.length)...second.at].to_s
        return nil if second_after && between.match?(/\A[\s,]*(?:and|or|&|,)\s*\z/i)

        first_pop    = first_after || Rules.cohort?(text[0...first.at])
        second_pop   = second_after || Rules.cohort?(text[0...second.at])

        return first if first_pop && (!second_pop || (first_after && !second_after))
        return second if second_pop && (!first_pop || (second_after && !first_after))

        nil
      end

      # Is +mention+ immediately followed by a cohort noun ("DS patients")?
      def after_cohort?(text, mention) = COHORT_AFTER.match?(text[(mention.at + mention.surface.length)..].to_s)

      def other(one, first, second) = one.equal?(first) ? second : first

      # A "patients with X ... patients without X" contrast (a trial's arms or a
      # safety comparison) is not one entity having or treating another. When
      # either mention's exact surface appears after both "with" and "without",
      # the sentence is comparing groups, so the pair is left untyped.
      def comparison?(text, first, second)
        low = text.downcase
        [first, second].any? do |mention|
          name = Regexp.escape(mention.surface.downcase)
          low.match?(/\bwith\s+#{name}\b/) && low.match?(/\bwithout\s+#{name}\b/)
        end
      end


      def make(subject, predicate, object, negated, between)
        Triple.new(subject_id: subject.entity_id, subject_type: subject.type, predicate:,
                   object_id: object.entity_id, object_type: object.type, negated:, cue_text: between.strip)
      end

      def word_count(text) = text.split(/\s+/).count { !it.empty? }

      # Are the two surfaces the same thing named at two grains, e.g. "myeloid
      # leukemia" inside "myeloid leukemia of Down syndrome"? Such a pair is a
      # naming artifact, not a relation.
      def same_family?(a, b)
        x = a.downcase.strip
        y = b.downcase.strip
        return false if x == y || x.length < 4 || y.length < 4

        long, short = x.length >= y.length ? [x, y] : [y, x]
        long.include?(short) && long.split.size != short.split.size
      end
    end
  end
end
