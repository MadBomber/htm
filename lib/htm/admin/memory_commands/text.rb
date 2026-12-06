# frozen_string_literal: true

class HTM
  module Admin
    module MemoryCommands
      # The lines the memory commands print: each function turns a result
      # hash (as NodeView builds it) into text, so the Console classes only
      # decide what to print and where.
      #
      # @example
      #   HTM::Admin::MemoryCommands::Text.entry_lines({ tags: ["db"], evidence: [3] })
      #   # => ["    tags: db", "    from: #3"]
      #
      module Text
        # The verb and closing hint of a forget report, by whether it was permanent
        FORGOT = { true => ['Permanently deleted', ''], false => ['Forgot', ' (restore with: htm restore ID)'] }.freeze

        module_function

        # @return [String, nil] "#12, #15", or nil when there are no ids
        def ids(ids) = (MemoryCommands.id_list(ids) if ids&.any?)

        # @return [String, nil] "label: #12, #15", or nil when there are no ids
        def id_line(label, ids)
          list = ids(ids)
          "#{label}: #{list}" if list
        end

        # How the memory in +entry+ is known (see MemoryCommands.knowledge)
        def knowledge(entry) = MemoryCommands.knowledge(*entry.values_at(:epistemic_status, :confidence))

        # The lines under a node's heading: its tags, entities, history note, evidence and conflicts
        #
        # @param entry [Hash] a node or result entry
        # @return [Array<String>]
        #
        def entry_lines(entry)
          tags, note, evidence, conflicts = entry.values_at(:tags, :history_note, :evidence, :conflicts)
          [("    tags: #{tags.join(', ')}" if tags&.any?), *EntityLines.entry_lines(entry), ("    #{note}" if note),
           id_line('    from', evidence), id_line('    conflicts with', conflicts)].compact
        end

        # The lines after "Remembered node N": what it replaced, how it is known, when it happened
        #
        # @param entry [Hash] Edit#remember's result
        # @return [Array<String>]
        #
        def remembered_lines(entry)
          superseded, status, confidence, evidence, occurred, created, tags =
            entry.values_at(:superseded, :epistemic_status, :confidence, :evidence, :occurred_at, :created_at, :tags)
          [id_line('  supersedes', superseded),
           ("  known: #{MemoryCommands.knowledge(status, confidence)}" if status != 'asserted' || confidence),
           id_line('  from', evidence),
           ("  occurred: #{MemoryCommands.short_time(occurred)}" if occurred != created),
           ("  tags: #{tags.join(', ')}" if tags&.any?), *EntityLines.entry_lines(entry).map { it[2..] }].compact
        end

        # "Forgot 2 nodes: 4, 5 (restore with: htm restore ID)"
        #
        # @param result [Hash] { node_ids:, permanent: }, with entity: ({ name:, type: }) when an entity was forgotten
        # @return [String]
        #
        def forgot(result)
          node_ids, permanent, entity = result.values_at(:node_ids, :permanent, :entity)
          verb, hint = FORGOT.fetch(permanent)
          about = entity ? " mentioning #{EntityLines.label(entity)}" : ''
          return "#{verb} 0 nodes#{about}." if node_ids.empty?

          "#{verb} #{MemoryCommands.plural(node_ids.size, 'node')}#{about}: #{node_ids.join(', ')}#{hint}"
        end

        # A first-mention answer (NodeView.first_mention_view) as lines
        #
        # @return [Array<String>]
        #
        def first_mention_lines(answer)
          matches, topic, established, direct, earlier, known =
            answer.values_at(:matches, :topic, :established, :earliest_direct, :earlier_indirect, :earliest_known)
          head = "#{matches} #{matches == 1 ? 'memory' : 'memories'} for #{topic.inspect}"
          return [head, 'Nothing in memory mentions it.'] if matches.zero?

          [head, established ? 'First mention established:' : 'First mention NOT established.',
           direct ? "  earliest direct:  #{mention_line(direct)}" : '  no direct evidence',
           *earlier.map { "  earlier indirect: #{mention_line(it)}" },
           ("  earliest known:   #{MemoryCommands.short_time(known)}" unless established)].compact
        end

        # "2026-03-01 09:00  [12] stated  content"
        def mention_line(entry)
          at = MemoryCommands.short_time(entry[:at])
          at = "~#{at}" if entry[:time_source] == 'inferred'
          evidence = ids(entry[:evidence])
          from = evidence ? " (from #{evidence})" : ''
          "#{at}  [#{entry[:node_id]}] #{knowledge(entry)}#{from}  #{MemoryCommands.preview(entry[:content])}"
        end

        # "2026-03-01 09:00  [10] superseded  content" or
        # "2026-06-01 09:00  -> #12 supersedes #10 (changed): reason"
        def timeline_line(entry)
          at = MemoryCommands.short_time(entry[:at])
          return "#{at}  #{state_line(entry)}" if entry[:type] == 'state'

          transition, reason = entry.values_at(:transition, :reason)
          "#{at}  -> #{link_phrase(entry)}#{" (#{transition})" if transition}#{": #{reason}" if reason}"
        end

        # "[10] superseded  stated  content"
        def state_line(entry)
          "[#{entry[:node_id]}] #{entry[:status].ljust(10)}  #{knowledge(entry)}  " \
            "#{MemoryCommands.preview(entry[:content])}"
        end

        # "#12 supersedes #10", "#10 merged into #12", "#10 archived into digest #12"
        def link_phrase(entry)
          newer, older = entry.values_at(:node_id, :replaces)
          case entry[:kind]
          when 'supersedes' then "##{newer} supersedes ##{older}"
          when 'merged_into' then "##{older} merged into ##{newer}"
          else "##{older} archived into digest ##{newer}"
          end
        end

        # "#12 supersedes #10 (changed: moved); ..."
        def link_lines(links)
          links.map do |link|
            extra = [link[:transition], link[:reason]].compact.join(': ')
            "##{link[:from]} #{link[:kind]} ##{link[:to]}#{" (#{extra})" unless extra.empty?}"
          end.join('; ')
        end

        # A node's details (Search#show) as "label" => value pairs, blanks left out
        #
        # @return [Hash{String => Object}]
        #
        def detail_pairs(detail)
          dimension, file, links = detail.values_at(:embedding_dimension, :source_file, :links)
          {
            'Occurred' => span(*detail.values_at(:occurred_at, :occurred_until)),
            'Valid' => validity(detail), 'Time source' => detail[:time_source],
            'Created' => detail[:created_at], 'Updated' => detail[:updated_at],
            'Last accessed' => detail[:last_accessed], 'Access count' => detail[:access_count],
            'Tokens' => detail[:token_count], 'Embedding' => dimension ? "#{dimension} dimensions" : 'none',
            'Proposition' => detail[:proposition] ? 'yes' : 'no',
            'Source' => file && "#{file} (chunk #{detail[:chunk_position]})",
            'Deleted' => detail[:deleted_at], 'Status' => detail[:status], 'Known' => knowledge(detail),
            'Evidence' => ids(detail[:evidence]), 'Conflicts' => ids(detail[:conflicts]),
            'Links' => (link_lines(links) if links&.any?), 'Tags' => detail[:tags].join(', '),
            'Entities' => EntityLines.names(detail[:entities]),
            'Metadata' => detail[:metadata].to_json
          }.compact
        end

        # "[12] proposition" for a stored proposition, "- proposition" otherwise
        def proposition_line(proposition, node_id) = "#{node_id ? "[#{node_id}] " : '- '}#{proposition}"

        def span(from, to) = to ? "#{from} .. #{to}" : from

        # "from .. until" when the node states a validity window, else nil
        def validity(detail)
          from, to = detail.values_at(:valid_from, :valid_until)
          "#{from || 'occurred_at'} .. #{to || 'now'}" if from || to
        end
      end
    end
  end
end
