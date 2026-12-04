# Module HTM::SqlBuilder::Sparsevec <a id="module-HTM-SqlBuilder-Sparsevec"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/sql_builder.rb |

Conversion between dense embedding Arrays and pgvector sparsevec literals,
with the validation that keeps anything but finite numbers out of the SQL

## Public Class Methods
### `dense_length(pairs)` <a id="method-c-dense_length"></a> <a id="dense_length-class_method"></a>
- **`@param`** `pairs` [Array<Array(Integer, Float)>] 0-based [index, value] pairs
- **`@return`** [Integer] Length that reaches the highest index (0 when empty)

### `densify(pairs, size = dense_length(pairs))` <a id="method-c-densify"></a> <a id="densify-class_method"></a>
`size` zeros with `pairs` filled in; pairs past `size` are dropped
- **`@param`** `pairs` [Array<Array(Integer, Float)>] 0-based [index, value] pairs
- **`@param`** `size` [Integer] Length of the result (default: up to the highest index)
- **`@return`** [Array<Float>]

### `entries(embedding)` <a id="method-c-entries"></a> <a id="entries-class_method"></a>
The "position:value" entries of a sparsevec literal: 1-based positions, zeros
dropped
- **`@param`** `embedding` [Array<Numeric>] Dense embedding of finite numbers
- **`@return`** [Array<String>] e.g. ["1:0.1", "3:0.3"]

### `finite_number?(value)` <a id="method-c-finite_number-3F"></a> <a id="finite_number?-class_method"></a>
- **`@param`** `value` [Object]
- **`@return`** [Boolean] true if +value+ is a finite Numeric

### `pairs(text)` <a id="method-c-pairs"></a> <a id="pairs-class_method"></a>
The [index, value] pairs of a sparsevec literal, with 0-based indexes
- **`@param`** `text` [String] Sparsevec text (e.g., "{1:0.1,3:0.3}/2000")
- **`@raise`** [ArgumentError] If +text+ is not a sparsevec literal
- **`@return`** [Array<Array(Integer, Float)>]

### `parse_embedding(raw, length: nil)` <a id="method-c-parse_embedding"></a> <a id="parse_embedding-class_method"></a>
Parse a pgvector sparsevec literal into a dense Array
- **`@param`** `raw` [String, Array, nil] Sparsevec text (e.g., "{1:0.1,3:0.3}/2000")
- **`@param`** `length` [Integer, nil] Length of the returned Array; defaults to the
highest non-zero position
- **`@return`** [Array<Float>, nil] Dense embedding

### `sanitize_embedding(embedding, dimension: MAX_EMBEDDING_DIMENSION)` <a id="method-c-sanitize_embedding"></a> <a id="sanitize_embedding-class_method"></a>
Convert an embedding to a pgvector sparsevec literal

Validates that all values are finite numbers, drops zeros, and writes the
remaining values with 1-based positions. Only numbers reach the SQL, so the
result is safe to bind or quote.
- **`@param`** `embedding` [Array<Numeric>] Dense embedding vector
- **`@param`** `dimension` [Integer] Declared sparsevec dimension
- **`@raise`** [ArgumentError] If the embedding is empty, too long, or not numeric
- **`@return`** [String] Sparsevec literal (e.g., "{1:0.1,3:0.3}/2000")

### `validate_embedding_shape!(embedding, dimension)` <a id="method-c-validate_embedding_shape-21"></a> <a id="validate_embedding_shape!-class_method"></a>
Raise unless `embedding` is a non-empty Array no longer than `dimension`
- **`@param`** `embedding` [Object] Candidate embedding
- **`@param`** `dimension` [Integer] Declared sparsevec dimension
- **`@raise`** [ArgumentError] If the shape is wrong

### `validate_embedding_sparsity!(embedding)` <a id="method-c-validate_embedding_sparsity-21"></a> <a id="validate_embedding_sparsity!-class_method"></a>
Raise if `embedding` has more non-zero values than the HNSW index allows
- **`@param`** `embedding` [Array<Numeric>] Embedding of finite numbers
- **`@raise`** [ArgumentError] If there are more than MAX_SPARSE_NONZERO non-zero values

### `validate_embedding_values!(embedding)` <a id="method-c-validate_embedding_values-21"></a> <a id="validate_embedding_values!-class_method"></a>
Raise unless every value in `embedding` is a finite number
- **`@param`** `embedding` [Array] Candidate embedding
- **`@raise`** [ArgumentError] Naming up to five offending indexes
