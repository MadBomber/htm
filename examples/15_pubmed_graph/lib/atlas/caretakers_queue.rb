# frozen_string_literal: true

require 'digest'
require 'json'

module Atlas
  module Caretakers
    # The cases waiting for each team. Finding them takes seconds (SQL only,
    # no model), so a thread does it, team after team, and the page asks how
    # far it is. What was found is kept until something is applied or
    # someone looks again.
    #
    # HTM::Robots.status counts every memory a team has not read yet. That is
    # 4,098 for the consolidator, of which it asks its robot about a few; the
    # rest it ticks off by itself. So this keeps the two apart.
    class Queue
      # More than there are memories: every case is found
      ALL = 50_000

      # The quick ones first, so that there is something to read while the slow ones look
      ORDER = %w[profile_keeper archivist entity_curator tag_curator consolidator contradiction_detector].freeze

      # What is known of one team's cases. state: waiting, looking, ready or failed.
      # cases: key => what Team#pending returned. ticked: how many need no robot and no change.
      Found = Data.define(:state, :cases, :ticked, :seconds, :error) do
        def self.none(state = 'waiting') = new(state:, cases: {}, ticked: 0, seconds: nil, error: nil)
        def to_h = { state:, waiting: cases.size, ticked:, seconds:, error: }
      end

      # @return [Array<Float>] how far each memory is from the one most like it
      attr_reader :distances

      # @param teams [Hash{String => HTM::Robots::Team}]
      # @param sources [#call] ids of memories => those that have propositions
      def initialize(teams, sources: Bounds.method(:sources))
        @teams     = teams
        @sources   = sources
        @found     = teams.transform_values { Found.none }
        @distances = []
        @guard     = Monitor.new
      end

      # Starts looking unless that was done or is going on
      #
      # @param again [Boolean] look again although it was done
      # @return [Queue] self
      def look(again: false)
        @guard.synchronize do
          next if @thread&.alive? || (@thread && !again)

          @found  = @teams.transform_values { Found.none }
          @thread = Thread.new { @teams.keys.sort_by { ORDER.index(it) || ORDER.size }.each { look_for(it) } }
        end
        self
      end

      # Waits until all was found; for tests
      def finish = @thread&.join && self

      def ready? = @guard.synchronize { !@thread.nil? && !@thread.alive? }

      # @return [Hash{String => Hash}] see Found#to_h
      def status = @guard.synchronize { @found.transform_values(&:to_h) }

      # @return [Array<Array(String, Hash)>] key and case
      def page(slug, offset, limit) = @guard.synchronize { @found.fetch(slug).cases.to_a[offset, limit] || [] }

      # @return [Hash, nil]
      def case(slug, key) = @guard.synchronize { @found[slug]&.cases&.[](key) }

      # Takes away the cases the block is true for
      def drop(slug, &)
        @guard.synchronize { @found[slug] = @found[slug].with(cases: @found[slug].cases.reject { |key, kase| yield(key, kase) }) }
      end

      # Takes away the cases about things that are gone
      #
      # @param slugs [Array<String>] the teams that look at such things: ids of entities and memories may be the same
      # @param gone [Array] ids, or names of tags
      def retire(slugs, gone)
        slugs.each { |slug| drop(slug) { |_key, kase| kase.values_at(:a, :b, :node_id, :other_id).intersect?(gone) } }
      end

      # Marks a case as looked at, so that the next look leaves it out. The team
      # that looks does it: the tag curator remembers its pairs itself, and
      # only as long as it lives.
      def close(slug, kase)
        @teams.fetch(slug).send(:mark_reviewed, kase)
        drop(slug) { |key, _kase| key == self.class.key(slug, kase) }
      end

      # Leaves out what could only end in retiring an article that has
      # propositions (see Bounds). A pair goes when both are such articles;
      # from a group of old memories only the articles go.
      #
      # @param slug [String]
      # @param rows [Array<Hash>] of Team#pending
      # @param sources [Set<Integer>]
      # @return [Array<Hash>]
      def self.without_sources(slug, rows, sources)
        case slug
        when 'consolidator' then rows.reject { |row| row[:other_id] && row.values_at(:node_id, :other_id).all? { sources.include?(it) } }
        when 'archivist'    then rows.map { |row| row.merge(node_ids: row[:node_ids].reject { sources.include?(it) }) }.reject { it[:node_ids].empty? }
        else rows
        end
      end

      # Cases of one team, sorted into those someone has to look at and those that need nothing
      #
      # @param team [HTM::Robots::Team]
      # @param rows [Array<Hash>] of Team#pending
      # @return [Array(Hash{String => Hash}, Integer)]
      def self.sort(team, rows)
        # The entity curator changes something even where it asks no robot
        open = team.slug == 'entity_curator' ? rows : rows.select { team.needs_robot?(it) }
        [open.to_h { [key(team.slug, it), it] }, rows.size - open.size]
      end

      # @return [String] the same for the same case
      def self.key(slug, kase) = Digest::SHA256.hexdigest(JSON.generate([slug, kase.except(:distance, :similarity)]))[0, 12]

      private

      def look_for(slug)
        put(slug, Found.none('looking'))
        started = now
        rows    = @teams.fetch(slug).pending(ALL)
        @distances = rows.filter_map { it[:distance]&.to_f } if slug == 'consolidator'
        best  = best_first(slug, rows)
        open  = self.class.without_sources(slug, best, sources_among(slug, best))
        cases, ticked = self.class.sort(@teams.fetch(slug), open)
        put(slug, Found.new(state: 'ready', cases:, ticked:, seconds: (now - started).round(1), error: nil))
      rescue StandardError => e
        HTM.logger.error "Atlas: #{slug}: #{e.class}: #{e.message}"
        put(slug, Found.none('failed').with(error: e.message))
      end

      def sources_among(slug, rows)
        ids = { 'consolidator' => %i[node_id other_id], 'archivist' => %i[node_ids] }[slug] or return Set.new
        @sources.call(rows.flat_map { it.values_at(*ids) }.flatten.compact.uniq)
      end

      # The most alike first. HTM lists the newest memory first.
      def best_first(slug, rows) = slug == 'consolidator' ? once(rows).sort_by { it[:distance].to_f } : rows

      # Two memories that are nearest to each other are one case, not two
      def once(rows) = rows.uniq { it.values_at(:node_id, :other_id).compact.sort }

      def put(slug, found) = @guard.synchronize { @found[slug] = found }
      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
