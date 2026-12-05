# Module HTM::KnowledgeMemory <a id="module-HTM-KnowledgeMemory"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/knowledge_memory.rb |

HTM's provenance API: confirming memories, judging when something was first
mentioned, and walking a memory's timeline; plus the supersede and evidence
handling behind HTM#remember. Mixed into HTM; relies on the host's
@long_term_memory, @working_memory, @robot_id, #update_robot_activity and
#find_node!.

## Public Instance Methods
### `confirm(node_id, evidence:, reason: nil, confidence: nil)` <a id="method-i-confirm"></a> <a id="confirm-instance_method"></a>
Confirm a memory: upgrade it to asserted on the strength of other memories.
Each evidence node gets a confirms link to it that keeps the status it had
before.
- **`@param`** `node_id` [Integer] the active node to confirm
- **`@param`** `evidence` [Integer, Array<Integer>] nodes that confirm it (at least one)
- **`@param`** `reason` [String, nil] why the evidence settles it
- **`@param`** `confidence` [Float, nil] the node's new confidence (unchanged when nil)
- **`@raise`** [ValidationError] without evidence, or for unknown evidence or a bad confidence
- **`@raise`** [NotFoundError] when the node is not active
- **`@return`** [Hash] { node_id:, epistemic_status:, prior_status:, confidence:, evidence: }

**`@example`**
```ruby
htm.confirm(88, evidence: 91, reason: "Alice said so herself")
```

### `first_mention(topic, strategy: :fulltext, limit: 50, timeframe: nil)` <a id="method-i-first_mention"></a> <a id="first_mention-instance_method"></a>
When was something first mentioned, and can memory establish it?

Searches for `topic` and judges the matches: direct evidence is asserted or
extracted with a known event time, everything else is indirect. The first
mention is established only when no indirect evidence points earlier than the
earliest direct match.
- **`@param`** `topic` [String] what to look for
- **`@param`** `strategy` [Symbol] search strategy (:fulltext, :vector, :hybrid)
- **`@param`** `limit` [Integer] matches to judge at most
- **`@param`** `timeframe` [Object, nil] optional time filter (as for recall)
- **`@raise`** [ValidationError] for an empty topic or an invalid option
- **`@return`** [Hash] { topic:, established:, earliest_direct:, earlier_indirect:, earliest_known:, matches: }
(see HTM::Epistemics.first_mention)

**`@example`**
```ruby
answer = htm.first_mention("Alice moved to Berlin")
answer[:established] ? answer[:earliest_direct][:at] : answer[:earlier_indirect]
```

### `timeline(subject, strategy: :fulltext, limit: 5, max_depth: HTM::Timeline::MAX_DEPTH)` <a id="method-i-timeline"></a> <a id="timeline-instance_method"></a>
The history of a memory: the states it went through and the changes
(supersede, merge, archive) between them, oldest first
- **`@param`** `subject` [Integer, String] a node id (any node in the history,
retired or not) or a query whose top matches seed the histories
- **`@param`** `strategy` [Symbol] search strategy for a query (:fulltext, :vector, :hybrid)
- **`@param`** `limit` [Integer] matches to seed from for a query
- **`@param`** `max_depth` [Integer] links to follow at most from each seed
- **`@raise`** [ValidationError] for an empty subject or an invalid option
- **`@raise`** [NotFoundError] for an unknown node id
- **`@return`** [Array<Hash>] one { node_ids:, entries: } per distinct history;
entries are the states and transitions described in HTM::Timeline

**`@example`**
```ruby
htm.timeline("where does Alice live").first[:entries].each do |entry|
  puts entry[:type] == 'state' ? entry[:content] : "-- #{entry[:transition]}: #{entry[:reason]}"
end
```
