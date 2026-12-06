# frozen_string_literal: true

class HTM
  module Admin
    module MemoryCommands
      # The lines the entity commands print: each function turns an entity
      # view (as NodeView builds it) into text.
      #
      # @example
      #   HTM::Admin::MemoryCommands::EntityLines.label({ name: "Alice Chen", type: "person" })
      #   # => "Alice Chen (person)"
      #
      module EntityLines
        # One line of the entity list
        ROW = '%<id>6s  %<memories>8s  %<type>-14s  %<seen>-16s  %<name>s'

        # The list's heading line
        HEADING = Kernel.format(ROW, id: 'ID', memories: 'Memories', type: 'Type', seen: 'Last seen', name: 'Name').freeze

        module_function

        # @return [String] "Alice Chen (person)"
        def label(entity) = "#{entity[:name]} (#{entity[:type]})"

        # @return [String] "Alice Chen (person, #7)"
        def full_label(entity) = "#{entity[:name]} (#{entity[:type]}, ##{entity[:id]})"

        # @return [String, nil] "Alice Chen (person), Globex (organization)", or nil when there are none
        def names(entities) = (entities.map { label(it) }.join(', ') if entities&.any?)

        # @return [String] "1 memory", "3 memories"
        def memories(count) = "#{count} #{count == 1 ? 'memory' : 'memories'}"

        # @return [String, nil] the names joined by commas, or nil when there are none
        def list(names) = (names.join(', ') if names&.any?)

        # The entity list: a heading line and one line per entity
        #
        # @param entities [Array<Hash>] entity views
        # @return [Array<String>]
        #
        def table(entities)
          return ['No entities.'] if entities.empty?

          [HEADING, *entities.map { row(it) }]
        end

        # "     7        12  person          2026-03-01 09:00  Alice Chen (Dr. Chen)"
        def row(entity)
          also = list(entity[:aliases])
          Kernel.format(ROW, id: entity[:id], memories: entity[:mention_count], type: entity[:type],
                             seen: MemoryCommands.short_time(entity[:last_seen_at]),
                             name: "#{entity[:name]}#{" (#{also})" if also}")
        end

        # An entity's details as "label" => value pairs, blanks left out
        #
        # @param entity [Hash] an entity view
        # @return [Hash{String => String}]
        #
        def pairs(entity)
          first, last = entity.values_at(:first_seen_at, :last_seen_at)
          {
            'Also known as' => list(entity[:aliases]), 'Description' => entity[:description],
            'Mentioned in' => memories(entity[:mention_count]),
            'First seen' => (MemoryCommands.short_time(first) if first), 'Last seen' => (MemoryCommands.short_time(last) if last)
          }.compact
        end

        # A report's details: the entity's, then what is stored about it
        #
        # @param report [Hash] an entity report view
        # @return [Hash{String => String}]
        #
        def report_pairs(report)
          active, deleted, mentions = report[:counts].values_at(:nodes, :deleted_nodes, :mentions)
          held = "#{active} active#{", #{deleted} soft-deleted (stored until purged; see htm deleted)" if deleted.positive?}"
          pairs(report[:entity]).except('Mentioned in').merge('Memories' => held, 'Mentions' => mentions.to_s)
        end

        # The entities named with an entity: "       4  Globex (organization)" each
        #
        # @param related [Array<Hash>] { name:, type:, weight: }
        # @return [Array<String>]
        #
        def related(related)
          return ['  None.'] if related.empty?

          related.map { Kernel.format('%<weight>8d  %<label>s', weight: it[:weight], label: label(it)) }
        end

        # The entity lines under a node's heading: who it mentions, and (in a report) under which names
        #
        # @param entry [Hash] a node or result entry
        # @return [Array<String>]
        #
        def entry_lines(entry)
          mentions = names(entry[:entities])
          written = list(entry[:mentioned_as])
          [("    entities: #{mentions}" if mentions), ("    as: #{written}" if written)].compact
        end

        # "Soft delete 3 nodes mentioning Alice Chen (person)? `htm restore ID` brings each one back."
        def forget_question(entity, count)
          "Soft delete #{MemoryCommands.plural(count, 'node')} mentioning #{label(entity)}? " \
            '`htm restore ID` brings each one back.'
        end
      end
    end
  end
end
