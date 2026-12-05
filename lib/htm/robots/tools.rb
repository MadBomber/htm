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

        # Runs the action and records it; a refused action is reported back
        # to the model as an error instead of raising
        def decide(decision)
          result = yield
          team.record(decision, result)
          result
        rescue ArgumentError, Sequel::Error => e
          { error: e.message }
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
            Actions.merge_nodes(keep_id:, drop_ids: Tools.ids(drop_ids), content:, robot_id: team.htm.robot_id)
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
            Actions.supersede_node(stale_id:, current_id:, reason:, transition:, robot_id: team.htm.robot_id,
                                   allow_weaker: false)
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
            Actions.archive_nodes(htm: team.htm, node_ids: Tools.ids(node_ids), summary:, confidence:)
          end
        end
      end
    end
  end
end
