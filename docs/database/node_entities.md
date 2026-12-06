# node_entities

Mentions: which node names which entity, and where in its content

**Kind:** table · **Primary key:** id · **Size:** 40.0 KB

## Relations

**References:**

- [entities](entities.md) via `entity_id`
- [nodes](nodes.md) via `node_id`

![node_entities entity relationship diagram](node_entities.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column       | Type                     | Null | Default           | Key           | Description                                                                       |
| ------------ | ------------------------ | ---- | ----------------- | ------------- | --------------------------------------------------------------------------------- |
| id           | bigint                   | NO   |                   | PK            |                                                                                   |
| node_id      | bigint                   | NO   |                   | FK → nodes    | Node that mentions the entity                                                     |
| entity_id    | bigint                   | NO   |                   | FK → entities | Entity as resolved when the mention was written; never rewritten by a merge       |
| surface_text | text                     | NO   |                   |               | The entity as written in the node                                                 |
| role         | text                     | YES  |                   |               | Optional part the entity plays in the node (subject, object, location, ...)       |
| start_offset | integer                  | YES  |                   |               | Character offset in nodes.content where surface_text starts (NULL when not found) |
| end_offset   | integer                  | YES  |                   |               | Character offset just past surface_text (NULL when not found)                     |
| confidence   | real                     | YES  |                   |               | Optional confidence in the mention, 0.0 to 1.0 (NULL when unrated)                |
| created_at   | timestamp with time zone | NO   | CURRENT_TIMESTAMP |               |                                                                                   |

## Indexes

| Name                     | Columns                          | Unique | Using | Condition |
| ------------------------ | -------------------------------- | ------ | ----- | --------- |
| idx_node_entities_entity | entity_id, node_id               |        | btree |           |
| idx_node_entities_node   | node_id                          |        | btree |           |
| idx_node_entities_unique | node_id, entity_id, surface_text | YES    | btree |           |

## Foreign Keys

| Column    | References                 | On Delete | On Update | Name                    |
| --------- | -------------------------- | --------- | --------- | ----------------------- |
| entity_id | [entities](entities.md).id | cascade   |           | fk_node_entities_entity |
| node_id   | [nodes](nodes.md).id       | cascade   |           | fk_node_entities_node   |

## Check Constraints

| Name                         | Expression                                                                                      |
| ---------------------------- | ----------------------------------------------------------------------------------------------- |
| chk_node_entities_confidence | `confidence IS NULL OR confidence >= 0::double precision AND confidence <= 1::double precision` |

## Migrations

| Version | Migration                                                    | Changes to this table                                                                                                                      |
| ------- | ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------ |
| 00015   | [create_entities](https://github.com/MadBomber/htm/blob/main/db/migrate/00015_create_entities.rb) | `create_table`, `add_index [node_id, entity_id, surface_text]`, `add_index [entity_id, node_id]`, `add_index node_id`, `ALTER TABLE (SQL)` |

[Back to the index](INDEX.md)
