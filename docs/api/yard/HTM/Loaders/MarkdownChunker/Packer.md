# Class HTM::Loaders::MarkdownChunker::Packer <a id="class-HTM-Loaders-MarkdownChunker-Packer"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/loaders/markdown_chunker.rb |

Packs adjacent pieces (each at most chunk_size) into chunks of at most
chunk_size, starting each chunk with the previous one's trailing pieces that
fit in chunk_overlap

## Public Instance Methods
### `chunks()` <a id="method-i-chunks"></a> <a id="chunks-instance_method"></a>
- **`@return`** [Array<Range>]

### `initialize(pieces, chunk_size, chunk_overlap)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `pieces` [Array<Range>] contiguous ranges
- **`@param`** `chunk_size` [Integer]
- **`@param`** `chunk_overlap` [Integer]
- **`@return`** [Packer] a new instance of Packer
