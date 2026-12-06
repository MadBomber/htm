# Module HTM::Loaders::FrontmatterPeople <a id="module-HTM-Loaders-FrontmatterPeople"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/loaders/frontmatter_people.rb |

The people a file's YAML frontmatter names, such as its authors.

Chunk text never holds the frontmatter (MarkdownLoader keeps it on the file
source), so entity extraction cannot see who wrote a file. While entity
extraction is enabled and person is an entity type, the loader links each
person named under one of the entity.frontmatter_people keys (default: author,
authors) to the file's first chunk, as a mention without offsets. `htm
entities rebuild` links them again (GenerateEntitiesJob.rebuild asks
.mentions).

A value is a name, a list of names, or a list of hashes with a "name".

## Constants
### `PERSON` <a id="constant-PERSON"></a> <a id="PERSON-constant"></a>
Not documented.

## Public Class Methods
### `enabled?(config = HTM.config)` <a id="method-c-enabled-3F"></a> <a id="enabled?-class_method"></a>
Whether frontmatter people are linked at all
- **`@param`** `config` [HTM::Config]
- **`@return`** [Boolean]

### `link(htm, source, frontmatter)` <a id="method-c-link"></a> <a id="link-class_method"></a>
Links the frontmatter's people to the first chunk of a file source
- **`@param`** `htm` [HTM] the instance the file is loaded through
- **`@param`** `source` [HTM::Models::FileSource]
- **`@param`** `frontmatter` [Hash, nil]
- **`@return`** [Integer] people linked (0 when disabled or the file has no chunk)

### `mentions(node)` <a id="method-c-mentions"></a> <a id="mentions-class_method"></a>
The frontmatter people of a node, as mentions for
HTM::EntityResolver.link_mentions: none unless the node is the first chunk of
a file source
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [Array<Hash>] { text:, canonical_name:, type:, confidence: }

### `name_of(value, max_length)` <a id="method-c-name_of"></a> <a id="name_of-class_method"></a>
A frontmatter value as a person's name
- **`@param`** `value` [String, Hash, Object] a name, or a hash with a "name"
- **`@param`** `max_length` [Integer]
- **`@return`** [String, nil] nil for a blank, generic or too long name

### `names(frontmatter, config: HTM.config, keys: config.entity_frontmatter_people, max_length: config.entity_max_name_length)` <a id="method-c-names"></a> <a id="names-class_method"></a>
The people a frontmatter names, in order, each once
- **`@param`** `frontmatter` [Hash, nil] string keys, as MarkdownLoader parses it
- **`@param`** `config` [HTM::Config] where keys and max_length come from
- **`@param`** `keys` [Array<String>] the frontmatter keys that hold people
- **`@param`** `max_length` [Integer] longer names are dropped
- **`@return`** [Array<String>] normalized names
