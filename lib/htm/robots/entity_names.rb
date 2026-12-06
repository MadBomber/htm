# frozen_string_literal: true

class HTM
  module Robots
    # Tells, from two entity names alone, whether they obviously name the
    # same thing. The entity curator merges such pairs without asking an
    # LLM; everything else goes to a robot. No database, no LLM.
    #
    # The rules are few and strict on purpose: a pair no rule matches is
    # only sent to a robot, while a pair a rule matches is merged unseen.
    #
    # @example
    #   HTM::Robots::EntityNames.obvious_rule('Dr. Alice Chen', 'Alice Chen', type: 'person')   # => :honorific
    #   HTM::Robots::EntityNames.obvious_rule('Acme Corp', 'Acme', type: 'organization')        # => :legal_suffix
    #   HTM::Robots::EntityNames.obvious_rule('Alice Chen', 'Alice Chan', type: 'person')       # => nil
    #
    module EntityNames
      # Titles that may come before a person's name
      HONORIFICS = %w[dr mr mrs ms miss mx prof professor sir dame rev reverend].freeze

      # Words that end an organization's name with its legal form, each with
      # the one spelling its variants are compared as
      LEGAL_FORMS = {
        'inc' => 'inc', 'incorporated' => 'inc', 'corp' => 'corp', 'corporation' => 'corp',
        'co' => 'co', 'company' => 'co', 'ltd' => 'ltd', 'limited' => 'ltd',
        'llc' => 'llc', 'llp' => 'llp', 'plc' => 'plc', 'gmbh' => 'gmbh', 'ag' => 'ag',
        'sa' => 'sa', 'bv' => 'bv', 'nv' => 'nv', 'pty' => 'pty'
      }.freeze

      # What a name is compared without when looking for duplicates, by
      # entity type: a person's leading titles, the legal form that ends an
      # organization's name. POSIX regular expressions for a folded name,
      # read alike by Ruby and PostgreSQL (the entity curator's SQL).
      IGNORED = {
        'person'       => "^((#{HONORIFICS.join('|')})( |$))+",
        'organization' => " (#{LEGAL_FORMS.keys.join('|')})$"
      }.freeze

      # Two names of entities of one type, and the ways they can be the same
      Pair = Data.define(:first, :second) do
        # Whether the names differ only in case, spacing, periods, commas,
        # apostrophes, or a hyphen where the other has a space. Any other
        # symbol is part of the name: "C" is not "C++" or "C#".
        def same_spelling?
          spelled = EntityNames.spelling(first)
          spelled.match?(/[\p{L}\p{N}]/) && spelled == EntityNames.spelling(second)
        end

        # Whether both names carry the same symbols (see EntityNames.symbols).
        # Folding drops every symbol, so no rule may call two names the same
        # unless this holds.
        def same_symbols? = EntityNames.symbols(first) == EntityNames.symbols(second)

        # Whether the names are two people's: one surname under two
        # different titles ("Mr. Chen" and "Mrs. Chen")
        def different_titles?
          titles, bare             = EntityNames.titled(first)
          other_titles, other_bare = EntityNames.titled(second)
          bare.size == 1 && bare == other_bare && [titles, other_titles].none?(&:empty?) && titles != other_titles
        end

        # Whether the names are two organizations': one name under two
        # different legal forms ("Acme Inc" and "Acme Ltd")
        def different_forms?
          stem, form             = EntityNames.organization(first)
          other_stem, other_form = EntityNames.organization(second)
          stem == other_stem && [form, other_form].compact.uniq.size == 2
        end

        # Whether the names are one person's, with and without a title, or
        # with two titles ("Dr. Alice Chen" is "Alice Chen" and "Mr Alice
        # Chen"). A title and one word do not identify a person: "Mr. Chen"
        # is not obviously "Mrs. Chen", "Dr. Chen" or "Chen".
        def same_person?
          bare = EntityNames.without_honorifics(first)
          bare.size > 1 && bare == EntityNames.without_honorifics(second)
        end

        # Whether the names are one organization's: the same name, where one
        # leaves out the legal form or both give the same one ("Acme Corp" is
        # "Acme" and "Acme Corporation", but "Acme Inc" is not "Acme Ltd")
        def same_organization?
          stem, form             = EntityNames.organization(first)
          other_stem, other_form = EntityNames.organization(second)
          !stem.empty? && stem == other_stem && [form, other_form].compact.uniq.size < 2
        end

        # The first rule that says the names are the same entity
        #
        # @param type [String] the entity type both have
        # @return [Symbol, nil] a RULES key; nil too when the names differ in a symbol
        def rule(type)
          return nil unless same_symbols?

          RULES.find { |name, test| [nil, type].include?(RULE_TYPES[name]) && public_send(test) }&.first
        end

        # Whether the names are obviously two different entities of +type+:
        # one surname under two titles, one organization name under two
        # legal forms
        #
        # @param type [String] the entity type both have
        def conflict?(type)
          { 'person' => :different_titles?, 'organization' => :different_forms? }[type]&.then { public_send(it) } || false
        end
      end

      # The rules, tried in order, each with the Pair predicate it asks
      RULES = { spelling: :same_spelling?, honorific: :same_person?, legal_suffix: :same_organization? }.freeze

      # The one entity type a rule applies to; a rule not listed applies to every type
      RULE_TYPES = { honorific: 'person', legal_suffix: 'organization' }.freeze

      # How a name is spelled, apart from its letters and digits
      module Spelling
        # Punctuation a spelling may differ in: apostrophes and the periods
        # after a letter or digit vanish ("A.C.M.E.", "Inc."), commas and
        # hyphens count as spaces
        SILENT = /(?<=[\p{L}\p{N}.])\.|['’]/
        SPACING = /[,\p{Pd}[[:space:]]]+/
        # Every other character that is not a letter, a digit or a mark, and
        # a period that starts a word (".NET")
        SYMBOL = /[^\p{L}\p{N}\p{M}.'’,\p{Pd}[[:space:]]]|(?<![\p{L}\p{N}.])\./
      end

      module_function

      # The rule by which two names of one entity type are obviously the same
      #
      # @param first [String]
      # @param second [String]
      # @param type [String, Symbol] the entity type both have
      # @return [Symbol, nil] :spelling, :honorific or :legal_suffix; nil when no rule matches
      def obvious_rule(first, second, type:) = Pair.new(first:, second:).rule(type.to_s)

      # Whether any name of one entity's family conflicts with any name of
      # another's (see Pair#conflict?). Merging the two would make one entity of
      # names the rules keep apart: "Acme Inc" and "Acme Ltd" are each
      # "Acme", but not each other.
      #
      # @param mine [Array<String>] every name and alias of one entity and of what was merged into it
      # @param others [Array<String>] the same for the other entity
      # @param type [String, Symbol] the entity type both have
      def families_conflict?(mine, others, type:)
        type = type.to_s
        mine.product(others).any? { |first, second| Pair.new(first:, second:).conflict?(type) }
      end

      # A name as its spelling is compared: without case, apostrophes and
      # the periods of abbreviations, with commas, hyphens and runs of
      # whitespace as one space. Every other symbol stays.
      #
      # @param name [String]
      # @return [String]
      def spelling(name)
        name.to_s.unicode_normalize(:nfkc).downcase.gsub(Spelling::SILENT, '').gsub(Spelling::SPACING, ' ').strip
      end

      # The symbols of a name that its spelling keeps ("+", "#", "&", "*",
      # "!", ...), in order
      #
      # @param name [String]
      # @return [Array<String>]
      def symbols(name) = name.to_s.unicode_normalize(:nfkc).scan(Spelling::SYMBOL)

      # A person's name split into its leading titles and the rest
      #
      # @param name [String]
      # @return [Array(Array<String>, Array<String>)] the titles, then the other words
      def titled(name)
        bare = without_honorifics(name)
        [words(name) - bare, bare]
      end

      # A name without case and punctuation: periods and apostrophes vanish
      # ("A.C.M.E." is "acme"), any other punctuation separates words
      #
      # @param name [String]
      # @return [String]
      def fold(name)
        name.to_s.unicode_normalize(:nfkc).downcase.gsub(/[.'’]/, '').gsub(/[^\p{L}\p{N}]+/, ' ').strip
      end

      # @return [Array<String>] the words of the folded name
      def words(name) = fold(name).split

      # The words of a person's name after its leading titles
      #
      # @return [Array<String>]
      def without_honorifics(name) = words(name).drop_while { HONORIFICS.include?(it) }

      # The words two names of one type are compared by when looking for
      # duplicates: the folded name without what IGNORED lists for the type
      #
      # @param name [String]
      # @param type [String, Symbol] the entity type
      # @return [Array<String>]
      def bare_words(name, type:) = fold(name).sub(Regexp.new(IGNORED.fetch(type.to_s, '^$')), '').split

      # Whether every word of +inner+ is a word of +outer+ or, when it is a
      # single letter, the initial of one
      #
      # @param outer [Array<String>]
      # @param inner [Array<String>]
      def covers?(outer, inner) = (inner - outer - outer.map { it[0] }).empty?

      # Whether one name is contained in the other: they share a whole word
      # and the words of one are all words or initials of the other
      # ("Dr. Chen" and "A. Chen" in "Alice Chen", "Acme" in "Acme Inc").
      # Such a pair may be one entity; it is not obviously one.
      #
      # @param first [String]
      # @param second [String]
      # @param type [String, Symbol] the entity type both have
      def contained?(first, second, type:)
        mine, other = [first, second].map { bare_words(it, type:) }
        mine.intersect?(other) && (covers?(mine, other) || covers?(other, mine))
      end

      # An organization's name split from its legal form
      #
      # @param name [String]
      # @return [Array(Array<String>, String)] the name's words, and the
      #   legal form's one spelling (nil when the name does not end in one)
      def organization(name)
        *stem, last = words(name)
        form = LEGAL_FORMS[last]
        form && stem.any? ? [stem, form] : [[*stem, last].compact, nil]
      end
    end
  end
end
