# Class HTM::Loaders::MarkdownChunker <a id="class-HTM-Loaders-MarkdownChunker"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/loaders/markdown_chunker.rb |

Markdown-aware text chunker

Splits text into chunks of at most chunk_size characters, cutting at the
coarsest markdown boundary that makes the pieces fit: headers, closing code
fences, horizontal rules, blank lines, then sentence ends. Lines, words and
finally raw characters are used only for a single sentence longer than
chunk_size, so chunks start and end on sentences whenever possible. Chunk
overlap carries whole trailing pieces (sentences, paragraphs) into the next
chunk, never partial ones.

**@example Basic usage**
```ruby
chunker = MarkdownChunker.new
chunks = chunker.chunk("# Header\n\nParagraph text.\n\n## Subheader\n\nMore text.")
```

**@example With custom chunk size**
```ruby
chunker = MarkdownChunker.new(chunk_size: 512, chunk_overlap: 50)
chunks = chunker.chunk(long_text)
```

**@example With cursor positions**
```ruby
chunker = MarkdownChunker.new
chunks = chunker.chunk_with_metadata(text)
# => [{ text: "...", cursor: 0 }, { text: "...", cursor: 156 }]
```

## Constants
### `BOUNDARIES` <a id="constant-BOUNDARIES"></a> <a id="BOUNDARIES-constant"></a>
Places to cut, coarsest first; each cut falls at the end of a match

### `HEADING` <a id="constant-HEADING"></a> <a id="HEADING-constant"></a>
Not documented.

### `SENTENCE_END` <a id="constant-SENTENCE_END"></a> <a id="SENTENCE_END-constant"></a>
End of a sentence: terminal punctuation, optional closing quotes, brackets or
emphasis, whitespace, then a capitalized word or a lowercase list/figure-panel
label such as "b," or "c)"

## Attributes
### `chunk_overlap` [R] <a id="attribute-i-chunk_overlap"></a> <a id="chunk_overlap-instance_method"></a>
Returns the value of attribute chunk_overlap.

### `chunk_size` [R] <a id="attribute-i-chunk_size"></a> <a id="chunk_size-instance_method"></a>
Returns the value of attribute chunk_size.

## Public Class Methods
### `normalize(text)` <a id="method-c-normalize"></a> <a id="normalize-class_method"></a>
Prepare text for splitting
- **`@param`** `text` [String, nil]
- **`@return`** [String, nil] text with normalized line endings, or nil when blank

### `settings(**given)` <a id="method-c-settings"></a> <a id="settings-class_method"></a>
Chunk sizes to use: the given ones, falling back to HTM.configuration for any
left nil
- **`@return`** [Hash] :chunk_size and :chunk_overlap

## Public Instance Methods
### `chunk(text)` <a id="method-i-chunk"></a> <a id="chunk-instance_method"></a>
Split text into markdown-aware chunks (text only)
- **`@param`** `text` [String] Text to chunk
- **`@return`** [Array<String>] Array of text chunks

### `chunk_with_metadata(text)` <a id="method-i-chunk_with_metadata"></a> <a id="chunk_with_metadata-instance_method"></a>
Split text into chunks with their positions
- **`@param`** `text` [String] Text to chunk
- **`@return`** [Array<Hash>] :text (stripped chunk) and :cursor (character
offset of the chunk's first character in the line-ending-normalized text)

### `initialize(chunk_size: nil, chunk_overlap: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `chunk_size` [Integer] Maximum characters per chunk (default: from config or 1024)
- **`@param`** `chunk_overlap` [Integer] Character overlap between chunks (default: from config or 64)
- **`@raise`** [ArgumentError]
- **`@return`** [MarkdownChunker] a new instance of MarkdownChunker
