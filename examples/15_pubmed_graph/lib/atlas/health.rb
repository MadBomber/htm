# frozen_string_literal: true

require_relative 'caretakers_words'
require_relative 'health_numbers'

module Atlas
  # How the memory is doing, as findings: what was seen, what it means and
  # what one could do about it. Numbers reads the database; here they only
  # become sentences, so each finding can be tested with numbers made up.
  module Health
    # level: good (nothing to do), know (worth knowing) or act (worth doing something about)
    Finding = Data.define(:id, :level, :title, :meaning, :advice, :figure) do
      def initialize(id:, level:, title:, meaning:, advice: nil, figure: nil) = super
    end

    LEVELS = %w[act know good].freeze

    class << self
      # @param again [Boolean] read the database again
      # @return [Hash] findings:, coverage:, storage:, read_at:
      def report(again: false)
        @guard ||= Mutex.new
        @guard.synchronize { @report = nil if again; @report ||= build(Numbers.new.read) }
      end

      # @param numbers [Hash] see Numbers#read
      # @return [Hash]
      def build(numbers)
        findings = %i[noise identifiers homemade coverage embeddings epistemics times spelled].filter_map { send(it, numbers) }
        { findings: findings.sort_by.with_index { |finding, at| [LEVELS.index(finding.level), at] }.map(&:to_h),
          coverage: numbers[:coverage], storage: numbers[:storage], namespaces: numbers[:namespaces], read_at: Time.now.iso8601 }
      end

      # @return [Finding]
      def noise(numbers)
        scanned, noise, secrets = numbers[:hygiene].values_at(:scanned, :noise, :secrets)
        if (noise + secrets).zero?
          return Finding.new(id: 'noise', level: 'good', title: 'No noise and no secrets',
                             meaning: "HTM's hygiene audit read #{plural(scanned, 'memory', 'memories')} and would have kept every one of them.")
        end
        Finding.new(id: 'noise', level: 'act', title: "#{plural(noise + secrets, 'memory', 'memories')} should not be here",
                    meaning: "HTM's hygiene audit found #{noise} that look like noise and #{secrets} that hold a password or a key.",
                    advice: 'Read them, change any secret that leaked, then run hygiene_clean. It only marks them as deleted.')
      end

      def identifiers(numbers)
        entities, known, could, records = numbers[:identifiers].values_at(:entities, :known, :could, :records)
        return if records.zero?

        by = numbers[:authorities].map { |name, count| "#{AUTHORITIES.fetch(name, name)} (#{plural(count, 'record')})" }.join(', ')
        if could.zero?
          return Finding.new(id: 'identifiers', level: 'good', title: "#{plural(known, 'entity has', 'entities have')} an official identifier",
                             meaning: "Looked up in #{by}. No other name can be matched without doubt.")
        end
        Finding.new(id: 'identifiers', level: 'act', title: "#{plural(could, 'entity', 'entities')} could have an official identifier",
                    meaning: "Published lists are stored: #{by}. #{known.zero? ? 'No entity is linked to them yet' : "Only #{plural(known, 'entity is', 'entities are')} linked"}, " \
                             "although #{could} of #{entities} names mean exactly one record. With an identifier, two names for one gene are never taken for two genes.",
                    advice: 'The entities were found before the lists were stored. Extract them again, or teach each one its record (HTM::AuthorityMatch).',
                    figure: { part: could, whole: entities })
      end

      AUTHORITIES = { 'mesh' => 'MeSH', 'hgnc' => 'HGNC genes', 'go' => 'Gene Ontology' }.freeze

      def homemade(numbers)
        own, same, mesh, terms = numbers[:vocabulary].values_at(:own, :same, :mesh, :terms)
        return if terms.zero?

        Finding.new(id: 'homemade', level: same.positive? ? 'act' : 'know',
                    title: same.positive? ? "#{plural(same, 'home-made tag repeats', 'home-made tags repeat')} a MeSH term" : 'Two sets of tags live side by side',
                    meaning: "#{plural(mesh, 'tag comes', 'tags come')} from MeSH, #{share(mesh, terms)} of its #{commas(terms)} terms. The model made up #{commas(own)} more" \
                             "#{", and #{same} of these end in a word that MeSH has a term for" if same.positive?}.",
                    advice: ('The tag curator does not see these pairs: it compares whole paths, and MeSH files its terms under other parents. Merge them by hand, or let HTM compare the last word too.' if same.positive?),
                    figure: ({ part: same, whole: own } if same.positive?))
      end

      def coverage(numbers)
        missing = numbers[:coverage].find { it[:id] == 'entities' }&.fetch(:propositions)
        return unless missing && missing[:have] < missing[:of]

        without = missing[:of] - missing[:have]
        Finding.new(id: 'coverage', level: 'know', title: "#{plural(without, 'proposition names', 'propositions name')} no entity",
                    meaning: "That is #{share(without, missing[:of])} of them. Search finds these by words, tags and meaning. The knowledge graph does not show them, and " \
                             'the caretakers cannot tell what they are about.',
                    advice: 'Many are about study design and name nothing, which is fine. If one you know is missing its entity, extract that article again.',
                    figure: { part: without, whole: missing[:of] })
      end

      def embeddings(numbers)
        with, stale, profiles = numbers[:embeddings].values_at(:with, :stale, :profiles)
        one = profiles.size == 1
        prefix = profiles.first&.fetch(:prefix).to_s.strip
        if one && stale.zero?
          return Finding.new(id: 'embeddings', level: 'good', title: 'All vectors can be compared with each other',
                             meaning: "One model, #{profiles.first[:model]}, made all #{commas(with)}#{", each with the prefix “#{prefix}”" unless prefix.empty?}.")
        end
        Finding.new(id: 'embeddings', level: 'act', title: "#{plural(stale, 'vector was', 'vectors were')} made another way",
                    meaning: "#{plural(profiles.size, 'model or prefix is', 'models or prefixes are')} in use. Distances between vectors of different models mean nothing.",
                    advice: 'Run: htm db rebuild_embeddings')
      end

      def epistemics(numbers)
        by = numbers[:epistemics]
        asserted, extracted, others = by['asserted'].to_i, by['extracted'].to_i, by.except('asserted', 'extracted').values.sum
        rooted = numbers[:rooted]
        Finding.new(id: 'epistemics', level: 'good', title: others.zero? ? 'Everything here was read, nothing was concluded' : "#{plural(others, 'memory is', 'memories are')} a conclusion",
                    meaning: "#{plural(asserted, 'memory was', 'memories were')} stated: the articles. #{plural(extracted, 'was', 'were')} extracted from them, " \
                             "#{rooted == extracted ? 'and every one leads back to its article' : "but #{extracted - rooted} no longer lead back to an article"}. " \
                             "#{others.zero? ? 'So nothing needs a confidence.' : 'The rest carry how sure the robot was.'}")
      end

      def times(numbers)
        by   = numbers[:times]
        read = by['inferred'].to_i
        return if read.zero?

        Finding.new(id: 'times', level: 'know', title: "#{plural(read, 'proposition got its', 'propositions got their')} own date",
                    meaning: "#{commas(by['derived'].to_i)} propositions have the date of their article. In #{read} HTM read another date from the words themselves, " \
                             'such as the day a trial was registered.',
                    advice: 'Questions about a period use these dates, so an article from 2021 can turn up under 2018.')
      end

      def spelled(numbers)
        merged = numbers[:merged]
        return if merged.zero?

        Finding.new(id: 'spelled', level: 'good', title: "#{plural(merged, 'entity stands', 'entities stand')} for another name",
                    meaning: 'They were merged when two names turned out to be one thing. Both names still find it, and a merge can be taken apart.')
      end

      private

      def plural(...) = Caretakers::Words.plural(...)
      def commas(number) = number.to_s.gsub(/(?<=\d)(?=(\d{3})+\z)/, ',')

      def share(part, whole)
        percent = 100.0 * part / whole
        return "#{percent.round(1)}%" if percent < 10

        "#{part < whole ? [percent.round, 99].min : 100}%"
      end
    end
  end
end
