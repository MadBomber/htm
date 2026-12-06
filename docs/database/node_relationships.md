# node_relationships

Weighted directed edges between nodes for graph traversal

**Kind:** table · **Primary key:** id · **Rows:** ~369,982 (estimate) · **Size:** 93.2 MB

## Relations

**References:**

- [nodes](nodes.md) via `source_id`
- [nodes](nodes.md) via `target_id`

![node_relationships entity relationship diagram](node_relationships.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column     | Type                     | Null | Default           | Key        | Description                                                             |
| ---------- | ------------------------ | ---- | ----------------- | ---------- | ----------------------------------------------------------------------- |
| id         | bigint                   | NO   |                   | PK         |                                                                         |
| source_id  | bigint                   | NO   |                   | FK → nodes | Starting node of the relationship                                       |
| target_id  | bigint                   | NO   |                   | FK → nodes | Ending node of the relationship                                         |
| rel_type   | text                     | NO   | related_to        |            | Semantic label: related_to, supports, contradicts, derived_from         |
| origin     | text                     | NO   | embedding_similarity |            | How created: embedding_similarity, entity_cooccurrence, explicit                  |
| weight     | double precision         | NO   | 1.0               |            | Relationship strength 0.0-1.0 (cosine similarity for embedding_similarity, Jaccard similarity for entity_cooccurrence) |
| created_at | timestamp with time zone | YES  | CURRENT_TIMESTAMP |            |                                                                         |
| updated_at | timestamp with time zone | YES  | CURRENT_TIMESTAMP |            | When weight was last recalculated                                       |

## Indexes

| Name                             | Columns                        | Unique | Using | Condition |
| -------------------------------- | ------------------------------ | ------ | ----- | --------- |
| idx_node_relationships_origin    | origin                         |        | btree |           |
| idx_node_relationships_source_id | source_id                      |        | btree |           |
| idx_node_relationships_target_id | target_id                      |        | btree |           |
| idx_node_relationships_unique    | source_id, target_id, rel_type | YES    | btree |           |
| idx_node_relationships_weight    | weight                         |        | btree |           |

## Foreign Keys

| Column    | References           | On Delete | On Update | Name                         |
| --------- | -------------------- | --------- | --------- | ---------------------------- |
| source_id | [nodes](nodes.md).id | cascade   |           | fk_node_relationships_source |
| target_id | [nodes](nodes.md).id | cascade   |           | fk_node_relationships_target |

## Check Constraints

| Name                                | Expression                                                            |
| ----------------------------------- | --------------------------------------------------------------------- |
| chk_node_relationships_weight       | `weight >= 0.0::double precision AND weight <= 1.0::double precision` |
| chk_node_relationships_no_self_loop | `source_id <> target_id`                                              |

## Migrations

| Version | Migration                                                                                | Changes to this table                                                                                                                                                   |
| ------- | ---------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 00008   | [create_node_relationships](https://github.com/MadBomber/htm/blob/main/db/migrate/00008_create_node_relationships.rb)         | `create_table`, `add_index [source_id, target_id, rel_type]`, `add_index source_id`, `add_index target_id`, `add_index weight`, `add_index origin`, `ALTER TABLE (SQL)` |
| 00011   | [strip_frontmatter_from_chunks](https://github.com/MadBomber/htm/blob/main/db/migrate/00011_strip_frontmatter_from_chunks.rb) | `DELETE FROM (SQL)`                                                                                                                                                     |

[Back to the index](INDEX.md)
