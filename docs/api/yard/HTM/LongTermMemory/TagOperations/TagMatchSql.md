# Module HTM::LongTermMemory::TagOperations::TagMatchSql <a id="module-HTM-LongTermMemory-TagOperations-TagMatchSql"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/tag_operations.rb |

The UNION parts of the query that matches stored tags to tags extracted from a
search query. Each part is [SQL, bind params], or nil when it has nothing to
match.

## Public Class Methods
### `component(components)` <a id="method-c-component"></a> <a id="component-class_method"></a>
- **`@param`** `components` [Array<String>] Tag levels
- **`@return`** [Array(String, Array), nil] the tags with a component at any level

### `component_params(component)` <a id="method-c-component_params"></a> <a id="component_params-class_method"></a>
- **`@param`** `component` [String] Tag level
- **`@return`** [Array<String>] Bind params matching the component as the whole
tag, its root, its leaf, or a middle level (LIKE wildcards escaped)

### `name_in(names, priority)` <a id="method-c-name_in"></a> <a id="name_in-class_method"></a>
- **`@param`** `names` [Array<String>] Tag names
- **`@param`** `priority` [Integer] Priority column value
- **`@return`** [Array(String, Array), nil] the tags named +names+

### `parent_paths(levels)` <a id="method-c-parent_paths"></a> <a id="parent_paths-class_method"></a>
- **`@param`** `levels` [Array<String>] A tag split into its levels
- **`@return`** [Array<String>] The paths of the tag's ancestors, root first
(["a", "b", "c"] => ["a", "a:b"])

### `trigram(components, min_similarity)` <a id="method-c-trigram"></a> <a id="trigram-class_method"></a>
- **`@param`** `components` [Array<String>] Tag levels
- **`@param`** `min_similarity` [Float] Minimum trigram similarity (clamped to 0.0-1.0)
- **`@return`** [Array(String, Array), nil] the tags similar to a component

### `union(parts, limit)` <a id="method-c-union"></a> <a id="union-class_method"></a>
- **`@param`** `parts` [Array<Array(String, Array)>] [SQL, bind params] parts
- **`@param`** `limit` [Integer] Maximum tag names
- **`@return`** [Array(String, Array), nil] the distinct tag names any part
selects, sorted; nil without parts
