# frozen_string_literal: true

class HTM
  module Robots
    # The tools the robot teams act through. Each wraps one Actions call and
    # reports what it did to its team, so the team knows the robot decided.
    module Tools
      # Comma- or space-separated ids as the model writes them, as Integers
      #
      # @param text [String, Array]
      # @return [Array<Integer>]
      def self.ids(text)
        Array(text).flat_map { it.to_s.split(/[\s,]+/) }.reject(&:empty?).map { Integer(it) }
      end

      # A tool that belongs to a team and reports each decision to it
      class Base < RobotLab::Tool
        attr_reader :team

        def initialize(team)
          super()
          @team = team
        end

        private

        # Runs the action and records it, then ends the robot's turn: a case
        # gets one decision. A refused action is reported back to the model
        # as an error instead of raising, and the turn goes on so the model
        # can choose again.
        def decide(decision)
          result = yield
          team.record(decision, result)
          finish(result)
        rescue ArgumentError, Sequel::Error => e
          { error: e.message }
        end

        # Ends the chat turn with +result+ (RubyLLM::Tool#halt). Called
        # outside a chat, as tests call #execute, it just returns +result+.
        def finish(result)
          halt(result)
        rescue UncaughtThrowError
          result
        end
      end

      # Every team's way to decide that nothing should change
      class Pass < Base
        description 'Decide that nothing should change for this case. Use it when the items are fine as they are.'
        parameter :reason, type: 'string', description: 'Why nothing should change'

        def execute(reason:)
          decide(:pass) { { passed: true, reason: reason } }
        end
      end

      # The tag curator's tool: folds one tag (and its subtree) into another
      class MergeTags < Base
        description 'Merge one tag into another. Every memory tagged FROM (or a child of FROM) ' \
                    'is retagged with INTO, and FROM is retired.'
        parameter :from, type: 'string', description: 'The tag to retire (exact name from the case)'
        parameter :into, type: 'string', description: 'The tag that replaces it: lowercase, hyphens, colons for hierarchy'

        def execute(from:, into:)
          decide(:merge_tags) { Actions.merge_tags(from: from, into: into) }
        end
      end

      # The consolidator's tool: folds duplicate memories into one kept memory
      class MergeNodes < Base
        description 'Merge duplicate memories into one. KEEP_ID survives; DROP_IDS are folded into it and retired. ' \
                    'A rewritten memory keeps its old wording in its history.'
        parameter :keep_id, type: 'integer', description: 'Id of the memory to keep'
        parameter :drop_ids, type: 'string', description: 'Comma-separated ids of the memories to fold into it'
        parameter :content, type: 'string', required: false,
                            description: 'Rewritten content for the kept memory when the duplicates each add ' \
                                         'something; omit to keep its content'

        def execute(keep_id:, drop_ids:, content: nil)
          decide(:merge_nodes) do
            Actions.merge_nodes(keep_id:, drop_ids: Tools.ids(drop_ids), robot_id: team.htm.robot_id,
                                content: HTM::Material.restored(content))
          end
        end
      end

      # The contradiction detector's tool: retires a memory a newer one contradicts
      class SupersedeNode < Base
        description 'Retire a memory whose statement a newer memory contradicts. The change is kept in the ' \
                    "memory's timeline."
        parameter :stale_id, type: 'integer', description: 'Id of the outdated memory'
        parameter :current_id, type: 'integer', description: 'Id of the memory that is correct now'
        parameter :reason, type: 'string', description: 'What changed'
        parameter :transition, type: 'string', required: false,
                               description: 'removed (something stopped being true), restored (something true ' \
                                            'before is true again) or changed (a value was replaced)'

        def execute(stale_id:, current_id:, reason:, transition: nil)
          transition = transition.to_s.strip.downcase
          transition = nil unless HTM::Models::NodeLink::TRANSITIONS.include?(transition)
          decide(:supersede_node) do
            Actions.strict_supersede_node(stale_id:, current_id:, reason:, transition:, robot_id: team.htm.robot_id)
          end
        end
      end

      # The contradiction detector's tool for a conflict it cannot settle
      class RecordConflict < Base
        description 'Record that two memories conflict when neither can retire the other: both are stated ' \
                    'directly and neither is clearly newer, or the newer one is only inferred. Both are kept.'
        parameter :node_ids, type: 'string', description: 'Comma-separated ids of the two conflicting memories'
        parameter :reason, type: 'string', description: 'What they disagree about'

        def execute(node_ids:, reason:)
          decide(:record_conflict) do
            Actions.record_conflict(node_ids: Tools.ids(node_ids), reason:, robot_id: team.htm.robot_id)
          end
        end
      end

      # The archivist's tool: replaces cold memories with one digest memory
      class ArchiveNodes < Base
        description 'Replace old, rarely used memories with one digest that keeps every fact worth keeping.'
        parameter :node_ids, type: 'string', description: 'Comma-separated ids of the memories the digest replaces'
        parameter :summary, type: 'string', description: 'The digest: every durable fact from those memories, stated plainly'
        parameter :confidence, type: 'number', required: false,
                               description: 'How sure you are the digest is faithful to the memories, 0 to 1'

        def execute(node_ids:, summary:, confidence: nil)
          decide(:archive_nodes) do
            Actions.archive_nodes(htm: team.htm, node_ids: Tools.ids(node_ids), confidence:,
                                  summary: HTM::Material.restored(summary))
          end
        end
      end

      # The entity curator's tool: makes one entity stand for another
      class MergeEntities < Base
        description 'Merge two records of the same real-world entity. FROM_ID is folded into INTO_ID: its name, ' \
                    'aliases and memories from now on belong to INTO_ID. The merge can be undone.'
        parameter :from_id, type: 'integer', description: 'Id of the entity record to merge away'
        parameter :into_id, type: 'integer', description: 'Id of the entity record that stays'

        def execute(from_id:, into_id:)
          decide(:merge_entities) do
            team.within_case!([from_id, into_id])
            team.mergeable!(from_id, into_id)
            Actions.merge_entities(from_id:, into_id:)
          end
        end
      end

      # The entity curator's tool: records another spelling of one entity
      class AliasEntity < Base
        description 'Record another spelling (an abbreviation, a nickname, a name with a title) of ONE entity. ' \
                    'Use it only when the two records are different entities and the memories show that spelling ' \
                    'belongs to one of them.'
        parameter :entity_id, type: 'integer', description: 'Id of the entity the spelling belongs to'
        parameter :alias_text, type: 'string', description: 'The other spelling'

        def execute(entity_id:, alias_text:)
          decide(:alias_entity) do
            team.within_case!([entity_id])
            Actions.alias_entity(entity_id:, alias_text: HTM::Material.restored(alias_text))
          end
        end
      end

      # The entity curator's tool: two records are different things
      class KeepEntitiesSeparate < Base
        description 'Decide that two entity records are different real-world things that only have similar names. ' \
                    'Nothing is merged and the pair is not examined again.'
        parameter :entity_ids, type: 'string', description: 'Comma-separated ids of the two entity records'
        parameter :reason, type: 'string', description: 'How they differ'

        def execute(entity_ids:, reason:)
          decide(:keep_entities_separate) do
            ids = Tools.ids(entity_ids)
            team.within_case!(ids)
            Actions.keep_entities_separate(entity_ids: ids, team: team.slug).merge(reason:)
          end
        end
      end

      # The profile keeper's tool: adds an entry to the profile of the case's
      # entity. The entity and the source are the case's, never the model's.
      class AddProfileEntry < Base
        description 'Add one entry to the profile, taken from the memory shown. The memory is recorded as its source.'
        parameter :kind, type: 'string',
                         description: 'identity, attribute, relationship or instruction (only when the subject explicitly gave it)'
        parameter :content, type: 'string',
                            description: 'One plain sentence about the subject, with names and not pronouns'

        def execute(kind:, content:)
          decide(:add_profile_entry) do
            kase = team.case!
            Actions.add_profile_entry(entity_id: kase[:entity_id], node_id: kase[:node_id], kind:,
                                      content: HTM::Material.restored(content), robot_id: team.htm.robot_id)
          end
        end
      end

      # The profile keeper's tool: rewrites an entry the memory corrects or sharpens
      class EditProfileEntry < Base
        description 'Rewrite one entry of the profile that the memory shown corrects or sharpens. ' \
                    'The memory is added to the entry\'s sources.'
        parameter :entry_id, type: 'integer', description: 'Id of the entry to rewrite, as the profile lists it'
        parameter :content, type: 'string', description: 'The new sentence, with names and not pronouns'

        def execute(entry_id:, content:)
          decide(:edit_profile_entry) do
            kase = team.case!
            Actions.edit_profile_entry(entity_id: kase[:entity_id], entry_id:, node_id: kase[:node_id],
                                       content: HTM::Material.restored(content))
          end
        end
      end

      # The profile keeper's tool: removes an entry the memory shows is no longer true
      class RemoveProfileEntry < Base
        description 'Remove one entry of the profile that the memory shown proves is no longer true. ' \
                    'The removal can be undone.'
        parameter :entry_id, type: 'integer', description: 'Id of the entry to remove, as the profile lists it'
        parameter :reason, type: 'string', description: 'What in the memory shows the entry is no longer true'

        def execute(entry_id:, reason:)
          decide(:remove_profile_entry) do
            Actions.remove_profile_entry(entity_id: team.case![:entity_id], entry_id:).merge(reason:)
          end
        end
      end
    end
  end
end
