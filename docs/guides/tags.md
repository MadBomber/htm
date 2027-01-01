# Hierarchical Tags

HTM uses a hierarchical tagging system to organize memories semantically. Tags use colon-separated namespaces (like `database:postgresql:extensions`) enabling both specific and broad queries.

## Overview

The tagging system provides:

- **Hierarchical organization**: `category:subcategory:topic`
- **LLM-powered extraction**: Tags auto-generated from content
- **Ontology awareness**: New tags consider existing taxonomy
- **Prefix queries**: Find all `database:*` tags easily
- **Visualization**: Export as text tree, Mermaid, SVG, or an interactive HTML graph

## Quick Start

```ruby
htm = HTM.new(robot_name: "Tag Demo")

# Tags are auto-extracted from content
htm.remember("PostgreSQL supports JSON and vector search via pgvector.")
# Auto-tags: ["database:postgresql:json", "database:postgresql:pgvector",
#             "search:vector"]

# Or specify tags manually
htm.remember(
  "Redis is an in-memory data store.",
  tags: ["database:redis", "database:nosql", "caching"]
)

# Find memories by tag
results = htm.long_term_memory.search_by_tags(tags: ["database:postgresql"])
```

## Tag Format

### Hierarchical Structure

Tags use colon (`:`) as the hierarchy separator:

```
category:subcategory:topic
    │         │        │
    └─────────┴────────┴── More specific →
```

**Examples:**
- `database:postgresql`
- `database:postgresql:extensions`
- `database:postgresql:extensions:pgvector`
- `programming:ruby:gems`
- `api:rest:authentication`

### Naming Conventions

- **Lowercase**: Only `a-z`, `0-9` and hyphens in each level (`HTM::TagService::TAG_FORMAT`)
- **Singular nouns**: `database` not `databases`. The prompt asks the model for singular forms; HTM stores what it answers. The [tag curator](robot-teams.md) merges the plurals that slip through
- **Hierarchical**: Most general → most specific
- **Depth**: At most `tag.max_depth` levels (default 4, `HTM_TAG__MAX_DEPTH`)
- **No repeats**: A level may not appear twice, and the root may not equal the leaf
- **Descriptive**: Clear, semantic meaning

Extracted tags that break these rules are dropped (and logged). `HTM::TagService.valid_tag?(tag)` checks a tag.

## Automatic Tag Extraction

HTM uses LLM to automatically extract relevant tags from content:

```ruby
HTM.configure do |config|
  config.tag.provider = :lms  # or :openai, :anthropic, :claude_code, etc.
  config.tag.model = 'google/gemma-3-4b'
end

# Tags extracted automatically
htm.remember("Ruby on Rails uses ActiveRecord for database access.")
# Extracted: ["programming:ruby:rails", "database:orm:activerecord",
#             "web:framework:rails"]
```

### Subject, Not Form

The prompt asks what a text is **about**: people's activities, places, projects, objects, topics. It rules out tags for the **kind** of text (conversation, message, question, greeting, small talk), because a tag that fits every turn of a chat says nothing about any of them.

```ruby
htm.remember("Took the kids camping at Lake Tahoe last weekend, Max caught his first fish.")
# Wanted:     ["family:parenting", "travel:camping"]
# Ruled out:  ["communication:conversation:small-talk"]
```

The model may return up to five tags, or none: for a text with no subject ("Hi! How are you?") the prompt asks for the word `NONE`, and the node gets no extracted tags. `HTM::TagService` reads `NONE`, in any case, as no tags, from a custom extractor too.

Tags already stored are not changed. `htm tags rebuild` extracts them again with the current prompt.

### Ontology Awareness

The tag extractor receives up to 20 existing tags to maintain consistency:

```ruby
# First memory creates initial tags
htm.remember("PostgreSQL is a relational database.")
# Tags: ["database:postgresql", "database:relational"]

# Later memories align with existing ontology
htm.remember("MySQL is also a relational database.")
# Tags: ["database:mysql", "database:relational"]  # Reuses existing structure
```

**Over-used tags are not offered.** A tag that a large part of the memories carries would be reused for the next one, and the next. So a tag linked to more than `tag.max_sample_share` of the memories (default 0.2, `HTM_TAG__MAX_SAMPLE_SHARE`) is left out of the list the model is shown. The tag stays on its nodes, and the model may still choose it by itself.

- The share is measured over the newest 1,000 active memories, propositions included, so the check costs the same in a large database as in a small one.
- A tag on fewer than 10 of them is always offered: in a store of a few memories every tag is on a large share.
- In a store about one subject the main tag of that subject passes the limit too. Raise the share there, or set it to `1.0` to turn the limit off.

### Reserved Tags

An application can have tags that do not come from a model, such as those somebody wrote into a note. Reserve their prefix, and HTM leaves them alone:

```ruby
HTM.configure do |config|
  config.tag.reserved_prefixes = ["filed"]                    # in every namespace
  config.reserved_tag_prefixes = lambda do |namespace|        # and in one of them
    namespace == "notes" ? ["obsidian"] : []
  end
end
```

A tag is reserved when it is one of the prefixes or below one: `obsidian` and `obsidian:garden`, but not `obsidian-plugin`.

- The tagging model is not shown reserved tags, and one in its answer is dropped.
- The [robot teams](robot-teams.md) do not pair, merge or group by them, do not show them in a brief, and a digest does not take them over. `merge_tags` refuses a merge that would move a tag out of a reserved prefix or into one.
- `popular_tags` leaves them out.
- Your application adds and removes them like any other tag (`remember(tags:)`, `Node#add_tags`, `Node#remove_tag`), and searches find them.

The callable runs often, several times for one tagging job, so it should be quick.

[Propositions that inherit tags](propositions.md) keep them when their source loses them. To take them off as well:

```ruby
HTM::TagPropagation.withdraw(node_id, ["obsidian:garden"])
```

A proposition keeps a tag that another of its sources has.

### Custom Tag Extractor

Provide your own tag extraction logic:

```ruby
HTM.configure do |config|
  config.tag_extractor = lambda do |text, existing_ontology|
    # Your custom logic here
    # Return an Array<String> (or a newline-separated String)
    ["custom:tag:one", "custom:tag:two"]
  end
end
```

The result still passes through `HTM::TagService`, which validates each tag.

An extractor that also has a `batch(texts, existing_ontology)` method can tag the propositions of a memory with one call; see [Embeddings and Tags of Propositions](propositions.md#embeddings-and-tags-of-propositions).

## Tagging from a Published Vocabulary

By default the model makes up each tag, one memory at a time, and in a specialist collection many tags end up on a single memory. Where a field has a curated subject taxonomy, such as MeSH in medicine, HTM can choose tags from it instead.

1. Load the vocabulary: `HTM::DomainImport.run(:mesh, "desc2026.gz", as: :vocabulary, name: "mesh")` (see [Published Standards](standards.md)).
2. Name it in a [domain profile](domains.md) with `tag_vocabulary` and activate the profile.
3. Set `tag.mode`.

```yaml
# config/domains/medicine.yml
name: medicine
tag_vocabulary:
  name: mesh
  max_depth: 8                      # offer no term below this level (default: no limit)
  stop: [Humans, Male, Female, Animals, D051379]   # never offer these, by label or identifier
```

```ruby
HTM.configure do |config|
  config.domain.path     = "config/domains"
  config.domain.profiles = %w[medicine general]
  config.tag.mode        = :controlled
end
```

| `tag.mode` | Where tags come from |
|------------|----------------------|
| `free` (default) | The model makes them up, in the style of the existing tags |
| `controlled` | Only terms of the active profiles' vocabularies |
| `mixed` | A vocabulary term where one fits, else a tag as in `free` |

`tag_vocabulary: mesh` is enough when no limits are needed. `controlled` and `mixed` without a profile that names a vocabulary are a configuration error. When [namespaces have different domains](domains.md#a-domain-for-each-namespace), one configured domain with a vocabulary is enough, and a namespace whose domain has none is tagged as in `free`. Vocabularies assigned only at run time are not known when the configuration loads: set `tag.mode` in `HTM.configure` then, not in a file.

**How a tag is chosen.** A vocabulary is far too large for a prompt, so PostgreSQL first finds the terms the text may be about: those with a label or synonym in the text, the longest first, then those whose label's words are all in it in any form and order. The model then chooses among at most `tag.candidate_limit` (25) of them. "Trisomy 21" in a text therefore leads to the Down Syndrome tag.

- With no candidate, `controlled` mode gives no tags and makes no LLM call; `mixed` mode does what `free` does.
- In `controlled` mode an answer outside the candidates is dropped, so no extracted tag is outside the vocabulary.
- A vocabulary tag is used as published: `tag.max_depth` does not apply to it.
- Tags you add yourself are always your choice, in every mode.
- A custom `config.tag_extractor` is called as before; its second argument is then the candidates' tag names.

**One concept, one tag.** MeSH files Down Syndrome in four places. HTM uses one of them as the tag and keeps the others beside it, so the memories are found under any of them, for instance `nodes_by_topic("diseases:nervous-system-diseases")`. This applies to topic and tag searches, `Tag.with_prefix` and recall while `tag.mode` is `controlled` or `mixed`. When a new edition moves a term, importing it renames the tag.

The [tag curator](robot-teams.md) does not merge two vocabulary tags, and never retires one.

**Does it help?** Compare the share of tags that are on only one memory, before and after:

```ruby
HTM::Models::Tag.usage
# => { tags: 400, used_once: 230, from_vocabulary: 0, used_once_share: 0.575 }
```

Changing the mode does not retag what is stored; `htm tags rebuild` does.

## Manual Tag Operations

### Adding Tags

```ruby
# Via remember
htm.remember("Content here", tags: ["topic:subtopic"])

# Via long-term memory directly
htm.long_term_memory.add_tag(node_id: node_id, tag: "new:tag")
```

A node is linked only to the tags it was given, never to their ancestors: adding `a:b:c` links `a:b:c`, and `a` and `a:b` are implied by its name. Given `a` and `a:b:c` together, only `a:b:c` is linked. Asking by a higher level still finds the node (`search_by_tags(tags: ["a"])`, `nodes_by_topic("a")`, `htm tags nodes a`), because tags are matched by prefix. Tags are for browsing and scoping; they do not relate memories to each other (see `node_relationships`). From the shell: `htm tag ID TAG...` and `htm untag ID TAG`.

### Querying Tags

```ruby
# Get tags for a node
tags = htm.long_term_memory.node_topics(node_id)
# => ["database:postgresql", "search:vector"]

# Find nodes by tag (via Sequel)
nodes = HTM::Models::Node
  .join(:node_tags, node_id: :id)
  .join(:tags, id: :tag_id)
  .where(Sequel[:tags][:name] => "database:postgresql", Sequel[:node_tags][:deleted_at] => nil)
  .all

# Find by tag prefix
nodes = HTM::Models::Node
  .join(:node_tags, node_id: :id)
  .join(:tags, id: :tag_id)
  .where(Sequel.like(Sequel[:tags][:name], "database:%"), Sequel[:node_tags][:deleted_at] => nil)
  .all

# Or by topic: the tag and everything under it
nodes = htm.long_term_memory.nodes_by_topic("database")
```

### Tag Relationships

Find tags that co-occur frequently:

```ruby
relationships = htm.long_term_memory.topic_relationships(min_shared_nodes: 2, limit: 50)
# => [
#   { "topic1" => "database:postgresql", "topic2" => "search:vector", "shared_nodes" => 15 },
#   { "topic1" => "programming:ruby", "topic2" => "web:rails", "shared_nodes" => 12 }
# ]
```

## Tag Visualization

### Text Tree

```ruby
# All tags as directory-style tree
puts HTM::Models::Tag.tree_string

# One branch: pass a dataset
puts HTM::Models::Tag.tree_string(HTM::Models::Tag.with_prefix("database"))

# Nested Hash of the same tree
HTM::Models::Tag.tree
# => { "database" => { "postgresql" => { ... }, ... }, ... }
```

Output:
```
+-- database
|   +-- mysql
|   +-- postgresql
|   |   +-- extensions
|   |   |   +-- pgvector
|   |   +-- json
|   +-- redis
+-- programming
    +-- python
    +-- ruby
        +-- gems
        +-- rails
```

### Mermaid Flowchart

```ruby
# Generate Mermaid diagram
mermaid = HTM::Models::Tag.tree_mermaid
File.write("tags.md", "```mermaid\n#{mermaid}\n```")

# Left-to-right orientation ('TD' default, 'LR', 'BT', 'RL')
mermaid = HTM::Models::Tag.tree_mermaid(direction: 'LR')

# One branch
mermaid = HTM::Models::Tag.tree_mermaid(dataset: HTM::Models::Tag.with_prefix("api"))
```

### SVG Diagram

```ruby
# Generate SVG (dark theme, transparent background)
svg = HTM::Models::Tag.tree_svg
File.write("tags.svg", svg)

# With custom title (default: "HTM Tag Hierarchy") and one branch
svg = HTM::Models::Tag.tree_svg(title: "Knowledge Taxonomy", dataset: HTM::Models::Tag.with_prefix("web"))
```

## Command Line

```bash
# Display text tree (all tags)
htm tags tree

# Display tags with prefix
htm tags tree database

# Export to Mermaid format
htm tags mermaid
htm tags mermaid api

# Export to SVG
htm tags svg
htm tags svg web

# Export all formats (tags.txt, tags.md, tags.svg)
htm tags export
htm tags export database

# Interactive graph of the nodes under a prefix and their shared-tag links
htm tags graph medicine -o medicine.html

# List, search and browse
htm tags list database          # tags with their memory counts
htm tags search postgresq       # typo-tolerant name search
htm tags nodes database:postgresql search:vector --match all
htm tags topic database         # memories under a topic
htm tags popular
htm tags pairs --min-shared 2   # tags used together

# Maintenance
htm tags rebuild                # regenerate all tags via the LLM (asks first)
htm tags cleanup                # soft delete orphaned tags (asks first)
```

See the [CLI guide](https://madbomber.github.io/htm-cli/) for every option.

## Filtering by Tags

### In Recall

`recall` does not filter by tag. With `with_relevance: true`, `query_tags:` boosts the relevance score of memories carrying those tags:

```ruby
results = htm.recall(
  "performance optimization",
  with_relevance: true,
  query_tags: ["database:postgresql"],
  timeframe: "last week",
  strategy: :hybrid,
  limit: 10
)
```

### Direct Queries

```ruby
# Find all nodes with a specific tag (via LongTermMemory)
results = htm.long_term_memory.search_by_tags(tags: ["database:postgresql"])

# Nodes with any of the tags (match: :any, the default) or all of them
results = htm.long_term_memory.search_by_tags(
  tags: ["database:postgresql", "search:vector"],
  match: :all,
  limit: 20
)
# Each result hash carries 'relevance' and 'tags'
```

## Database Schema

### Tags Table

```sql
CREATE TABLE tags (
  id bigint NOT NULL,          -- primary key
  name text NOT NULL,
  created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
  deleted_at timestamp with time zone,
  vocabulary_term_id bigint,   -- the vocabulary term it was made from
  namespace text NOT NULL DEFAULT 'default'
);

CREATE UNIQUE INDEX idx_tags_name_unique ON tags USING btree (namespace, name);
CREATE INDEX idx_tags_name_pattern ON tags USING btree (name text_pattern_ops);
CREATE INDEX idx_tags_name_trgm ON tags USING gin (name gin_trgm_ops);
```

### Node-Tag Association

```sql
CREATE TABLE node_tags (
  id bigint NOT NULL,          -- primary key
  node_id bigint NOT NULL,     -- references nodes(id)
  tag_id bigint NOT NULL,      -- references tags(id)
  created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
  deleted_at timestamp with time zone
);

CREATE UNIQUE INDEX idx_node_tags_unique ON node_tags USING btree (node_id, tag_id);
```

Both tables soft delete (`deleted_at`).

## Best Practices

### Design a Consistent Hierarchy

Plan your top-level categories:

```
database:      # Database-related
programming:   # Programming languages and frameworks
api:           # API design and integration
infrastructure: # DevOps, cloud, servers
concept:       # Abstract concepts and patterns
```

### Use Appropriate Depth

- **2-3 levels**: Typical for most use cases
- **4 levels**: The default maximum (`tag.max_depth`); deeper tags are rejected

```ruby
# Good
"database:postgresql:extensions"

# Too deep (rejected with the default max_depth of 4)
"database:sql:relational:postgresql:extensions:pgvector:hnsw"
```

### Combine Auto and Manual Tags

```ruby
# Let LLM extract, but add specific tags you need
htm.remember(
  "PostgreSQL 16 introduces new parallel query features.",
  tags: ["version:postgresql:16", "release:2023"]  # Manual additions
)
# LLM will also add: ["database:postgresql", "performance:parallel"]
```

## Related Documentation

- [Adding Memories](adding-memories.md) - Core memory operations
- [Search Strategies](search-strategies.md) - Using tags in queries
- [Propositions](propositions.md) - Proposition nodes get tags too
- [API Reference: TagService](../api/yard/HTM/TagService.md)
