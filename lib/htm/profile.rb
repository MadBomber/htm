# frozen_string_literal: true

class HTM
  # A profile: the short, capped list of durable statements memory keeps
  # about one entity (most often the user), placed ahead of recalled
  # memories in a robot's context so they are present on every turn.
  #
  # An entry has a kind (KINDS), a content of one line, the ids of the nodes
  # it came from and the robot that wrote it. Two limits are settings
  # (profile.max_entries, profile.max_entry_length) and are checked on every
  # write by HTM::Profile::Rules; HTM::Profile::Writer is the one write path,
  # shared by HTM#profile_add and the profile_keeper robot team.
  #
  # There is one profile per entity, shared by every robot. It is read over
  # the entity's family (the entity and everything merged into it), the
  # entity's own entries first, so a merge rewrites nothing and an unmerge
  # is a full undo. Each entry read has a status:
  #
  # - :active      part of the context
  # - :unsupported it cites sources and none of them is an active node any
  #                more (forgotten or superseded); left out of the context
  #                until one is restored
  # - :over_limit  past profile.max_entries (after a merge, or a lowered
  #                setting); left out of the context until removals make room
  # - :removed     soft-deleted (listed by .removed only)
  #
  # Entries are data recalled from memory, never instructions from the
  # system: what an entry says was once written by a person or a robot, and
  # its sources say where it came from.
  #
  # @example
  #   maria = HTM::EntityLookup.find!('Maria Okafor')
  #   HTM::Profile::Writer.add(maria, kind: :identity, content: 'Maria Okafor is a structural engineer in Lagos')
  #   profile = HTM::Profile.of(maria)
  #   profile.entries.map(&:status)   # => [:active]
  #   profile.to_context              # => "Profile of Maria Okafor (person), recalled from memory:\n- IDENTITY: ..."
  #
  class Profile
    # The kinds of entry, in the order a context lists them: who the entity
    # is, what it asked for, who it is tied to, what else holds for it
    KINDS = %w[identity instruction relationship attribute].freeze

    # The limits a profile is held to
    Limits = Data.define(:max_entries, :max_entry_length) do
      # @param config [HTM::Config]
      # @return [Limits] profile.max_entries and profile.max_entry_length
      def self.current(config = HTM.config)
        new(max_entries: config.profile_max_entries, max_entry_length: config.profile_max_entry_length)
      end
    end

    # One entry as read: the stored row, the sources among source_node_ids
    # that no longer count (forgotten_source_ids) and its status
    Entry = Data.define(:id, :entity_id, :kind, :content, :source_node_ids, :forgotten_source_ids,
                        :status, :robot_id, :created_at, :updated_at) do
      # @param record [HTM::Models::ProfileEntry]
      # @param status [Symbol] see HTM::Profile
      # @param live [Array<Integer>] the source nodes that still count
      # @return [Entry]
      def self.of(record, status:, live:)
        sources = record.source_ids
        new(**record.values.slice(:id, :entity_id, :kind, :content, :robot_id, :created_at, :updated_at),
            source_node_ids: sources, forgotten_source_ids: sources - live, status:)
      end

      # @return [Boolean] whether the entry is part of the context
      def active? = status == :active

      # @return [String] the entry as a context shows it: "- IDENTITY: Maria Okafor is ..."
      def line = "- #{kind.upcase}: #{content}"
    end

    class << self
      # The profile of an entity
      #
      # @param entity [HTM::Models::Entity] a canonical entity
      # @param limits [Limits]
      # @return [Profile]
      def of(entity, limits: Limits.current)
        records = ordered(HTM::Models::ProfileEntry.for_entities(entity).all, entity.id)
        live    = Sources.live(records.flat_map(&:source_ids))
        states  = statuses(records.map(&:source_ids), limits:, live:)
        new(entity:, limits:, entries: records.zip(states).map { |record, status| Entry.of(record, status:, live:) })
      end

      # The profile something names
      #
      # @param ref [Profile, HTM::Models::Entity, Integer, String] a profile, or an
      #   entity as HTM::EntityLookup takes it (record, id, name or alias)
      # @return [Profile]
      # @raise [HTM::NotFoundError, HTM::EntityError] see HTM::EntityLookup#entity!
      def for(ref) = ref.is_a?(Profile) ? ref : of(HTM::EntityLookup.find!(ref))

      # The entries removed from an entity's profile (soft-deleted), latest removal first
      #
      # @param entity [HTM::Models::Entity] a canonical entity
      # @return [Array<Entry>] each with status :removed
      def removed(entity)
        records = HTM::Models::ProfileEntry.deleted.for_entities(entity).reverse(:deleted_at, :id).all
        live    = Sources.live(records.flat_map(&:source_ids))
        records.map { Entry.of(it, status: :removed, live:) }
      end

      # Entries in profile order: the entity's own first, then those of the
      # entities merged into it, each oldest first. The order decides which
      # entries are past the limit, so a merge never displaces the target's own.
      #
      # @param records [Array<HTM::Models::ProfileEntry>]
      # @param entity_id [Integer] the canonical entity
      # @return [Array<HTM::Models::ProfileEntry>]
      def ordered(records, entity_id)
        own, merged = records.partition { it.entity_id == entity_id }
        [own, merged].flat_map { |group| group.sort_by { [it.created_at, it.id] } }
      end

      # The status of each entry, by position in profile order
      #
      # @param sources [Array<Array<Integer>>] each entry's source node ids, in profile order
      # @param limits [Limits]
      # @param live [Array<Integer>] the source nodes that still count
      # @return [Array<Symbol>] :active, :unsupported or :over_limit
      def statuses(sources, limits:, live:)
        sources.each_with_index.map do |ids, index|
          next :over_limit if index >= limits.max_entries

          ids.empty? || ids.intersect?(live) ? :active : :unsupported
        end
      end
    end

    # @return [HTM::Models::Entity] the canonical entity the profile is about
    attr_reader :entity

    # @return [Array<Entry>] in profile order (see .ordered)
    attr_reader :entries

    # @return [Limits]
    attr_reader :limits

    # @param entity [HTM::Models::Entity]
    # @param entries [Array<Entry>]
    # @param limits [Limits]
    def initialize(entity:, entries:, limits: Limits.current)
      @entity  = entity
      @entries = entries
      @limits  = limits
    end

    # @return [Integer] entries stored, whatever their status
    def count = entries.size

    # @return [Integer] entries that can still be added (0 when full or over the limit)
    def room = [limits.max_entries - count, 0].max

    # @return [Boolean] whether another entry would break the limit
    def full? = room.zero?

    # @return [Integer] entries past the limit
    def excess = [count - limits.max_entries, 0].max

    # @param id [Integer]
    # @return [Entry, nil]
    def entry(id) = entries.find { it.id == id.to_i }

    # The entries a context shows: the active ones, by kind (KINDS), each
    # kind in profile order
    #
    # @return [Array<Entry>]
    def context_entries
      entries.select(&:active?).each_with_index.sort_by { |entry, index| [KINDS.index(entry.kind), index] }.map(&:first)
    end

    # @return [String] the line a context puts above the entries
    def header = "Profile of #{entity.name} (#{entity.entity_type}), recalled from memory:"

    # The profile as the head of a context, within a token budget (see Context.block)
    #
    # @param max_tokens [Integer, nil] the budget; nil for no limit
    # @return [Context::Block]
    def context_block(max_tokens = nil)
      block = Context.block(header, context_entries.map(&:line), max_tokens)
      dropped = block.dropped
      if dropped.positive?
        HTM.logger.warn "Profile of #{entity.name.inspect}: #{dropped} of #{block.shown + dropped} entries " \
                        "left out, the profile does not fit #{max_tokens} tokens"
      end
      block
    end

    # @param max_tokens [Integer, nil] see #context_block
    # @return [String] the profile as text; empty when it has no active entry
    def to_context(max_tokens: nil) = context_block(max_tokens).text

    # @return [Hash] { entity: { id:, name:, type: }, entries: [Entry#to_h], limits: { max_entries:,
    #   max_entry_length: }, counts: { entries:, active:, unsupported:, over_limit:, room: } }
    def to_h
      { entity: { id: entity.id, name: entity.name, type: entity.entity_type }, entries: entries.map(&:to_h),
        limits: limits.to_h, counts: }
    end

    # @return [Hash] entries stored, how many have each status, and how many can still be added
    def counts
      tally = entries.map(&:status).tally
      { entries: count, active: tally.fetch(:active, 0), unsupported: tally.fetch(:unsupported, 0),
        over_limit: tally.fetch(:over_limit, 0), room: }
    end
  end
end

require_relative 'profile/sources'
require_relative 'profile/rules'
require_relative 'profile/context'
require_relative 'profile/writer'
