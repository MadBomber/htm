# tags

Unique tag names for categorization

**Kind:** table · **Primary key:** id · **Rows:** ~3,429 (estimate) · **Size:** 2.1 MB

## Relations

**Referenced by:**

- [node_tags](node_tags.md) via `tag_id`

![tags entity relationship diagram](tags.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column     | Type                     | Null | Default                          | Key | Description                                                                            |
| ---------- | ------------------------ | ---- | -------------------------------- | --- | -------------------------------------------------------------------------------------- |
| id         | bigint                   | NO   | nextval('tags_id_seq'::regclass) | PK  |                                                                                        |
| name       | text                     | NO   |                                  | UQ  | Hierarchical tag in format: root:level1:level2 (e.g., database:postgresql:timescaledb) |
| created_at | timestamp with time zone | YES  | CURRENT_TIMESTAMP                |     | When this tag was created                                                              |
| deleted_at | timestamp with time zone | YES  |                                  |     | Soft delete timestamp                                                                  |

## Indexes

| Name                  | Columns    | Unique | Using | Condition |
| --------------------- | ---------- | ------ | ----- | --------- |
| idx_tags_deleted_at   | deleted_at |        | btree |           |
| idx_tags_name_pattern | name       |        | btree |           |
| idx_tags_name_trgm    | name       |        | gin   |           |
| idx_tags_name_unique  | name       | YES    | btree |           |

## Referenced By

| Table                     | Column | On Delete | Name                |
| ------------------------- | ------ | --------- | ------------------- |
| [node_tags](node_tags.md) | tag_id | cascade   | fk_rails_b51cdcc57f |

## Migrations

| Version | Migration                                            | Changes to this table                                    |
| ------- | ---------------------------------------------------- | -------------------------------------------------------- |
| 00005   | [create_tags](https://github.com/MadBomber/htm/blob/main/db/migrate/00005_create_tags.rb) | `create_table`, `add_index name`, `add_index deleted_at` |

[Back to the index](INDEX.md)
