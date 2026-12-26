# frozen_string_literal: true

module Atlas
  module Caretakers
    # What the teams and their decisions are called in plain English
    module Words
      # Each team: what it looks after, what it looks for, and what happens then
      TEAMS = {
        'tag_curator' => { name: 'Tag curator', kind: 'tag', looks: 'Finds two tags for one idea: a plural, another spelling, the same term in two places.',
                           acts: 'Moves the memories to one of them and retires the other.', none: 'No two tags are spelled alike.' },
        'consolidator' => { name: 'Consolidator', kind: 'proposition', looks: 'Finds memories that say the same thing in other words.',
                            acts: 'Keeps the better one, or writes one that has all the facts.', none: 'No two memories are close enough to be the same.' },
        'contradiction_detector' => { name: 'Contradiction detector', kind: 'proposition', looks: 'Finds memories about one subject that cannot both be true.',
                                      acts: 'Retires the outdated one, or notes the conflict and keeps both.', none: 'No memories about one subject are left to compare.' },
        'entity_curator' => { name: 'Entity curator', kind: 'entity', looks: 'Finds two records of one real thing: an abbreviation, a synonym.',
                              acts: 'Lets one stand for both. Or notes that they are different things.', none: 'No two entities have names alike.' },
        'archivist' => { name: 'Archivist', kind: 'article', looks: 'Finds old memories nobody has asked for in 90 days.',
                         acts: 'Replaces a group of them with one digest.', none: 'There is nothing to archive. An article that has propositions is never archived here, because they would lose it.' },
        'profile_keeper' => { name: 'Profile keeper', kind: 'entity', looks: 'Reads new memories about people and things that have a profile.',
                              acts: 'Adds, corrects or removes one line of the profile.', none: 'No entity has a profile, so there is nothing to keep.' }
      }.freeze

      module_function

      def plural(number, one, many = "#{one}s") = "#{number.to_s.gsub(/(?<=\d)(?=(\d{3})+\z)/, ',')} #{number == 1 ? one : many}"
      def shorten(text, max = 90) = text.length > max ? "#{text[0, max - 1].rstrip}…" : text

      # What a decision would do, for the proposal and for the question before it is applied
      #
      # @param decision [Rehearsal::Decision]
      # @param sides [Array<Hash>] see Cases
      # @return [Hash] verdict: change, keep or note; title:, changes: [String], undo: how it can be undone,
      #   back: whether the page can do that, marks: { side id => keep or go }, text: (a rewritten memory)
      def describe(decision, sides)
        names = sides.to_h { [it[:id], shorten(%w[article proposition].include?(it[:kind]) ? it[:text] : it[:name])] }
        send(decision.action, decision.arguments, decision.result, names, sides)
      end

      def pass(_arguments, _result, _names, sides)
        back = sides.first&.dig(:kind) == 'tag' ? 'after the app was restarted, as HTM does not store this for tags' : 'when one of its memories changes'
        { verdict: 'keep', title: 'Leave everything as it is', changes: ['No memory changes. The case goes off the list.'],
          undo: "Nothing to undo. The case comes back #{back}.", back: false, marks: {} }
      end

      def merge_tags(arguments, result, _names, sides)
        from, into = arguments.values_at(:from, :into)
        ids  = sides.to_h { [it[:name], it[:id]] }
        moved, retired = result.values_at(:links_moved, :tags_retired)
        { verdict: 'change', title: "Merge #{from} into #{into}", marks: { ids[from] => 'go', ids[into] => 'keep' }.compact.except(nil),
          changes: ["#{plural(moved, 'memory gets', 'memories get')} the tag #{into}.",
                    "#{retired == 1 ? "The tag #{from} is" : "#{plural(retired, 'tag')}, #{from} and those below it, are"} retired."],
          undo: 'This cannot be undone here. HTM keeps the retired tag as deleted, but nothing moves the memories back.', back: false }
      end

      def merge_nodes(arguments, result, names, _sides)
        kept, dropped = result.values_at(:kept, :dropped)
        content = arguments[:content]&.strip # there only when it is a new wording (Rehearsal.tidy)
        { verdict: 'change', title: "Keep one memory, fold in #{dropped.size == 1 ? 'the other' : dropped.size}", text: content,
          marks: { kept => 'keep', **dropped.to_h { [it, 'go'] } },
          changes: ["Kept: “#{names[kept]}”", *dropped.map { "Retired: “#{names[it]}”" },
                    'The kept memory takes over tags, entities and how often each was recalled.',
                    ('It gets the new wording, counts as inferred, and is embedded and tagged again.' if content)].compact,
          undo: "Only in part. The retired memory comes back, but the kept one keeps #{'its new wording and ' if content}what it took over.", back: true }
      end

      def supersede_node(arguments, result, names, _sides)
        gone, by = result.values_at(:superseded, :by)
        { verdict: 'change', title: 'Retire the memory that is out of date', reason: arguments[:reason], marks: { by => 'keep', gone => 'go' },
          changes: ["Retired: “#{names[gone]}”", "It is recorded as replaced by: “#{names[by]}”"],
          undo: 'Can be undone. The retired memory comes back; its history keeps a note of this.', back: true }
      end

      def record_conflict(arguments, result, names, _sides)
        { verdict: 'note', title: 'Note that these two contradict each other', reason: arguments[:reason],
          marks: result[:conflict].to_h { [it, 'note'] },
          changes: ['Both memories stay.', "A link says that they disagree: “#{names[result[:conflict].first]}” and “#{names[result[:conflict].last]}”"],
          undo: 'Nothing is lost. The link itself stays.', back: false }
      end

      def archive_nodes(arguments, result, _names, _sides)
        { verdict: 'change', title: "Replace #{plural(result[:archived].size, 'memory', 'memories')} with one digest", text: arguments[:summary],
          marks: result[:archived].to_h { [it, 'go'] },
          changes: ["The digest is stored as inferred#{", with confidence #{arguments[:confidence]}" if arguments[:confidence]}.",
                    "#{plural(result[:archived].size, 'memory is', 'memories are')} retired and linked to it."],
          undo: 'Only in part. The memories come back; the digest has to be forgotten by hand.', back: true }
      end

      def merge_entities(_arguments, result, names, sides)
        gone, into = result.values_at(:merged, :into)
        articles   = sides.find { it[:id] == gone }&.dig(:facts, 1)
        { verdict: 'change', title: "Let #{names[into] || 'the other entity'} stand for #{names[gone]}", marks: { into => 'keep', gone => 'go' },
          reason: (RULES[result[:rule]] if result[:rule]),
          changes: ["#{names[gone]}, #{articles}, counts as #{names[into] || 'the other entity'} from now on.", 'Its name still finds it.'],
          undo: 'Can be undone. Both records are kept, so they can be taken apart again.', back: true }
      end

      RULES = Hash.new('The names are plainly the same, so HTM needs no robot for this.')
                  .merge(same_identifier: 'Both have the same identifier in a published authority, so HTM needs no robot for this.').freeze

      def alias_entity(arguments, result, names, _sides)
        { verdict: 'note', title: "Note that #{names[result[:entity]]} is also called #{arguments[:alias_text]}", marks: { result[:entity] => 'note' },
          changes: ["#{names[result[:entity]]} gets another spelling. The two records stay apart."],
          undo: 'Nothing is lost. The spelling itself stays.', back: false }
      end

      def keep_entities_separate(arguments, _result, names, _sides)
        { verdict: 'keep', title: 'Keep them apart: they are different things', reason: arguments[:reason], marks: {},
          changes: ["HTM notes that #{names.values.join(' and ')} are not the same, and does not ask again."],
          undo: 'Nothing is lost. The note itself stays.', back: false }
      end

      def add_profile_entry(arguments, _result, _names, _sides)
        { verdict: 'change', title: 'Add a line to the profile', text: arguments[:content], marks: {}, changes: ["Kind of entry: #{arguments[:kind]}."],
          undo: 'The line can be removed from the profile later.', back: false }
      end

      def edit_profile_entry(arguments, _result, _names, _sides)
        { verdict: 'change', title: 'Correct a line of the profile', text: arguments[:content], marks: {}, changes: ['The old wording is replaced.'],
          undo: 'This cannot be undone here.', back: false }
      end

      def remove_profile_entry(arguments, result, _names, _sides)
        { verdict: 'change', title: 'Remove a line from the profile', reason: arguments[:reason], marks: {}, changes: ["Removed: “#{result[:content]}”"],
          undo: 'Can be undone.', back: true }
      end
    end
  end
end
