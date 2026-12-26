# frozen_string_literal: true

module Atlas
  class Observatory
    # Who wrote the articles together. PubMed gives one person several names
    # ("L T Ptomey", "Lauren T Ptomey"). Two names are taken for one person when
    # they can be the same name and share a co-author.
    module People
      NAMED = 3 # authors that name a team

      module_function

      # @param articles [Array<#id, #date, #title, #authors>]
      # @return [Hash] authors: how many people; teams: the articles linked by a
      #   person in common, largest first: { name:, authors:, articles: [{ id:, date:, title: }] }
      def teams(articles)
        person = persons(articles.map(&:authors))
        own    = articles.to_h { |article| [article, article.authors.map { person[it] }.uniq] }
        by     = own.each_with_object({}) { |(article, people), found| people.each { (found[it] ||= []) << article } }
        groups = joined(articles, by.values)
        { authors: person.values.uniq.size,
          teams: groups.map { team(it, own) }.sort_by { [-it[:articles].size, it[:name]] } }
      end

      def team(group, own)
        tally = group.flat_map { own[it] }.tally.sort_by { |name, count| [-count, name] }
        core  = tally.first(NAMED).map { |name, _count| family(name) }
        { name: core.join(', '), authors: tally.size, people: tally.first(6).map { |name, count| { name:, count: } },
          articles: group.sort_by(&:date).map { { id: it.id, date: it.date.iso8601, title: it.title } } }
      end

      # @param lists [Array<Array<String>>] the authors of each article
      # @return [Hash{String => String}] the longest form of each name
      def persons(lists)
        beside = Hash.new { |hash, name| hash[name] = [] }
        lists.each do |names|
          keys = names.map { key(it) }
          names.zip(keys) { |name, own| beside[name] |= keys - [own] }
        end
        beside.keys.group_by { surname(it) }.values.map { |names| one_person_each(names, beside) }.reduce({}, :merge)
      end

      # @param names [Array<String>] with one surname
      # @param beside [Hash{String => Array<String>}] keys of the co-authors of each
      # @return [Hash{String => String}]
      def one_person_each(names, beside)
        names.sort_by { [-it.size, it] }.each_with_object({}) do |name, found|
          alike = found.values.uniq.select { |full| beside[full].intersect?(beside[name]) && same?(full, name) }
          found[name] = alike.one? ? alike.first : name
        end
      end

      # @return [String] the surname with what belongs to it: "de Weger"
      def family(name)  = name[/(?:\b[[:lower:]]+ )*\S+\z/].to_s
      def surname(name) = name.unicode_normalize(:nfd).gsub(/[\u0300-\u036f]/, '').split.last.to_s.downcase
      def given(name)   = name.unicode_normalize(:nfd).gsub(/[\u0300-\u036f.]/, '').split[0...-1].map(&:downcase)

      # @return [String] surname and first initial: how a co-author is recognised
      def key(name) = "#{surname(name)} #{given(name).first.to_s[0]}"

      # @return [Boolean] whether both can be one name: each given name is the
      #   other, or its initial, or is left out, also in front ("F Nienke", "Nienke")
      def same?(one, other)
        ones, others = given(one), given(other)
        return false if ones.empty? || others.empty?

        short, long = [ones, others].sort_by(&:size)
        return true if short.size < long.size && short.first.size > 1 && long.last(short.size) == short

        ones.zip(others).all? { |a, b| a.nil? || b.nil? || a == b || (a[0] == b[0] && [a, b].any? { it.size == 1 }) }
      end

      # @param links [Array<Array>] members that belong together
      # @return [Array<Array>] members of each group
      def joined(members, links)
        group = members.to_h { [it, [it]] }
        links.each do |together|
          together.each_cons(2) do |one, other|
            next if group[one].equal?(group[other])

            whole = group[one].concat(group[other])
            group[other].each { group[it] = whole }
          end
        end
        group.values.uniq(&:object_id)
      end
    end
  end
end
