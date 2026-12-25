# frozen_string_literal: true

class HTM
  # Entity Lookup - from what a caller has (a name, an alias, an id, an
  # Entity, a search query) to the entities memory knows. Never creates an
  # entity and never asks an LLM.
  #
  # @example
  #   HTM::EntityLookup.find!('Dr. Chen')                    # => the entity "Alice Chen"
  #   HTM::EntityLookup.candidates('Mercury')                # => [planet, element] when the name is shared
  #   HTM::EntityLookup.named_in('what did Alice Chen say')  # => [the entity "Alice Chen"]
  #
  class EntityLookup
    # Reads a text (a search query) for the names it may hold: the phrases a
    # name or alias must equal, and whether a short name is really meant
    module Phrases
      # Longest name, in words, looked for in a text
      MAX_PHRASE_WORDS = 6
      # Words of a text that are read
      MAX_QUERY_WORDS = 64
      # What surrounds a name in running text: punctuation and a possessive ending
      EDGES = /\A[^\p{L}\p{N}]+|(?:['’]s)?[^\p{L}\p{N}]*\z/
      # What surrounds a word in a sentence without being part of a name:
      # quotes and brackets before it, a possessive ending and sentence
      # punctuation after it. Unlike EDGES it leaves "C++" and "C#" whole.
      SENTENCE_EDGES = /\A[("'“‘\[{]+|(?:['’]s)?[.,;:!?)"'”’\]}…]*\z/
      # A name shorter than this, in one word, is matched only as written
      # ("Go" is not the verb "go")
      SHORT_NAME = 4

      module_function

      # What a name or alias must equal, case ignored, to be named by a
      # text: every run of up to MAX_PHRASE_WORDS consecutive words, as
      # written and without the punctuation around it, and every short
      # piece of a run in a script written without spaces (Grams.of)
      #
      # @param text [String, nil]
      # @return [Array<String>] distinct
      #
      def of(text)
        text  = HTM::EntityText.normalize_name(text)
        words = text.split.first(MAX_QUERY_WORDS)
        (word_runs(words).flat_map { [it, it.gsub(EDGES, '')] } + Grams.of(text)).reject(&:empty?).uniq
      end

      # @param words [Array<String>]
      # @return [Array<String>] every run of 1 to MAX_PHRASE_WORDS consecutive words, joined by a space
      #
      def word_runs(words)
        words.each_index.flat_map { |start| (1..MAX_PHRASE_WORDS).map { words[start, it].join(' ') } }
      end

      # Whether a text names +label+ closely enough. A name of several
      # words, or of SHORT_NAME characters or more, is named whatever the
      # case. A shorter one-word name ("Go", "C", "IBM") must stand in the
      # text as a word of its own in exactly that case, so "where did we
      # go" does not name "Go" and "C++" does not name "C". Names in a
      # script without spaces or case are exempt.
      #
      # @param text [String] the text, normalized
      # @param label [String] a name or alias a phrase of the text equals, case ignored
      # @return [Boolean]
      #
      def as_written?(text, label)
        return true if label.length >= SHORT_NAME || label.include?(' ') || label.match?(Grams::SPACELESS_RUN)

        text.split.any? { it.gsub(SENTENCE_EDGES, '') == label }
      end
    end

    # Cuts the parts of a text in scripts written without spaces into the
    # pieces that may be names: nothing sets a name off there
    module Grams
      # A run of characters of such scripts (HTM::EntityText::SPACELESS)
      SPACELESS_RUN = /[#{HTM::EntityText::SPACELESS}]+/
      # Longest name, in characters, looked for inside a run
      MAX_GRAM = 8
      # Characters of such runs that are read
      MAX_GRAM_CHARS = 64

      module_function

      # Every piece of 1 to MAX_GRAM consecutive characters of the text's
      # runs in scripts written without spaces. Reads MAX_GRAM_CHARS
      # characters of such runs at most.
      #
      # @param text [String, nil]
      # @return [Array<String>] distinct
      #
      def of(text)
        read = text.to_s.scan(SPACELESS_RUN).join(' ')[0, MAX_GRAM_CHARS]
        read.split.flat_map { pieces(it) }.uniq
      end

      # @param run [String]
      # @return [Array<String>] every piece of 1 to MAX_GRAM consecutive characters of the run
      #
      def pieces(run)
        run.each_char.with_index.flat_map { |_char, start| (1..MAX_GRAM).map { run[start, it] } }.uniq
      end
    end

    # Names and aliases equal, case ignored, to one of the phrases bound to
    # it, each with its entity's id. PostgreSQL lower-cases both sides, as
    # the indexes do.
    LABELS_SQL = <<~SQL
      SELECT e.id, e.name AS label FROM entities e
      WHERE e.deleted_at IS NULL AND IN_NAMESPACE(e) AND lower(e.name) IN (SELECT lower(phrase) FROM unnest(:phrases) AS phrase)
      UNION ALL
      SELECT a.entity_id, a.alias FROM entity_aliases a JOIN entities e ON e.id = a.entity_id
      WHERE IN_NAMESPACE(e) AND lower(a.alias) IN (SELECT lower(phrase) FROM unnest(:phrases) AS phrase)
    SQL

    # Each node's entities, resolved through merges to the entity standing
    # for them; soft-deleted entities are left out
    BY_NODE_SQL = <<~SQL
      WITH RECURSIVE chain(node_id, entity_id, depth) AS (
        SELECT node_id, entity_id, 0 FROM node_entities WHERE node_id IN ?
        UNION
        SELECT c.node_id, e.merged_into_id, c.depth + 1
        FROM chain c JOIN entities e ON e.id = c.entity_id
        WHERE e.merged_into_id IS NOT NULL AND c.depth < 50
      )
      SELECT DISTINCT c.node_id, e.id, e.name, e.entity_type AS type
      FROM chain c JOIN entities e ON e.id = c.entity_id
      WHERE e.merged_into_id IS NULL AND e.deleted_at IS NULL AND IN_NAMESPACE(e)
      ORDER BY c.node_id, e.name, e.id
    SQL

    class << self
      # The entities a reference stands for (see #candidates)
      #
      # @param ref [HTM::Models::Entity, Integer, String] an entity, an id or a name or alias
      # @param type [String, Symbol, Array, nil] entity type(s) a name is looked up in
      # @return [Array<HTM::Models::Entity>]
      #
      def candidates(...) = new(...).candidates

      # The one entity a reference stands for (see #entity)
      #
      # @return [HTM::Models::Entity, nil] nil when unknown or shared by several entities
      #
      def find(...) = new(...).entity

      # The one entity a reference stands for, or an error saying why not (see #entity!)
      #
      # @return [HTM::Models::Entity]
      # @raise [HTM::NotFoundError] when no entity has that name, alias or id
      # @raise [HTM::EntityError] when several entities share the name
      #
      def find!(...) = new(...).entity!

      # The known entities a text names, by a whole-word match of their
      # names and aliases, whatever the case; a short one-word name only as
      # written (see Phrases.as_written?). One query when the text names nothing,
      # two when it does; none for a blank text.
      #
      # @param text [String, nil] e.g. a search query
      # @return [Array<HTM::Models::Entity>] canonical, distinct
      #
      def named_in(text)
        text    = HTM::EntityText.normalize_name(text)
        phrases = Phrases.of(text)
        return [] if phrases.empty?

        ids = labels(phrases).filter_map { |id, label| id if Phrases.as_written?(text, label) }.uniq
        ids.empty? ? [] : HTM::Models::Entity.standing_for(HTM::Models::Entity.with_ids(ids).all)
      end

      # The names and aliases equal to one of the phrases, case ignored
      #
      # @param phrases [Array<String>]
      # @return [Array<Array(Integer, String)>] entity id and the name or alias, one pair per match
      #
      def labels(phrases)
        HTM::Namespace.fetch(LABELS_SQL, phrases: Sequel.pg_array(phrases, :text)).select_map(%i[id label])
      end

      # The entities (canonical, as { id:, name:, type: }) each node mentions, in one query
      #
      # @param node_ids [Array<Integer>]
      # @return [Hash{Integer => Array<Hash>}] node id => its entities by name; nodes without any are left out
      #
      def by_node(node_ids)
        ids = Array(node_ids).map(&:to_i).uniq
        return {} if ids.empty?

        HTM::Namespace.fetch(BY_NODE_SQL, ids).all.group_by { it[:node_id] }.transform_values { |rows| rows.map { it.except(:node_id) } }
      end
    end

    # @param ref [HTM::Models::Entity, Integer, String] an entity, an id (also
    #   as digits in a String, when no entity has that name) or a name or alias
    # @param type [String, Symbol, Array, nil] entity type(s) a name is looked up in
    #
    def initialize(ref, type: nil)
      @ref  = ref
      @type = type
    end

    # The entities the reference stands for: usually one, several when a
    # name is shared (the same name under two types), none when unknown
    #
    # @return [Array<HTM::Models::Entity>] canonical, distinct, not soft-deleted
    #
    def candidates
      model = HTM::Models::Entity
      case @ref
      when model   then HTM::Namespace.current.include?(@ref.namespace) ? model.standing_for([@ref]) : []
      when Integer then by_id(@ref)
      else by_text(HTM::EntityText.normalize_name(@ref))
      end
    end

    # @return [HTM::Models::Entity, nil] the one entity the reference stands
    #   for; nil when unknown or shared by several entities
    #
    def entity
      found, *others = candidates
      found if others.empty?
    end

    # @return [HTM::Models::Entity] the one entity the reference stands for
    # @raise [HTM::NotFoundError] when no entity has that name, alias or id
    # @raise [HTM::EntityError] when several entities share the name
    #
    def entity!
      found, *others = candidates
      shown = @ref.inspect
      raise HTM::NotFoundError, "Entity not found: #{shown}" unless found
      return found if others.empty?

      listed = [found, *others].map { "#{it.entity_type} ##{it.id}" }.join(', ')
      raise HTM::EntityError, "#{shown} names #{others.size + 1} entities (#{listed}); name one by its id"
    end

    private

    def by_id(id) = HTM::Models::Entity.standing_for(HTM::Models::Entity.with_ids([id]).all)

    # The entities named +text+ (the first lookup tier with any), else those
    # with that identifier ("HGNC:4984"), else the entity whose id the text is
    def by_text(text)
      return [] if text.empty?

      model = HTM::Models::Entity
      scope = @type ? model.of_type(@type) : model.dataset
      tiers = model.lookup_tiers(scope, text)
      tiers << scope.with_identifier(text) if text.include?(':')
      named = tiers.lazy.map { model.standing_for(it.all) }.find(&:any?)
      named || (text.match?(/\A\d+\z/) ? by_id(text.to_i) : [])
    end

    # The lookup for free text (a topic, a query): only names, aliases and
    # entity records are looked up. A number is a word there ("2024"), never
    # an entity id.
    #
    # @example
    #   HTM::EntityLookup::ByName.find('2024')   # => nil unless an entity is named "2024"
    #
    class ByName < EntityLookup
      private

      # No entity is named by its id
      def by_id(_id) = []
    end
  end
end
