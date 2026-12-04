# Class HTM::Loaders::MarkdownLoader::Document <a id="class-HTM-Loaders-MarkdownLoader-Document"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/loaders/markdown_loader.rb |

A file read from disk, ready to sync into memory

## Attributes
### `content` [R] <a id="attribute-i-content"></a> <a id="content-instance_method"></a>
Returns the value of attribute content
- **`@return`** [Object] the current value of content

### `file_hash` [R] <a id="attribute-i-file_hash"></a> <a id="file_hash-instance_method"></a>
Returns the value of attribute file_hash
- **`@return`** [Object] the current value of file_hash

### `mtime` [R] <a id="attribute-i-mtime"></a> <a id="mtime-instance_method"></a>
Returns the value of attribute mtime
- **`@return`** [Object] the current value of mtime

### `path` [R] <a id="attribute-i-path"></a> <a id="path-instance_method"></a>
Returns the value of attribute path
- **`@return`** [Object] the current value of path

### `size` [R] <a id="attribute-i-size"></a> <a id="size-instance_method"></a>
Returns the value of attribute size
- **`@return`** [Object] the current value of size

## Public Class Methods
### `read(path, content)` <a id="method-c-read"></a> <a id="read-class_method"></a>
- **`@param`** `path` [String] expanded path of the file
- **`@param`** `content` [String] the file's text
- **`@return`** [Document]

## Public Instance Methods
### `changed_since?(source)` <a id="method-i-changed_since-3F"></a> <a id="changed_since?-instance_method"></a>
- **`@param`** `source` [HTM::Models::FileSource] the file's last recorded sync
- **`@return`** [Boolean] whether the content or mtime changed since that sync

### `source_attributes()` <a id="method-i-source_attributes"></a> <a id="source_attributes-instance_method"></a>
- **`@return`** [Hash] FileSource columns describing this version of the file
