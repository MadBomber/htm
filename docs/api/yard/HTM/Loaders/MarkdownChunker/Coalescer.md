# Class HTM::Loaders::MarkdownChunker::Coalescer <a id="class-HTM-Loaders-MarkdownChunker-Coalescer"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/loaders/markdown_chunker.rb |

Joins adjacent chunks that fit together, such as a heading split from the long
section it introduces. Works back to front so a heading joins the text after
it; text never joins a following chunk that opens a new section.

## Constants
### `BODY_LINE` <a id="constant-BODY_LINE"></a> <a id="BODY_LINE-constant"></a>
Not documented.

## Public Instance Methods
### `call(chunks)` <a id="method-i-call"></a> <a id="call-instance_method"></a>
- **`@param`** `chunks` [Array<Range>] chunk ranges in text order
- **`@return`** [Array<Range>]

### `initialize(text, chunk_size)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `text` [String] the text the chunks index into
- **`@param`** `chunk_size` [Integer]
- **`@return`** [Coalescer] a new instance of Coalescer
