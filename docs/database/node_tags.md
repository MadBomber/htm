# node_tags

Join table connecting nodes to tags (many-to-many)

**Kind:** table · **Primary key:** id · **Rows:** ~25,866 (estimate) · **Size:** 6.3 MB

## Relations

**References:**

- [tags](tags.md) via `tag_id`
- [nodes](nodes.md) via `node_id`

![node_tags entity relationship diagram](node_tags.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column     | Type                     | Null | Default                               | Key        | Description                       |
| ---------- | ------------------------ | ---- | ------------------------------------- | ---------- | --------------------------------- |
| id         | bigint                   | NO   | nextval('node_tags_id_seq'::regclass) | PK         |                                   |
| node_id    | bigint                   | NO   |                                       | FK → nodes | ID of the node being tagged       |
| tag_id     | bigint                   | NO   |                                       | FK → tags  | ID of the tag being applied       |
| created_at | timestamp with time zone | YES  | CURRENT_TIMESTAMP                     |            | When this association was created |
| deleted_at | timestamp with time zone | YES  |                                       |            | Soft delete timestamp             |

## Indexes

| Name                     | Columns         | Unique | Using | Condition |
| ------------------------ | --------------- | ------ | ----- | --------- |
| idx_node_tags_deleted_at | deleted_at      |        | btree |           |
| idx_node_tags_node_id    | node_id         |        | btree |           |
| idx_node_tags_tag_id     | tag_id          |        | btree |           |
| idx_node_tags_unique     | node_id, tag_id | YES    | btree |           |

## Foreign Keys

| Column  | References           | On Delete | On Update | Name                |
| ------- | -------------------- | --------- | --------- | ------------------- |
| tag_id  | [tags](tags.md).id   | cascade   |           | fk_rails_b51cdcc57f |
| node_id | [nodes](nodes.md).id | cascade   |           | fk_rails_ebc9aafd9f |

## Migrations

| Version | Migration                                                      | Changes to this table                                                                                          |
| ------- | -------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| 00006   | [create_node_tags](https://github.com/MadBomber/htm/blob/main/db/migrate/00006_create_node_tags.rb) | `create_table`, `add_index [node_id, tag_id]`, `add_index node_id`, `add_index tag_id`, `add_index deleted_at` |

[Back to the index](INDEX.md)
