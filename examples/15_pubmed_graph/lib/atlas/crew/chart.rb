# frozen_string_literal: true

require_relative 'mentions'

module Atlas
  module Crew
    # The charts the analyst can ask for. It names one of a few things to count
    # and what the articles are about; the numbers and the drawing come from here.
    #
    # by: the robot that drew it; title:, caption: in words; facts: the numbers as the writer reads them;
    # spec: Vega-Lite, with the article ids of each mark so that a click lights them up
    ALL   = %w[all everything any disease drug chemical gene treatment topic journal pubmed entity heading year].freeze
    Chart = Data.define(:number, :by, :shows, :title, :caption, :facts, :spec, :article_ids) do
      # What can be counted => what the analyst is told about it
      def self.menu
        { 'articles_by_year' => 'how many articles appeared each year', 'entities' => 'which entities of one type are in the most articles',
          'headings' => 'the most common MeSH headings', 'journals' => 'which journals published them', 'topics' => 'which topics of the memory they belong to' }
      end

      # @param shows [String] a key of .menu
      # @param about [String, nil] what the articles are about; "a vs b" or "a, b" gives a line for each, by year only
      # @param type [String, nil] of the entities: a key of Mentions::TYPES
      # @return [Chart, nil] nil when there is nothing to count
      # @raise [ArgumentError] for anything not on the menu
      def self.build(data, shows:, about: nil, type: nil, number: 1, by: 'analyst')
        raise ArgumentError, "There is no chart #{shows.inspect}. Choose one of: #{menu.keys.join(', ')}." unless menu.key?(shows)
        raise ArgumentError, "There is no entity type #{type.inspect}. Choose one of: #{Mentions::TYPES.keys.join(', ')}." if type && !Mentions::TYPES.key?(type)

        Charting.new(data, subject(about), type, number, by).public_send(shows)
      end

      # "The most common diseases" are counted in all articles, not in those with the word "disease"
      def self.subject(about)
        words = Text.words(about.to_s.tr('_', ' '))
        (words - ALL).empty? ? '' : about.to_s.strip
      end
      private_class_method :subject

      # @return [Hash] for the page
      def card = to_h.except(:facts)
    end

    # Counts, and writes Vega-Lite. See Chart.build.
    class Charting
      BLUE = '#338ced'
      # As ENTITY_TYPES in ui.js
      COLORS = { 'disease' => '#338ced', 'chemical' => '#e76624', 'gene' => '#00a888', 'biological_process' => '#d28e05',
                 'anatomy' => '#e24d8b', 'cell_type' => '#0aac23', 'variant' => '#9887ef', 'species' => '#eb6263' }.freeze
      SERIES = %w[#338ced #e76624 #00a888].freeze
      ROWS   = 12

      def inspect = "#<#{self.class}>"

      def initialize(data, about, type, number, by)
        @data     = data
        @about    = about
        @type     = type
        @number   = number
        @by       = by
        @mentions = Mentions.new(data)
      end

      def articles_by_year
        years   = @data.articles.filter_map(&:year).tally
        subject = @about.split(/\s+(?:vs\.?|versus|and)\s+|\s*[,;]\s*/i).reject(&:empty?).uniq.first(3)
        subject = [''] if subject.empty?
        groups  = subject.to_h { [it, @mentions.articles(it)] }.reject { |_, found| found.empty? }
        return if groups.empty? || years.empty?

        rows = groups.flat_map { |name, found| yearly(name, found, years) }
        chart('articles_by_year', "Articles#{" about #{groups.keys.join(' and ')}" unless groups.keys == ['']} by year", groups.values.flatten.map(&:id).uniq,
              facts: groups.map { |name, found| year_facts(name, found, rows) }.join("\n"), spec: groups.one? ? year_bars(rows) : year_lines(rows, groups.keys))
      end

      def entities
        counted = @mentions.entities(@about, type: @type)
        rows    = counted.map { { name: it[:entity].name, type: it[:entity].type.tr('_', ' '), articles: it[:article_ids].size, ids: it[:article_ids] } }
        bars('entities', Mentions::TYPES.fetch(@type, 'entities').capitalize, rows, color: COLORS.fetch(@type, '#e76624'))
      end

      def headings = bars('headings', 'MeSH headings', tally(:heading), color: '#00a888')
      def journals = bars('journals', 'Journals', tally(:journal))
      def topics   = bars('topics', 'Topics', tally(:topic))

      private

      def found  = @found ||= @mentions.articles(@about)
      def scope  = @about.empty? ? 'in the memory' : "about #{@about}"

      def tally(what)
        groups = found.each_with_object(Hash.new { |hash, key| hash[key] = [] }) { |article, all| names(article, what).each { all[it] |= [article.id] } }
        groups.sort_by { |name, ids| [-ids.size, name] }.map { |name, ids| { name:, articles: ids.size, ids: } }
      end

      def names(article, what)
        case what
        when :journal then [article.journal].compact
        when :topic   then [@data.topic(article.topic)&.name&.split(', ')&.first].compact
        else article.tag_ids.filter_map { @data.tag(it) }.select { it.mesh && Text.words(it.label) != Text.words(@about) }.map(&:label).uniq
        end
      end

      # Every year from the first to the last article, those without one too
      def yearly(name, articles, all)
        by_year = articles.group_by(&:year)
        (all.keys.min..all.keys.max).map do |year|
          ids = by_year.fetch(year, []).map(&:id)
          { year:, about: name, articles: ids.size, of: all.fetch(year, 0), ids: }
        end
      end

      # What can be said about the years is said here, so that no model has to judge a trend
      def year_facts(name, articles, rows)
        mine = rows.select { it[:about] == name }
        ["#{articles.size} of #{@data.articles.size} articles#{" (#{share(articles.size, @data.articles.size)}%) are about #{name}" unless name.empty?}.",
         trend(mine, name), extremes(mine), "All years: #{mine.map { "#{it[:year]}: #{it[:articles]}" }.join(', ')}."].compact.join(' ')
      end

      def share(count, all) = all.zero? ? 0 : (100.0 * count / all).round

      # The two halves of the time beside each other. Of a subject the share counts, since the memory has not the same number of articles for each year.
      def trend(rows, name)
        return if rows.size < 4

        early, late = rows.each_slice((rows.size / 2.0).ceil).map { |half| { years: "#{half.first[:year]} to #{half.last[:year]}", number: half.sum { it[:articles] }, of: half.sum { it[:of] } } }
        return "#{early[:years]}: #{early[:number]} articles. #{late[:years]}: #{late[:number]} articles." if name.empty?

        from, to = [early, late].map { share(it[:number], it[:of]) }
        change = to - from
        word   = change.abs < 3 ? 'stayed about the same' : (change.positive? ? 'rose' : 'fell')
        "Change: the share of articles about #{name} #{word}, from #{from}% (#{early[:number]} of the #{early[:of]} articles of #{early[:years]}) " \
          "to #{to}% (#{late[:number]} of the #{late[:of]} of #{late[:years]})."
      end

      def extremes(rows)
        return if rows.size < 4

        least, most = rows.map { it[:articles] }.minmax
        return if least == most

        "Most in one year: #{most}, in #{years_with(rows, most)}. Fewest: #{least}, in #{years_with(rows, least)}."
      end

      def years_with(rows, number) = Text.list(rows.select { it[:articles] == number }.map { it[:year] })

      # A list may be long. What is left out is said wherever the list is read.
      def bars(shows, what, all, color: BLUE)
        return if all.empty?

        rows  = all.first(ROWS)
        less  = all.size > rows.size
        which = less ? "the #{rows.size} of #{all.size} #{what.downcase} that are in the most articles" : "all #{what.downcase}"
        after = " The other #{all.size - rows.size} are in #{all[ROWS][:articles]} or fewer each and not shown." if less
        chart(shows, "#{what} in articles #{scope}", found.map(&:id),
              facts: "In the #{Text.plural(found.size, 'article')} #{scope}, #{which}, with the number of articles: #{rows.map { "#{it[:name]} (#{it[:articles]})" }.join(', ')}.#{after}",
              spec: bar_spec(rows, color), shown: ("The #{rows.size} in the most articles, of #{all.size}." if less))
      end

      def chart(shows, title, article_ids, facts:, spec:, shown: nil)
        Chart.new(number: @number, by: @by, shows:, title:, facts:, spec:, article_ids:,
                  caption: [shown, "Counted in this memory: #{article_ids.size} of its #{@data.articles.size} articles#{', by title, abstract, entities and tags' unless @about.empty?}."].compact.join(' '))
      end

      def bar_spec(rows, color)
        y = { field: 'name', type: 'nominal', sort: nil, title: nil, axis: { labelLimit: 220 } }
        x = { field: 'articles', type: 'quantitative', title: 'Articles', axis: nil }
        { width: 'container', height: { step: 26 }, data: { values: rows }, encoding: { y:, x:, tooltip: tooltip(rows) },
          layer: [{ mark: { type: 'bar', color:, height: 14, cursor: 'pointer' } },
                  { mark: { type: 'text', align: 'left', dx: 6, color: '#a3b1c6' }, encoding: { text: { field: 'articles' } } }] }
      end

      def tooltip(rows)
        [{ field: 'name', title: 'Name' }, *([{ field: 'type', title: 'Type' }] if rows.first.key?(:type)), { field: 'articles', title: 'Articles' }]
      end

      def year_bars(rows)
        { width: 'container', height: 200, data: { values: rows },
          encoding: { x: year_axis, y: count_axis, tooltip: year_tooltip },
          layer: [{ mark: { type: 'bar', color: BLUE, width: { band: 0.6 }, cursor: 'pointer' } },
                  { mark: { type: 'text', baseline: 'bottom', dy: -5, color: '#a3b1c6' }, encoding: { text: { field: 'articles' } } }] }
      end

      def year_lines(rows, names)
        { width: 'container', height: 220, data: { values: rows },
          encoding: { x: year_axis, y: count_axis, tooltip: [{ field: 'about', title: 'About' }, *year_tooltip],
                      color: { field: 'about', type: 'nominal', title: nil, scale: { domain: names, range: SERIES.first(names.size) }, legend: { orient: 'top' } } },
          layer: [{ mark: { type: 'line' } }, { mark: { type: 'point', cursor: 'pointer' } }] }
      end

      def year_axis    = { field: 'year', type: 'ordinal', title: nil, axis: { labelAngle: 0, labelOverlap: true } }
      def count_axis   = { field: 'articles', type: 'quantitative', title: 'Articles', axis: { tickMinStep: 1, tickCount: 4 } }
      def year_tooltip = [{ field: 'year', title: 'Year' }, { field: 'articles', title: 'Articles' }, { field: 'of', title: 'Of all that year' }]
    end
  end
end
