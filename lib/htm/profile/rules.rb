# frozen_string_literal: true

class HTM
  class Profile
    # What a profile write must satisfy. Every check raises HTM::ProfileError
    # with a message that says what is wrong and what the limit is, and a
    # #reason a caller can branch on, so a robot maintaining a profile can
    # correct itself.
    #
    # - the kind is one of HTM::Profile::KINDS
    # - the content is one line of at most profile.max_entry_length characters
    # - the profile holds at most profile.max_entries entries; a full profile
    #   takes no new entry (nothing is removed to make room)
    # - a profile does not say the same thing twice
    # - every source given is an active node
    # - an instruction cites at least one active node: it is recorded only
    #   when it was explicitly given, and the node is where
    module Rules
      # The kinds of entry recorded only with an active node to back them
      SOURCED_KINDS = %w[instruction].freeze

      module_function

      # @param kind [String, Symbol]
      # @return [String] the kind, normalized
      # @raise [HTM::ProfileError] (:unknown_kind)
      def kind!(kind)
        text = kind.to_s.strip.downcase
        return text if KINDS.include?(text)

        raise HTM::ProfileError.new("kind must be one of #{KINDS.join(', ')} (got #{kind.inspect})", reason: :unknown_kind)
      end

      # The content as stored: on one line, runs of whitespace as one space.
      # An entry is one line of a context, so a line break in it could pass
      # for another entry.
      #
      # @param content [String]
      # @param limits [Limits]
      # @return [String]
      # @raise [HTM::ProfileError] (:blank_content, :content_too_long)
      def content!(content, limits)
        text = content.to_s.gsub(/[[:space:][:cntrl:]]+/, ' ').strip
        raise HTM::ProfileError.new('content cannot be empty', reason: :blank_content) if text.empty?

        length = text.length
        maximum = limits.max_entry_length
        return text if length <= maximum

        raise HTM::ProfileError.new("content is #{length} characters; an entry holds at most #{maximum}: shorten it",
                                    reason: :content_too_long)
      end

      # @param profile [Profile]
      # @return [nil]
      # @raise [HTM::ProfileError] (:profile_full) when the profile takes no more entries
      def room!(profile)
        return unless profile.full?

        count = profile.count
        maximum = profile.limits.max_entries
        name = profile.entity.name
        state = count > maximum ? "is #{count - maximum} over its limit of #{maximum} entries" : "is full (#{count} of #{maximum} entries)"
        raise HTM::ProfileError.new("the profile of #{name} #{state}: edit or remove an entry first", reason: :profile_full)
      end

      # @param profile [Profile]
      # @param kind [String] normalized
      # @param content [String] normalized
      # @param except [Integer, nil] id of the entry being edited
      # @return [nil]
      # @raise [HTM::ProfileError] (:duplicate) when another entry of that kind says the same, whatever the case
      def unique!(profile, kind, content, except: nil)
        others = profile.entries.reject { it.id == except }
        twin = others.select { it.kind == kind }.find { it.content.casecmp?(content) }
        return unless twin

        raise HTM::ProfileError.new("entry #{twin.id} of the profile already says that", reason: :duplicate)
      end

      # The sources a write gives, checked
      #
      # @param ids [Array<Integer, String>, Integer, String, nil]
      # @return [Array<Integer>] distinct, sorted
      # @raise [HTM::ProfileError] (:invalid_source, :unknown_source) when one is not an active node
      def sources!(ids)
        ids     = Sources.ids!(ids)
        unknown = ids - Sources.active(ids)
        return ids if unknown.empty?

        raise HTM::ProfileError.new("source #{unknown.map { "##{it}" }.join(', ')}: no such active node " \
                                    '(a source must be a memory that exists and was not forgotten)', reason: :unknown_source)
      end

      # @param kind [String] normalized
      # @param ids [Array<Integer>] the entry's source node ids
      # @return [nil]
      # @raise [HTM::ProfileError] (:instruction_without_source) for an instruction no active node backs
      def cited!(kind, ids)
        return unless SOURCED_KINDS.include?(kind)
        return if Sources.active(ids).any?

        raise HTM::ProfileError.new('an instruction is recorded only when it was explicitly given: ' \
                                    'cite the memory that gives it in sources (at least one active node)',
                                    reason: :instruction_without_source)
      end
    end
  end
end
