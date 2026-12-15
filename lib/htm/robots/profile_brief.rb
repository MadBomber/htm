# frozen_string_literal: true

class HTM
  module Robots
    # How the profile keeper shows a profile to its robot: what the limits
    # are, how much room is left, and one line per entry with its id, kind,
    # content and sources.
    #
    # @example
    #   HTM::Robots::ProfileBrief.lines(HTM::Profile.of(maria))
    #   # => "Profile of Maria Okafor (person): 2 of 40 entries, each at most 200 characters.\n- entry 7 [IDENTITY] ..."
    #
    module ProfileBrief
      module_function

      # @param profile [HTM::Profile]
      # @return [String] a summary line, then one line per entry in profile order
      def lines(profile) = [summary(profile), *profile.entries.map { entry(it) }].join("\n")

      # "Profile of Maria Okafor (person): 2 of 40 entries, each at most 200 characters."
      def summary(profile)
        entity = profile.entity
        limits = profile.limits
        full = profile.full? ? ' It is full: nothing can be added until an entry is removed.' : ''
        "Profile of #{entity.name} (#{entity.entity_type}): #{profile.count} of #{limits.max_entries} entries, " \
          "each at most #{limits.max_entry_length} characters.#{full}"
      end

      # "- entry 7 [IDENTITY] Maria Okafor is a structural engineer (from memories 12, 15)"
      def entry(entry)
        note = entry.active? ? '' : "; #{entry.status.to_s.tr('_', ' ')}"
        "- entry #{entry.id} [#{entry.kind.upcase}] #{entry.content} (#{sources(entry.source_node_ids)}#{note})"
      end

      # "from memories 12, 15", or "no source" for an entry written by hand
      def sources(ids)
        return 'no source' if ids.empty?

        "from #{ids.one? ? 'memory' : 'memories'} #{ids.join(', ')}"
      end
    end
  end
end
