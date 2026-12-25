# File Loading Example

This example demonstrates loading markdown files into HTM's long-term memory with automatic chunking, YAML frontmatter extraction, and source tracking.

**Source:** [`examples/04_file_loader_usage.rb`](https://github.com/madbomber/htm/blob/main/examples/04_file_loader_usage.rb)

## Overview

The file loading example shows:

- Loading single markdown files
- Loading directories with glob patterns
- YAML frontmatter extraction
- Querying nodes from loaded files
- Re-sync behavior (unchanged files are skipped) and forced reloads
- Unloading files from memory

## Running the Example

```bash
ruby examples/04_file_loader_usage.rb
# or, with the other standalone examples
asgard examples all
```

The example writes two sample markdown files (one with YAML frontmatter, one without) to a temporary directory, loads them, and unloads both and removes the directory at the end.

## Code Walkthrough

### Loading a Single File

```ruby
htm = HTM.new(robot_name: "FileLoaderDemo", working_memory_size: 128_000)

# Load a markdown file
result = htm.load_file(doc1_path)
# => {
#   file_path: ".../postgresql_guide.md",
#   file_source_id: 1,
#   chunks_created: 1,
#   chunks_updated: 0,
#   chunks_deleted: 0,
#   skipped: false
# }
```

### YAML Frontmatter

Files with frontmatter have metadata extracted automatically:

```markdown
---
title: PostgreSQL Guide
author: HTM Team
tags:
  - database
  - postgresql
---

# PostgreSQL Guide

Content starts here...
```

Access frontmatter via FileSource:

```ruby
source = HTM::Models::FileSource[result[:file_source_id]]
source.title            # => "PostgreSQL Guide"
source.author           # => "HTM Team"
source.frontmatter_tags # => ["database", "postgresql"]
source.frontmatter      # => { "title" => "...", ... }
```

### Loading a Directory

```ruby
# Load the markdown files in the demo directory (the default pattern is "**/*.md")
results = htm.load_directory(temp_dir, pattern: '*.md')
# => [
#   { file_path: ".../postgresql_guide.md", skipped: true, ... },  # already loaded
#   { file_path: ".../ruby_intro.md", chunks_created: 1, ... }
# ]

results.each do |r|
  status = r[:skipped] ? 'skipped' : "#{r[:chunks_created]} chunks"
  puts "   - #{File.basename(r[:file_path])}: #{status}"
end
```

### Querying Loaded Files

```ruby
# Get all nodes from a specific file
nodes = htm.nodes_from_file(doc1_path)

nodes.each_with_index do |node, idx|
  puts "   [#{idx}] #{node.content[0..50].gsub("\n", " ")}..."
end
```

### Re-Sync Behavior

HTM tracks file modification times for efficient updates:

```ruby
# Second load - skipped (unchanged)
htm.load_file(doc1_path)
# => { skipped: true, chunks_created: 0, ... }

# Force reload - re-syncs even though nothing changed
htm.load_file(doc1_path, force: true)
# => { skipped: false, chunks_updated: ..., ... }
```

After a file changes, `load_file` re-syncs it without `force:`: new chunks are created, unchanged chunks kept, and removed chunks soft-deleted (`chunks_created`, `chunks_updated`, `chunks_deleted`).


### Unloading Files

```ruby
# Soft delete all chunks from a file
count = htm.unload_file(doc2_path)
puts "   Chunks soft-deleted: #{count}"

htm.nodes_from_file(doc2_path).size  # => 0
```

## Chunking Configuration

```ruby
HTM.configure do |config|
  config.chunking.chunk_size = 1024    # Characters per chunk (default)
  config.chunking.chunk_overlap = 64   # Overlap between chunks (default)
end
```

Or via environment variables:

```bash
export HTM_CHUNKING__CHUNK_SIZE=512
export HTM_CHUNKING__CHUNK_OVERLAP=50
```

## Expected Output

```
==============================
== HTM File Loader Example ==
==============================

Environment: examples
Database: htm_examples
Job Backend: inline
Models: config (HTM's configuration)

1. Configuring HTM...
   Embeddings: lms (text-embedding-nomic-embed-text-v1.5)
   Tags:       lms (google/gemma-3-4b)

2. Initializing HTM...
   Robot: FileLoaderDemo (ID: 1)

3. Creating sample markdown files...
   Created: /var/folders/.../htm_file_loader_demo.../postgresql_guide.md
   Created: /var/folders/.../htm_file_loader_demo.../ruby_intro.md

4. Loading single file with frontmatter...
   File: postgresql_guide.md
   Source ID: 1
   Chunks created: 1
   Skipped: false
   Frontmatter title: PostgreSQL Guide
   Frontmatter author: HTM Team
   Frontmatter tags: database, postgresql

5. Loading directory...
   Directory: /var/folders/.../htm_file_loader_demo...
   Files processed: 2
   - postgresql_guide.md: skipped
   - ruby_intro.md: 1 chunks

...

10. Cleaning up...
    Removed temporary files

============================================================
Example completed successfully!
...
```

The providers, models, ids and chunk counts depend on your configuration and database.

## Command Line

```bash
# Load a single file
htm files load docs/guide.md

# Load directory
htm files load_dir docs/
htm files load_dir docs/ "**/*.md"

# List loaded files
htm files list

# Show file details
htm files info docs/guide.md

# Unload a file
htm files unload docs/guide.md

# Sync all files
htm files sync

# Show statistics
htm files stats

# Force reload
htm files load docs/guide.md --force
```

## See Also

- [File Loading Guide](../guides/file-loading.md)
- [Basic Usage Example](basic-usage.md)
- [Markdown Chunking](../guides/file-loading.md#chunking-strategy)
