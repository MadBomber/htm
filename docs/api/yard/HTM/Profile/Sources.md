# Module HTM::Profile::Sources <a id="module-HTM-Profile-Sources"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/profile/sources.rb |

The nodes profile entries cite, and which of them still count.

A source counts while it is an active node. One the consolidator or the
archivist folded into another node (a merged_into or archived_into link)
counts through the node that replaced it, since that node carries the fact. A
node that was forgotten or superseded does not count: what it said was
withdrawn or is no longer true.

## Constants
### `LIVE_SQL` <a id="constant-LIVE_SQL"></a> <a id="LIVE_SQL-constant"></a>
Of the node ids bound to it, those that are active or were folded, directly or
through further folded nodes, into an active node

### `MAX_CHAIN` <a id="constant-MAX_CHAIN"></a> <a id="MAX_CHAIN-constant"></a>
Longest chain of merged_into / archived_into links followed

## Public Class Methods
### `active(ids)` <a id="method-c-active"></a> <a id="active-class_method"></a>
- **`@param`** `ids` [Array<Integer>] node ids
- **`@return`** [Array<Integer>] those that are active nodes, sorted

### `ids!(value)` <a id="method-c-ids-21"></a> <a id="ids!-class_method"></a>
Source node ids as a caller gives them, as distinct positive Integers
- **`@param`** `value` [Array<Integer, String>, Integer, String, nil]
- **`@raise`** [HTM::ProfileError] (:invalid_source) for anything that is not a positive whole number
- **`@return`** [Array<Integer>] sorted

### `live(ids)` <a id="method-c-live"></a> <a id="live-class_method"></a>
- **`@param`** `ids` [Array<Integer>] node ids
- **`@return`** [Array<Integer>] those that still count as sources, sorted
