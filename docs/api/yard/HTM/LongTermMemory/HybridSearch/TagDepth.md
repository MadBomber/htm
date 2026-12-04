# Module HTM::LongTermMemory::HybridSearch::TagDepth <a id="module-HTM-LongTermMemory-HybridSearch-TagDepth"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/hybrid_search.rb |

Hierarchical depth scoring of the tags a node matched

Scoring: For a query tag "database:postgresql:extensions" (3 levels):
*   Node with "database:postgresql:extensions" = 3/3 = 1.0
*   Node with "database:postgresql" = 2/3 = 0.67
*   Node with "database" = 1/3 = 0.33

## Public Class Methods
### `add_prefixes(depth_map, levels)` <a id="method-c-add_prefixes"></a> <a id="add_prefixes-class_method"></a>
Add an entry for each prefix of a tag, keeping the highest max_depth when a
prefix appears in several tags
- **`@param`** `depth_map` [Hash] Map of tag/prefix to depth info (modified in-place)
- **`@param`** `levels` [Array<String>] The tag split into its levels
- **`@return`** [void]

### `map(extracted_tags)` <a id="method-c-map"></a> <a id="map-class_method"></a>
Build a map of tag prefixes to their depth information

For tag "database:postgresql:extensions":
*   "database" => { depth: 1, max_depth: 3 }
*   "database:postgresql" => { depth: 2, max_depth: 3 }
*   "database:postgresql:extensions" => { depth: 3, max_depth: 3 }
- **`@param`** `extracted_tags` [Array<String>] Tags extracted from query
- **`@return`** [Hash] Map of tag/prefix to depth info

### `parent_score(tag, depth_map)` <a id="method-c-parent_score"></a> <a id="parent_score-class_method"></a>
- **`@param`** `tag` [String] A tag not in the depth map
- **`@param`** `depth_map` [Hash] Map of tag/prefix to depth info
- **`@return`** [Float] the best levels / max_depth over the prefixes the tag
is a parent of; 0.0 when it is a parent of none

### `score(matched_tags, depth_map)` <a id="method-c-score"></a> <a id="score-class_method"></a>
Calculate depth score for a node's matched tags

The score is based on how deeply the matched tags align with the extracted
query tags. More levels matched = higher score.
- **`@param`** `matched_tags` [Array<String>] Tags the node has that matched
- **`@param`** `depth_map` [Hash] Map of tag/prefix to depth info
- **`@return`** [Float] Normalized score (0.0 to 1.0)

### `tag_score(tag, depth_map)` <a id="method-c-tag_score"></a> <a id="tag_score-class_method"></a>
- **`@param`** `tag` [String] A tag the node matched
- **`@param`** `depth_map` [Hash] Map of tag/prefix to depth info
- **`@return`** [Float] depth / max_depth for a tag in the map (e.g.
"database:postgresql" for query tag "database:postgresql:extensions"
gives 2/3), else its score as a parent of an extracted tag
