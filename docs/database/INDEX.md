# HTM Database Documentation

This report was generated on 2026-12-05 by booting the application and
reading its live database and its ActiveRecord models.

- **Application:** HTM (`htm`)
- **Environment:** development
- **Rails:** n/a (Sequel)
- **Ruby:** 4.1.0
- **Models:** 0

## Databases

| Database | Adapter    | Server Version  | Location        | Schema Version | Tables | Views | Models |
| -------- | ---------- | --------------- | --------------- | -------------- | ------ | ----- | ------ |
| primary  | PostgreSQL | 18.7 (Homebrew) | htm_development | 15             | 12     | 0     | 0      |

## Database Tables

**Extensions:** paradedb.pg_search, pg_catalog.plpgsql, pg_trgm, vector

| Table                                       | Kind  | Models | Rows     | Size     | Description                                                                            |
| ------------------------------------------- | ----- | ------ | -------- | -------- | -------------------------------------------------------------------------------------- |
| [entities](entities.md)                     | table |        |          | 56.0 KB  | Named entities (people, organizations, places, ...): one row per real-world thing      |
| [entity_aliases](entity_aliases.md)         | table |        |          | 48.0 KB  | Alternate spellings of an entity                                                       |
| [file_sources](file_sources.md)             | table |        | ~1       | 120.0 KB | Source file metadata for loaded documents                                              |
| [node_entities](node_entities.md)           | table |        |          | 40.0 KB  | Mentions: which node names which entity, and where in its content                      |
| [node_links](node_links.md)                 | table |        | ~7,223   | 2.7 MB   | How nodes replace, absorb and derive from one another: the history behind HTM#timeline |
| [node_relationships](node_relationships.md) | table |        | ~369,982 | 93.2 MB  | Weighted directed edges between nodes for graph traversal                              |
| [node_tags](node_tags.md)                   | table |        | ~25,866  | 6.3 MB   | Join table connecting nodes to tags (many-to-many)                                     |
| [nodes](nodes.md)                           | table |        | ~9,082   | 175.9 MB | Core memory storage for conversation messages and context                              |
| [robot_nodes](robot_nodes.md)               | table |        | ~8,937   | 2.8 MB   | Join table connecting robots to nodes (many-to-many)                                   |
| [robots](robots.md)                         | table |        | ~322     | 136.0 KB | Registry of all LLM robots using the HTM system                                        |
| [schema_migrations](schema_migrations.md)   | table |        |          | 32.0 KB  |                                                                                        |
| [tags](tags.md)                             | table |        | ~3,429   | 2.1 MB   | Unique tag names for categorization                                                    |

## Data Element Index

Every column in alphabetic order. The same data element name may
be used in more than one table; compare the types to spot drift.
Each table name links to that table's page.

| Data Element Name   | Table                                       | Type                     | Null | Description                                                                                              |
| ------------------- | ------------------------------------------- | ------------------------ | ---- | -------------------------------------------------------------------------------------------------------- |
| access_count        | [nodes](nodes.md)                           | integer                  | NO   | Number of times this node has been accessed/retrieved                                                    |
| alias               | [entity_aliases](entity_aliases.md)         | text                     | NO   | Another spelling of the entity, unique per entity regardless of case                                     |
| chunk_position      | [nodes](nodes.md)                           | integer                  | YES  | Position within source file (0-indexed)                                                                  |
| confidence          | [node_entities](node_entities.md)           | real                     | YES  | Optional confidence in the mention, 0.0 to 1.0 (NULL when unrated)                                       |
| confidence          | [nodes](nodes.md)                           | real                     | YES  | Optional confidence in the content, 0.0 to 1.0 (NULL when unrated)                                       |
| content             | [nodes](nodes.md)                           | text                     | NO   | The conversation message/utterance content                                                               |
| content_hash        | [nodes](nodes.md)                           | character varying(64)    | YES  | SHA-256 hash of content for deduplication                                                                |
| created_at          | [entities](entities.md)                     | timestamp with time zone | NO   |                                                                                                          |
| created_at          | [file_sources](file_sources.md)             | timestamp with time zone | YES  |                                                                                                          |
| created_at          | [node_entities](node_entities.md)           | timestamp with time zone | NO   |                                                                                                          |
| created_at          | [node_links](node_links.md)                 | timestamp with time zone | NO   |                                                                                                          |
| created_at          | [node_relationships](node_relationships.md) | timestamp with time zone | YES  |                                                                                                          |
| created_at          | [node_tags](node_tags.md)                   | timestamp with time zone | YES  | When this association was created                                                                        |
| created_at          | [nodes](nodes.md)                           | timestamp with time zone | YES  | When this memory was created                                                                             |
| created_at          | [robot_nodes](robot_nodes.md)               | timestamp with time zone | YES  |                                                                                                          |
| created_at          | [robots](robots.md)                         | timestamp with time zone | YES  | When the robot was first registered                                                                      |
| created_at          | [tags](tags.md)                             | timestamp with time zone | YES  | When this tag was created                                                                                |
| deleted_at          | [entities](entities.md)                     | timestamp with time zone | YES  | Soft delete timestamp (NULL when active)                                                                 |
| deleted_at          | [node_tags](node_tags.md)                   | timestamp with time zone | YES  | Soft delete timestamp                                                                                    |
| deleted_at          | [nodes](nodes.md)                           | timestamp with time zone | YES  | Soft delete timestamp - node is considered deleted when set                                              |
| deleted_at          | [robot_nodes](robot_nodes.md)               | timestamp with time zone | YES  | Soft delete timestamp                                                                                    |
| deleted_at          | [tags](tags.md)                             | timestamp with time zone | YES  | Soft delete timestamp                                                                                    |
| description         | [entities](entities.md)                     | text                     | YES  | Optional short summary of the entity                                                                     |
| embedding           | [nodes](nodes.md)                           | sparsevec(2000)          | YES  | Sparse vector embedding (sparsevec, 2000 dimensions, at most 1000 non-zero values) for semantic search   |
| embedding_dimension | [nodes](nodes.md)                           | integer                  | YES  | Actual number of dimensions used in the embedding vector (max 2000)                                      |
| end_offset          | [node_entities](node_entities.md)           | integer                  | YES  | Character offset just past surface_text (NULL when not found)                                            |
| entity_id           | [entity_aliases](entity_aliases.md)         | bigint                   | NO   | Entity the alias names                                                                                   |
| entity_id           | [node_entities](node_entities.md)           | bigint                   | NO   | Entity as resolved when the mention was written; never rewritten by a merge                              |
| entity_type         | [entities](entities.md)                     | text                     | NO   | Kind of thing: person, organization, location, product, event or a configured custom type                |
| epistemic_status    | [nodes](nodes.md)                           | text                     | NO   | How the content is known: asserted, extracted, inferred or hypothesis                                    |
| file_hash           | [file_sources](file_sources.md)             | character varying(64)    | YES  | SHA-256 hash of file content                                                                             |
| file_path           | [file_sources](file_sources.md)             | text                     | NO   | Absolute path to source file                                                                             |
| file_size           | [file_sources](file_sources.md)             | integer                  | YES  | File size in bytes                                                                                       |
| first_remembered_at | [robot_nodes](robot_nodes.md)               | timestamp with time zone | YES  | When this robot first remembered this content                                                            |
| from_node_id        | [node_links](node_links.md)                 | bigint                   | NO   | Node the link starts at (the newer state for supersedes; the retired node for merged_into/archived_into) |
| frontmatter         | [file_sources](file_sources.md)             | jsonb                    | YES  | Parsed YAML frontmatter                                                                                  |
| id                  | [entities](entities.md)                     | bigint                   | NO   |                                                                                                          |
| id                  | [entity_aliases](entity_aliases.md)         | bigint                   | NO   |                                                                                                          |
| id                  | [file_sources](file_sources.md)             | bigint                   | NO   |                                                                                                          |
| id                  | [node_entities](node_entities.md)           | bigint                   | NO   |                                                                                                          |
| id                  | [node_links](node_links.md)                 | bigint                   | NO   |                                                                                                          |
| id                  | [node_relationships](node_relationships.md) | bigint                   | NO   |                                                                                                          |
| id                  | [node_tags](node_tags.md)                   | bigint                   | NO   |                                                                                                          |
| id                  | [nodes](nodes.md)                           | bigint                   | NO   |                                                                                                          |
| id                  | [robot_nodes](robot_nodes.md)               | bigint                   | NO   |                                                                                                          |
| id                  | [robots](robots.md)                         | bigint                   | NO   |                                                                                                          |
| id                  | [tags](tags.md)                             | bigint                   | NO   |                                                                                                          |
| kind                | [node_links](node_links.md)                 | text                     | NO   | supersedes, merged_into, archived_into, derived_from, refers_to, confirms or contradicts                 |
| last_accessed       | [nodes](nodes.md)                           | timestamp with time zone | YES  | When this memory was last accessed                                                                       |
| last_active         | [robots](robots.md)                         | timestamp with time zone | YES  | Last time the robot accessed the system                                                                  |
| last_remembered_at  | [robot_nodes](robot_nodes.md)               | timestamp with time zone | YES  | When this robot last tried to remember this content                                                      |
| last_synced_at      | [file_sources](file_sources.md)             | timestamp with time zone | YES  | When file was last synced to HTM                                                                         |
| merged_into_id      | [entities](entities.md)                     | bigint                   | YES  | Entity this one was merged into (NULL when it stands for itself); clear it to undo the merge             |
| metadata            | [entities](entities.md)                     | jsonb                    | NO   | Arbitrary key-value data about the entity                                                                |
| metadata            | [nodes](nodes.md)                           | jsonb                    | NO   | Flexible metadata storage (memory_type, importance, source, etc.)                                        |
| mtime               | [file_sources](file_sources.md)             | timestamp with time zone | YES  | File modification time                                                                                   |
| name                | [entities](entities.md)                     | text                     | NO   | Canonical name of the entity                                                                             |
| name                | [robots](robots.md)                         | text                     | YES  | Human-readable name for the robot                                                                        |
| name                | [tags](tags.md)                             | text                     | NO   | Hierarchical tag in format: root:level1:level2 (e.g., database:postgresql:timescaledb)                   |
| node_id             | [node_entities](node_entities.md)           | bigint                   | NO   | Node that mentions the entity                                                                            |
| node_id             | [node_tags](node_tags.md)                   | bigint                   | NO   | ID of the node being tagged                                                                              |
| node_id             | [robot_nodes](robot_nodes.md)               | bigint                   | NO   | ID of the node being remembered                                                                          |
| occurred_at         | [nodes](nodes.md)                           | timestamp with time zone | NO   | Event time: when it happened (start of the span for digests and merges); defaults to created_at          |
| occurred_until      | [nodes](nodes.md)                           | timestamp with time zone | YES  | End of the event span (digests, merged nodes); NULL for a single moment                                  |
| origin              | [node_relationships](node_relationships.md) | text                     | NO   | How created: embedding_similarity, entity_cooccurrence, explicit                                                   |
| prior_status        | [node_links](node_links.md)                 | text                     | YES  | For confirms: the node's epistemic_status before it was confirmed                                        |
| process             | [node_links](node_links.md)                 | text                     | YES  | What made the link: caller, proposition_job, archivist, consolidator, contradiction_detector             |
| reason              | [node_links](node_links.md)                 | text                     | YES  | Why the change was made                                                                                  |
| rel_type            | [node_relationships](node_relationships.md) | text                     | NO   | Semantic label: related_to, supports, contradicts, derived_from                                          |
| remember_count      | [robot_nodes](robot_nodes.md)               | integer                  | NO   | Number of times this robot has tried to remember this content                                            |
| robot_id            | [node_links](node_links.md)                 | bigint                   | YES  | Robot that recorded the link (NULL when unknown)                                                         |
| robot_id            | [robot_nodes](robot_nodes.md)               | bigint                   | NO   | ID of the robot that remembered this node                                                                |
| role                | [node_entities](node_entities.md)           | text                     | YES  | Optional part the entity plays in the node (subject, object, location, ...)                              |
| source_id           | [node_relationships](node_relationships.md) | bigint                   | NO   | Starting node of the relationship                                                                        |
| source_id           | [nodes](nodes.md)                           | bigint                   | YES  | Reference to source file (for file-loaded nodes)                                                         |
| start_offset        | [node_entities](node_entities.md)           | integer                  | YES  | Character offset in nodes.content where surface_text starts (NULL when not found)                        |
| surface_text        | [node_entities](node_entities.md)           | text                     | NO   | The entity as written in the node                                                                        |
| tag_id              | [node_tags](node_tags.md)                   | bigint                   | NO   | ID of the tag being applied                                                                              |
| target_id           | [node_relationships](node_relationships.md) | bigint                   | NO   | Ending node of the relationship                                                                          |
| time_source         | [nodes](nodes.md)                           | text                     | NO   | Origin of occurred_at: recorded, stated, inferred, derived, frontmatter, file                            |
| to_node_id          | [node_links](node_links.md)                 | bigint                   | NO   | Node the link points to                                                                                  |
| token_count         | [nodes](nodes.md)                           | integer                  | YES  | Number of tokens in the content (for context budget management)                                          |
| transition          | [node_links](node_links.md)                 | text                     | YES  | For supersedes: removed, restored or changed (NULL when unknown)                                         |
| updated_at          | [entities](entities.md)                     | timestamp with time zone | NO   |                                                                                                          |
| updated_at          | [file_sources](file_sources.md)             | timestamp with time zone | YES  |                                                                                                          |
| updated_at          | [node_relationships](node_relationships.md) | timestamp with time zone | YES  | When weight was last recalculated                                                                        |
| updated_at          | [nodes](nodes.md)                           | timestamp with time zone | YES  | When this memory was last modified                                                                       |
| updated_at          | [robot_nodes](robot_nodes.md)               | timestamp with time zone | YES  |                                                                                                          |
| valid_from          | [nodes](nodes.md)                           | timestamp with time zone | YES  | When the state became true; NULL means from occurred_at                                                  |
| valid_until         | [nodes](nodes.md)                           | timestamp with time zone | YES  | When the state stopped being true (superseded); NULL means still true                                    |
| version             | [schema_migrations](schema_migrations.md)   | character varying        | NO   |                                                                                                          |
| weight              | [node_relationships](node_relationships.md) | double precision         | NO   | Relationship strength 0.0-1.0 (cosine similarity for embedding_similarity, Jaccard similarity for entity_cooccurrence)                                  |
| working_memory      | [robot_nodes](robot_nodes.md)               | boolean                  | NO   | True if this node is currently in the robot working memory                                               |
