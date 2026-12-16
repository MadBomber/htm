# Module HTM::PropositionContext <a id="module-HTM-PropositionContext"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/proposition_context.rb |

What the proposition extractor is shown beside a node's content, so that each
fact it extracts can stand on its own:

*   preceding_context: the text just before the node, for resolving references
    ("it", "that change"); nothing is extracted from it
*   observed_on: when the node's content happened (occurred_at), the anchor
    for rewriting "yesterday" as a date
*   speaker: who said the content, when the caller recorded it
*   existing: the nearest propositions already stored, for avoiding duplicates

Preceding context is known for a file chunk only (the previous chunk of the
same file). The schema has no sessions, so the messages before a remembered
conversation turn are not found here; a caller who has them passes them to
HTM::PropositionService.extract itself.

- **`@see`** `HTM::PropositionService`
- **`@see`** `HTM::Jobs::GeneratePropositionsJob`

## Constants
### `ELLIPSIS` <a id="constant-ELLIPSIS"></a> <a id="ELLIPSIS-constant"></a>
What marks a preceding context that was cut

## Public Class Methods
### `existing(node, limit: HTM.config.proposition_existing_limit)` <a id="method-c-existing"></a> <a id="existing-class_method"></a>
The stored propositions nearest a node by embedding. It costs one vector
query, so it is off unless proposition.existing_limit is set; a node that has
no embedding yet has none.
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `limit` [Integer] most propositions to return; 0 for none
(default: proposition.existing_limit)
- **`@return`** [Array<String>] nearest first

### `for(node)` <a id="method-c-for"></a> <a id="for-class_method"></a>
The extraction context of a node
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [Hash] preceding_context: [String], observed_on: [Time],
speaker: [String, nil], existing: [Array<String>]

### `preceding_context(node, limit: HTM.config.proposition_context_limit)` <a id="method-c-preceding_context"></a> <a id="preceding_context-class_method"></a>
The end of the text just before a node: for a file chunk, the previous chunk
of its file
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `limit` [Integer] most characters to return; 0 for none
(default: proposition.context_limit)
- **`@return`** [String] "" when nothing precedes the node

### `previous_chunk(node)` <a id="method-c-previous_chunk"></a> <a id="previous_chunk-class_method"></a>
The active chunk just before a file chunk in its file
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [HTM::Models::Node, nil] nil for the first chunk and for a
node that is not a file chunk

### `speaker(node)` <a id="method-c-speaker"></a> <a id="speaker-class_method"></a>
Who said a node's content: its metadata.speaker, set by the caller
(remember(text, metadata: { speaker: "user" }))
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [String, nil]

### `tail(text, limit)` <a id="method-c-tail"></a> <a id="tail-class_method"></a>
The last `limit` characters of a text, starting at a word when the text had to
be cut. The end is kept because what a reference points at is usually close
before it.
- **`@param`** `text` [String, nil]
- **`@param`** `limit` [Integer]
- **`@return`** [String] the whole text when it fits; ELLIPSIS before a cut one
