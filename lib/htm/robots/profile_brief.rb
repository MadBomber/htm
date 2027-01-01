# frozen_string_literal: true

class HTM
  module Robots
    # How the profile keeper shows a profile to its robot: what the limits
    # are, how much room is left, and one line per entry with its id, kind,
    # content and sources.
    #
    # @example
    #   HTM::Robots::ProfileBrief.lines(HTM::Profile.of(maria))
    #   # => "The profile has 2 of 40 entries, each at most 200 characters.\n<material>\nProfile of Maria Okafor (person):\n- entry 7 ..."
    #
    module ProfileBrief
      module_function

      # @param profile [HTM::Profile]
      # @return [String] a summary line, then between the marks of HTM::Material
      #   whose profile it is and one line per entry in profile order
      def lines(profile)
        entity = profile.entity
        title  = "Profile of #{HTM.config.prompt_text(entity.name)} (#{entity.entity_type}):"
        "#{summary(profile)}\n#{HTM::Material.mark([title, *profile.entries.map { entry(it) }].join("\n"))}"
      end

      # "The profile has 2 of 40 entries, each at most 200 characters."
      def summary(profile)
        limits = profile.limits
        full = profile.full? ? ' It is full: nothing can be added until an entry is removed.' : ''
        "The profile has #{profile.count} of #{limits.max_entries} entries, " \
          "each at most #{limits.max_entry_length} characters.#{full}"
      end

      # "- entry 7 [IDENTITY] Maria Okafor is a structural engineer (from memories 12, 15)"
      def entry(entry)
        note = entry.active? ? '' : "; #{entry.status.to_s.tr('_', ' ')}"
        "- entry #{entry.id} [#{entry.kind.upcase}] #{HTM.config.prompt_text(entry.content)} (#{sources(entry.source_node_ids)}#{note})"
      end

      # "from memories 12, 15", or "no source" for an entry written by hand
      def sources(ids)
        return 'no source' if ids.empty?

        "from #{ids.one? ? 'memory' : 'memories'} #{ids.join(', ')}"
      end
    end
  end
end
