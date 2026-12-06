# file_sources

Source file metadata for loaded documents

**Kind:** table · **Primary key:** id · **Rows:** ~1 (estimate) · **Size:** 120.0 KB

## Relations

**Referenced by:**

- [nodes](nodes.md) via `source_id`

![file_sources entity relationship diagram](file_sources.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column         | Type                     | Null | Default                                  | Key | Description                      |
| -------------- | ------------------------ | ---- | ---------------------------------------- | --- | -------------------------------- |
| id             | bigint                   | NO   | nextval('file_sources_id_seq'::regclass) | PK  |                                  |
| file_path      | text                     | NO   |                                          | UQ  | Absolute path to source file     |
| file_hash      | character varying(64)    | YES  |                                          |     | SHA-256 hash of file content     |
| mtime          | timestamp with time zone | YES  |                                          |     | File modification time           |
| file_size      | integer                  | YES  |                                          |     | File size in bytes               |
| frontmatter    | jsonb                    | YES  | {}                                       |     | Parsed YAML frontmatter          |
| last_synced_at | timestamp with time zone | YES  |                                          |     | When file was last synced to HTM |
| created_at     | timestamp with time zone | YES  | CURRENT_TIMESTAMP                        |     |                                  |
| updated_at     | timestamp with time zone | YES  | CURRENT_TIMESTAMP                        |     |                                  |

## Indexes

| Name                         | Columns        | Unique | Using | Condition |
| ---------------------------- | -------------- | ------ | ----- | --------- |
| idx_file_sources_hash        | file_hash      |        | btree |           |
| idx_file_sources_last_synced | last_synced_at |        | btree |           |
| idx_file_sources_path_unique | file_path      | YES    | btree |           |

## Referenced By

| Table             | Column    | On Delete | Name                |
| ----------------- | --------- | --------- | ------------------- |
| [nodes](nodes.md) | source_id | nullify   | fk_rails_920ad16d08 |

## Migrations

| Version | Migration                                                            | Changes to this table                                                                    |
| ------- | -------------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| 00003   | [create_file_sources](https://github.com/MadBomber/htm/blob/main/db/migrate/00003_create_file_sources.rb) | `create_table`, `add_index file_path`, `add_index file_hash`, `add_index last_synced_at` |

[Back to the index](INDEX.md)
