# Module HTM::LongTermMemory::RelevanceScorer::HierarchicalJaccard <a id="module-HTM-LongTermMemory-RelevanceScorer-HierarchicalJaccard"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/relevance_scorer.rb |

Weighted hierarchical Jaccard similarity between two sets of tags

Compares hierarchical tags ("a:b:c") accounting for partial matches at
different levels.

Performance: O(n*m) where n,m are tag counts, but with:
*   Pre-computed splits to avoid repeated String#split
*   Comparison limited to tags sharing a root category
*   Set-based exact match fast path

## Constants
### `NON_MATCHING_ROOT_WEIGHT` <a id="constant-NON_MATCHING_ROOT_WEIGHT"></a> <a id="NON_MATCHING_ROOT_WEIGHT-constant"></a>
Weight a tag left out for its different root category adds, with no similarity

## Public Class Methods
### `level_similarity(parts_a, parts_b)` <a id="method-c-level_similarity"></a> <a id="level_similarity-class_method"></a>
Similarity between two pre-split hierarchical tags
- **`@param`** `parts_a` [Array<String>] First tag hierarchy (pre-split)
- **`@param`** `parts_b` [Array<String>] Second tag hierarchy (pre-split)
- **`@return`** [Array(Float, Float)] [similarity, weight] both in range 0.0-1.0:
the share of levels in common from the root, and 1 / the deeper depth

### `similarity(set_a, set_b)` <a id="method-c-similarity"></a> <a id="similarity-class_method"></a>
- **`@param`** `set_a` [Array<String>] First set of hierarchical tags
- **`@param`** `set_b` [Array<String>] Second set of hierarchical tags
- **`@return`** [Float] Weighted similarity (0.0-1.0)

### `split(tags)` <a id="method-c-split"></a> <a id="split-class_method"></a>
- **`@param`** `tags` [Array<String>] Hierarchical tags ("a:b:c")
- **`@return`** [Array<Array<String>>] each tag split into its levels

### `sum_terms(terms)` <a id="method-c-sum_terms"></a> <a id="sum_terms-class_method"></a>
Totals of the terms, added in order one at a time
- **`@param`** `terms` [Array<Array(Float, Float)>] [similarity * weight, weight] terms
- **`@return`** [Array(Float, Float)] [weighted similarity, weights]

### `tag_terms(parts_a, hierarchies_b, roots_b)` <a id="method-c-tag_terms"></a> <a id="tag_terms-class_method"></a>
The [similarity * weight, weight] terms one tag of set A adds

The tag is compared with the B tags sharing its root category, or with every B
tag when none does. Each B tag left out adds NON_MATCHING_ROOT_WEIGHT with no
similarity.
- **`@param`** `parts_a` [Array<String>] Tag hierarchy from set A
- **`@param`** `hierarchies_b` [Array<Array<String>>] Tag hierarchies of set B
- **`@param`** `roots_b` [Hash{String => Array<Array<String>>}] hierarchies_b by root
- **`@return`** [Array<Array(Float, Float)>]

### `terms(set_a, set_b)` <a id="method-c-terms"></a> <a id="terms-class_method"></a>
The [similarity * weight, weight] terms of every tag of set A
- **`@param`** `set_a` [Array<String>] First set of hierarchical tags
- **`@param`** `set_b` [Array<String>] Second set of hierarchical tags
- **`@return`** [Array<Array(Float, Float)>]
