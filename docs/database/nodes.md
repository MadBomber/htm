# nodes

Core memory storage for conversation messages and context

**Kind:** table · **Primary key:** id · **Rows:** ~9,082 (estimate) · **Size:** 175.9 MB

## Relations

**References:**

- [file_sources](file_sources.md) via `source_id`

**Referenced by:**

- [node_entities](node_entities.md) via `node_id`
- [node_links](node_links.md) via `from_node_id`
- [node_links](node_links.md) via `to_node_id`
- [node_relationships](node_relationships.md) via `source_id`
- [node_relationships](node_relationships.md) via `target_id`
- [node_tags](node_tags.md) via `node_id`
- [robot_nodes](robot_nodes.md) via `node_id`

![nodes entity relationship diagram](nodes.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column              | Type                     | Null | Default                           | Key               | Description                                                                                            |
| ------------------- | ------------------------ | ---- | --------------------------------- | ----------------- | ------------------------------------------------------------------------------------------------------ |
| id                  | bigint                   | NO   | nextval('nodes_id_seq'::regclass) | PK                |                                                                                                        |
| content             | text                     | NO   |                                   |                   | The conversation message/utterance content                                                             |
| access_count        | integer                  | NO   | 0                                 |                   | Number of times this node has been accessed/retrieved                                                  |
| created_at          | timestamp with time zone | YES  | CURRENT_TIMESTAMP                 |                   | When this memory was created                                                                           |
| updated_at          | timestamp with time zone | YES  | CURRENT_TIMESTAMP                 |                   | When this memory was last modified                                                                     |
| last_accessed       | timestamp with time zone | YES  | CURRENT_TIMESTAMP                 |                   | When this memory was last accessed                                                                     |
| token_count         | integer                  | YES  |                                   |                   | Number of tokens in the content (for context budget management)                                        |
| embedding           | sparsevec(2000)          | YES  |                                   |                   | Sparse vector embedding (sparsevec, 2000 dimensions, at most 1000 non-zero values) for semantic search |
| embedding_dimension | integer                  | YES  |                                   |                   | Actual number of dimensions used in the embedding vector (max 2000)                                    |
| content_hash        | character varying(64)    | YES  |                                   | UQ                | SHA-256 hash of content for deduplication                                                              |
| deleted_at          | timestamp with time zone | YES  |                                   |                   | Soft delete timestamp - node is considered deleted when set                                            |
| source_id           | bigint                   | YES  |                                   | FK → file_sources | Reference to source file (for file-loaded nodes)                                                       |
| chunk_position      | integer                  | YES  |                                   |                   | Position within source file (0-indexed)                                                                |
| metadata            | jsonb                    | NO   | {}                                |                   | Flexible metadata storage (memory_type, importance, source, etc.)                                      |
| occurred_at         | timestamp with time zone | NO   |                                   |                   | Event time: when it happened (start of the span for digests and merges); defaults to created_at        |
| occurred_until      | timestamp with time zone | YES  |                                   |                   | End of the event span (digests, merged nodes); NULL for a single moment                                |
| valid_from          | timestamp with time zone | YES  |                                   |                   | When the state became true; NULL means from occurred_at                                                |
| valid_until         | timestamp with time zone | YES  |                                   |                   | When the state stopped being true (superseded); NULL means still true                                  |
| time_source         | text                     | NO   | recorded                          |                   | Origin of occurred_at: recorded, stated, inferred, derived, frontmatter, file                          |
| epistemic_status    | text                     | NO   | asserted                          |                   | How the content is known: asserted, extracted, inferred or hypothesis                                  |
| confidence          | real                     | YES  |                                   |                   | Optional confidence in the content, 0.0 to 1.0 (NULL when unrated)                                     |

## Indexes

| Name                             | Columns                                    | Unique | Using | Condition                                            |
| -------------------------------- | ------------------------------------------ | ------ | ----- | ---------------------------------------------------- |
| idx_nodes_active                 | id                                         |        | btree | `(deleted_at IS NULL)`                               |
| idx_nodes_active_with_embedding  | id                                         |        | btree | `((deleted_at IS NULL) AND (embedding IS NOT NULL))` |
| idx_nodes_content_gin            | to_tsvector('english'::regconfig, content) |        | gin   |                                                      |
| idx_nodes_content_hash_unique    | content_hash                               | YES    | btree | `(deleted_at IS NULL)`                               |
| idx_nodes_content_trgm           | content                                    |        | gin   |                                                      |
| idx_nodes_content_trgm_gist      | content                                    |        | gist  | `((deleted_at IS NULL) AND (char_length(content) <= 2000))` |
| idx_nodes_created_at             | created_at                                 |        | btree |                                                      |
| idx_nodes_deleted_at             | deleted_at                                 |        | btree |                                                      |
| idx_nodes_embedding              | embedding                                  |        | hnsw  |                                                      |
| idx_nodes_epistemic_status       | epistemic_status                           |        | btree |                                                      |
| idx_nodes_long_content           | id                                         |        | btree | `((deleted_at IS NULL) AND (char_length(content) > 2000))` |
| idx_nodes_metadata               | metadata                                   |        | gin   |                                                      |
| idx_nodes_not_deleted_created_at | created_at                                 |        | btree | `(deleted_at IS NULL)`                               |
| idx_nodes_occurred_at            | occurred_at                                |        | btree |                                                      |
| idx_nodes_restated_count         | restated_count                             |        | btree |                                                      |
| idx_nodes_source_chunk_position  | source_id, chunk_position                  |        | btree |                                                      |
| idx_nodes_source_id              | source_id                                  |        | btree |                                                      |
| idx_nodes_updated_at             | updated_at                                 |        | btree |                                                      |
| idx_nodes_valid_until            | valid_until                                |        | btree | `(valid_until IS NOT NULL)`                          |

## Foreign Keys

| Column    | References                         | On Delete | On Update | Name                |
| --------- | ---------------------------------- | --------- | --------- | ------------------- |
| source_id | [file_sources](file_sources.md).id | nullify   |           | fk_rails_920ad16d08 |

## Referenced By

| Table                                       | Column       | On Delete | Name                         |
| ------------------------------------------- | ------------ | --------- | ---------------------------- |
| [node_entities](node_entities.md)           | node_id      | cascade   | fk_node_entities_node        |
| [node_links](node_links.md)                 | from_node_id | cascade   | fk_node_links_from           |
| [node_links](node_links.md)                 | to_node_id   | cascade   | fk_node_links_to             |
| [node_relationships](node_relationships.md) | source_id    | cascade   | fk_node_relationships_source |
| [node_relationships](node_relationships.md) | target_id    | cascade   | fk_node_relationships_target |
| [node_tags](node_tags.md)                   | node_id      | cascade   | fk_rails_ebc9aafd9f          |
| [robot_nodes](robot_nodes.md)               | node_id      | cascade   | fk_rails_f2fc98d49e          |

## Check Constraints

| Name                       | Expression                                                                                                                          |
| -------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| check_embedding_dimension  | `embedding_dimension IS NULL OR embedding_dimension > 0 AND embedding_dimension <= 2000`                                            |
| chk_nodes_time_source      | `time_source = ANY (ARRAY['recorded'::text, 'stated'::text, 'inferred'::text, 'derived'::text, 'frontmatter'::text, 'file'::text])` |
| chk_nodes_valid_span       | `valid_until IS NULL OR valid_until >= COALESCE(valid_from, occurred_at)`                                                           |
| chk_nodes_occurred_span    | `occurred_until IS NULL OR occurred_until >= occurred_at`                                                                           |
| chk_nodes_epistemic_status | `epistemic_status = ANY (ARRAY['asserted'::text, 'extracted'::text, 'inferred'::text, 'hypothesis'::text])`                         |
| chk_nodes_confidence       | `confidence IS NULL OR confidence >= 0::double precision AND confidence <= 1::double precision`                                     |

## Triggers

| Name             | When                    | Action                                |
| ---------------- | ----------------------- | ------------------------------------- |
| nodes_event_time | BEFORE INSERT OR UPDATE | `EXECUTE FUNCTION nodes_event_time()` |

## Migrations

| Version | Migration                                                                                  | Changes to this table                                                                                                                                                                                                                                                            |
| ------- | ------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 00004   | [create_nodes](https://github.com/MadBomber/htm/blob/main/db/migrate/00004_create_nodes.rb)                                     | `create_table`, `add_index created_at`, `add_index updated_at`, `add_index last_accessed`, `add_index access_count`, `add_index content_hash`, `add_index deleted_at`, `add_index source_id`, `add_index [source_id, chunk_position]`, `CREATE INDEX (SQL)`, `ALTER TABLE (SQL)` |
| 00010   | [convert_embedding_to_sparsevec](https://github.com/MadBomber/htm/blob/main/db/migrate/00010_convert_embedding_to_sparsevec.rb) | `UPDATE (SQL)`, `CREATE INDEX (SQL)`                                                                                                                                                                                                                                             |
| 00011   | [strip_frontmatter_from_chunks](https://github.com/MadBomber/htm/blob/main/db/migrate/00011_strip_frontmatter_from_chunks.rb)   | `UPDATE (SQL)`                                                                                                                                                                                                                                                                   |
| 00012   | [add_event_time_to_nodes](https://github.com/MadBomber/htm/blob/main/db/migrate/00012_add_event_time_to_nodes.rb)               | `add_index occurred_at`, `add_index valid_until`, `ALTER TABLE (SQL)`                                                                                                                                                                                                            |
| 00013   | [create_node_links](https://github.com/MadBomber/htm/blob/main/db/migrate/00013_create_node_links.rb)                           | `UPDATE (SQL)`                                                                                                                                                                                                                                                                   |
| 00014   | [add_epistemic_status](https://github.com/MadBomber/htm/blob/main/db/migrate/00014_add_epistemic_status.rb)                     | `add_index epistemic_status`, `UPDATE (SQL)`                                                                                                                                                                                                                                     |

[Back to the index](INDEX.md)
