# Module HTM::Profile::Rules <a id="module-HTM-Profile-Rules"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/profile/rules.rb |

What a profile write must satisfy. Every check raises HTM::ProfileError with a
message that says what is wrong and what the limit is, and a #reason a caller
can branch on, so a robot maintaining a profile can correct itself.

*   the kind is one of HTM::Profile::KINDS
*   the content is one line of at most profile.max_entry_length characters
*   the profile holds at most profile.max_entries entries; a full profile
    takes no new entry (nothing is removed to make room)
*   a profile does not say the same thing twice
*   every source given is an active node
*   an instruction cites at least one active node: it is recorded only when it
    was explicitly given, and the node is where

## Constants
### `SOURCED_KINDS` <a id="constant-SOURCED_KINDS"></a> <a id="SOURCED_KINDS-constant"></a>
The kinds of entry recorded only with an active node to back them

## Public Class Methods
### `cited!(kind, ids)` <a id="method-c-cited-21"></a> <a id="cited!-class_method"></a>
- **`@param`** `kind` [String] normalized
- **`@param`** `ids` [Array<Integer>] the entry's source node ids
- **`@raise`** [HTM::ProfileError] (:instruction_without_source) for an instruction no active node backs
- **`@return`** [nil]

### `content!(content, limits)` <a id="method-c-content-21"></a> <a id="content!-class_method"></a>
The content as stored: on one line, runs of whitespace as one space. An entry
is one line of a context, so a line break in it could pass for another entry.
- **`@param`** `content` [String]
- **`@param`** `limits` [Limits]
- **`@raise`** [HTM::ProfileError] (:blank_content, :content_too_long)
- **`@return`** [String]

### `kind!(kind)` <a id="method-c-kind-21"></a> <a id="kind!-class_method"></a>
- **`@param`** `kind` [String, Symbol]
- **`@raise`** [HTM::ProfileError] (:unknown_kind)
- **`@return`** [String] the kind, normalized

### `room!(profile)` <a id="method-c-room-21"></a> <a id="room!-class_method"></a>
- **`@param`** `profile` [Profile]
- **`@raise`** [HTM::ProfileError] (:profile_full) when the profile takes no more entries
- **`@return`** [nil]

### `sources!(ids)` <a id="method-c-sources-21"></a> <a id="sources!-class_method"></a>
The sources a write gives, checked
- **`@param`** `ids` [Array<Integer, String>, Integer, String, nil]
- **`@raise`** [HTM::ProfileError] (:invalid_source, :unknown_source) when one is not an active node
- **`@return`** [Array<Integer>] distinct, sorted

### `unique!(profile, kind, content, except: nil)` <a id="method-c-unique-21"></a> <a id="unique!-class_method"></a>
- **`@param`** `profile` [Profile]
- **`@param`** `kind` [String] normalized
- **`@param`** `content` [String] normalized
- **`@param`** `except` [Integer, nil] id of the entry being edited
- **`@raise`** [HTM::ProfileError] (:duplicate) when another entry of that kind says the same, whatever the case
- **`@return`** [nil]
