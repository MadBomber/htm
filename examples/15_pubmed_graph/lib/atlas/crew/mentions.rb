# frozen_string_literal: true

require_relative 'text'

module Atlas
  module Crew
    # Which articles are about something, counted without a search: a word
    # search finds the best few memories, this finds all of them.
    #
    # An article is about "exercise" when its title or abstract has the word, or
    # when one of its entities or tags does ("exercise therapy").
    class Mentions
      # The kinds of entity a question can ask for, and what they are called
      TYPES = { 'disease' => 'diseases', 'chemical' => 'drugs and chemicals', 'gene' => 'genes and proteins', 'biological_process' => 'processes and procedures',
                'anatomy' => 'parts of the body', 'cell_type' => 'cell types', 'variant' => 'variants', 'species' => 'species' }.freeze

      def initialize(data) = @data = data

      # @param about [String, nil] nil or blank: all articles
      # @return [Array<Dataset::Article>] in the order of their dates
      def articles(about = nil)
        words = Text.words(about)
        found = words.empty? ? @data.articles : @data.articles.select { |article| words.all? { haystack(article).include?(it) } }
        found.sort_by { [it.date.to_s, it.id] }
      end

      # The entities in the articles about something, those in the most articles first
      #
      # @param about [String, nil]
      # @param type [String, nil] one of TYPES
      # @param limit [Integer, nil] nil: all
      # @return [Array<Hash>] entity:, article_ids:, share: of its own articles that are about it
      def entities(about = nil, type: nil, limit: nil)
        ids   = articles(about).map(&:id)
        words = Text.words(about)
        all   = @data.entities.filter_map do |entity|
          next if type && entity.type != type
          next if words.any? && (words - Text.words(entity.name)).empty?

          both = entity.article_ids & ids
          { entity:, article_ids: both, share: both.size.fdiv(entity.article_ids.size) } if both.any?
        end.sort_by { [-it[:article_ids].size, -it[:share], it[:entity].name] }
        limit ? all.first(limit) : all
      end

      # The proposition of an entity that says most about something
      #
      # @return [Dataset::Proposition, nil]
      def fact(entity, about, article_ids)
        facts = entity.proposition_ids.map { @data.proposition(it) }.select { article_ids.include?(it.article_id) }
        facts.max_by { [Text.shared(it.text, about), it.text.size, -it.id] }
      end

      # The entity a name stands for; of several, the one in the most articles.
      # When none has the name, one with all of its words: "gemtuzumab" finds "gemtuzumab ozogamicin".
      #
      # @return [Dataset::Entity, nil]
      def entity(name)
        wanted = Text.words(name)
        return if wanted.empty?

        named = @data.entities.to_h { |entity| [entity, [entity.name, *entity.aliases].map { Text.words(it) }] }
        found = named.select { |_, names| names.include?(wanted) }
        found = named.select { |_, names| names.any? { (wanted - it).empty? } } if found.empty?
        found.keys.max_by { it.article_ids.size }
      end

      private

      def haystack(article)
        (@haystacks ||= {})[article.id] ||=
          Text.words([article.title, article.abstract, *article.entity_ids.filter_map { @data.entity(it)&.name },
                      *article.tag_ids.filter_map { @data.tag(it)&.label }].join(' ')).to_h { [it, true] }
      end
    end
  end
end
