# Class HTM::Loaders::MarkdownChunker::Splitter <a id="class-HTM-Loaders-MarkdownChunker-Splitter"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/loaders/markdown_chunker.rb |

Splits one normalized text into chunks

## Public Instance Methods
### `chunks()` <a id="method-i-chunks"></a> <a id="chunks-instance_method"></a>
- **`@return`** [Array<Hash>] :text and :cursor for each non-blank chunk

### `initialize(text, chunk_size, chunk_overlap)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `text` [String] normalized text
- **`@param`** `chunk_size` [Integer]
- **`@param`** `chunk_overlap` [Integer]
- **`@return`** [Splitter] a new instance of Splitter
