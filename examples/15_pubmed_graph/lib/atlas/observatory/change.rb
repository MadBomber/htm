# frozen_string_literal: true

module Atlas
  class Observatory
    # What the newer half of the articles names more or less often than the older
    # half. Halves, and not years, so that both have as many articles.
    module Change
      SMALLEST_HALF = 8
      UNLIKELY      = 0.05

      module_function

      # @param articles [Array<#date, #id>]
      # @return [Array<Array>] the older and the newer half, by date
      def halves(articles)
        dated = articles.select(&:date).sort_by { [it.date, it.id] }
        [dated.first(dated.size / 2), dated.drop(dated.size / 2)]
      end

      # @param terms [Array<Hash>] id:, name:, articles: [ids]
      # @param least [Integer] articles a term must have to be compared
      # @param rows [Integer] terms to keep for each direction
      # @return [Hash] compared: how many terms; unlikely: how many changed more than
      #   chance does; rows: those that changed most, the risen ones first
      def terms(terms, older, newer, least:, rows:)
        all = terms.filter_map do |term|
          early = (term[:articles] & older).size
          late  = (term[:articles] & newer).size
          next if early + late < least

          chance = chance(early, older.size, late, newer.size)
          { **term, early:, late:, change: late - early, chance: chance.round(4), unlikely: chance < UNLIKELY }
        end
        ranked = all.reject { it[:change].zero? }.sort_by { [-it[:change].abs, it[:chance], it[:name]] }
        shown  = ranked.partition { it[:change].positive? }.map { it.first(rows) }
        { compared: all.size, unlikely: all.count { it[:unlikely] }, rows: shown.first + shown.last.reverse }
      end

      # Fisher's exact test, two-sided: how often chance alone would split the
      # articles with a term at least this unevenly over the two halves
      #
      # @return [Float]
      def chance(early, older, late, newer)
        with   = early + late
        ways   = ->(count) { Math.exp(log_choose(older, count) + log_choose(newer, with - count) - log_choose(older + newer, with)) }
        actual = ways.(early)
        ([0, with - newer].max..[with, older].min).sum { |count| ways.(count).then { it <= actual * (1 + 1e-9) ? it : 0.0 } }.clamp(0.0, 1.0)
      end

      def log_choose(all, some) = [all, some, all - some].map { Math.lgamma(it + 1).first }.then { |n, k, rest| n - k - rest }

      # Spearman's: 1 when one always grows with the other, 0 when they have nothing to do with each other
      #
      # @return [Float, nil] nil when there is too little to tell
      def rank_correlation(ones, others)
        return if ones.size < 3

        one, other = [ones, others].map { ranks(it) }
        middle = (ones.size + 1) / 2.0
        spread = [one, other].map { |list| list.sum { (it - middle)**2 } }
        return if spread.any?(&:zero?)

        one.zip(other).sum { |a, b| (a - middle) * (b - middle) } / Math.sqrt(spread.reduce(:*))
      end

      # @return [Array<Float>] place of each value; equal ones share the mean of theirs
      def ranks(values)
        place = values.each_with_index.sort.each_with_index.group_by { |(value, _at), _rank| value }
                      .transform_values { |same| same.sum { |_pair, rank| rank + 1 }.fdiv(same.size) }
        values.map { place[it] }
      end
    end
  end
end
