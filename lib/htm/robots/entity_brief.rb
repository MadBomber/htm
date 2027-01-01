# frozen_string_literal: true

class HTM
  module Robots
    # How the entity curator shows entities to its robot: one line per
    # entity with its type, its other spellings, how many memories mention
    # it and the start of a few of them.
    #
    # @example
    #   HTM::Robots::EntityBrief.lines([12, 15])
    #   # => "<material>\n- id 12: Alice Chen (person; also: Dr. Chen; in 3 memories) e.g. \"Dr. Chen joined...\"\n..."
    #
    module EntityBrief
      # Memories quoted for an entity, and how much of each
      SAMPLES       = 2
      SAMPLE_LENGTH = 200

      module_function

      # @param ids [Array<Integer>] the entities, listed in the order given
      # @return [String] one line per entity, between the marks of HTM::Material
      def lines(ids)
        found = HTM::Models::Entity.with_ids(ids).all.to_h { [it.id, it] }
        HTM::Material.mark(ids.map { |id| found.key?(id) ? entry(found[id]) : "- id #{id}: (no longer there)" }.join("\n"))
      end

      # "- id 12: Alice Chen (person; also: Dr. Chen; in 3 memories) e.g. ..."
      def entry(entity)
        name, *known = HTM.config.prompt_text([entity.name, *entity.aliases])
        also  = known.empty? ? '' : "; also: #{known.join(', ')}"
        "- id #{entity.id}: #{name} (#{entity.entity_type}#{also}; in #{entity.mention_count} memories) " \
          "e.g. #{samples(entity)}"
      end

      # The start of a few memories that mention the entity, quoted
      def samples(entity)
        entity.nodes.limit(SAMPLES).select_map(:content)
              .map { "\"#{NodeBrief.excerpt(it, SAMPLE_LENGTH)}\"" }.join('; ')
      end
    end
  end
end
