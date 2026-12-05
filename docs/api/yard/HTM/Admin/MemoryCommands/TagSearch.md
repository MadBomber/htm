# Class HTM::Admin::MemoryCommands::TagSearch <a id="class-HTM-Admin-MemoryCommands-TagSearch"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Admin::MemoryCommands::Base](Base.md) |
| **Defined in** | lib/htm/admin/memory_commands/tag_search.rb |

Commands that search by tag: list and fuzzy-search tags, the most used tags
and tags used together, and the memories carrying tags

**`@example`**
```ruby
HTM::Admin::MemoryCommands::TagSearch.new.tagged(%w[database:postgresql], match: "all")
```

## Constants
### `MATCHES` <a id="constant-MATCHES"></a> <a id="MATCHES-constant"></a>
Not documented.

## Public Instance Methods
### `list(prefix = nil)` <a id="method-i-list"></a> <a id="list-instance_method"></a>
Every tag (or those under `prefix`) with how many memories carry it
- **`@return`** [Hash] { prefix:, count:, tags: }

### `pairs(min_shared_nodes: 2, limit: 50)` <a id="method-i-pairs"></a> <a id="pairs-instance_method"></a>
Pairs of tags used together on the same memories, most shared first
- **`@return`** [Hash] { count:, relationships: }

### `popular(limit: 20, timeframe: nil)` <a id="method-i-popular"></a> <a id="popular-instance_method"></a>
The most used tags, optionally counting only memories from `timeframe`
- **`@return`** [Hash] { timeframe:, count:, tags: }

### `search(query, limit: 20, min_similarity: 0.3)` <a id="method-i-search"></a> <a id="search-instance_method"></a>
Tags whose names resemble `query` (typo-tolerant trigram match)
- **`@return`** [Hash] { query:, count:, tags: }

### `tagged(tags, match: 'any', limit: 20, timeframe: nil)` <a id="method-i-tagged"></a> <a id="tagged-instance_method"></a>
Memories carrying any (or all) of `tags`, ranked by relevance
- **`@raise`** [ArgumentError] for an unknown match
- **`@return`** [Hash] { tags:, match:, count:, results: }

### `topic(topic, limit: 20, min_similarity: 0.3, **mode)` <a id="method-i-topic"></a> <a id="topic-instance_method"></a>
Memories under a topic: tags starting with `topic`, exactly `topic`, or
(fuzzy) tags resembling it
- **`@param`** `mode` [Hash] exact: or fuzzy:
- **`@return`** [Hash] { topic:, count:, results: }
