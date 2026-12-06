# node_links

How nodes replace, absorb and derive from one another: the history behind HTM#timeline

**Kind:** table · **Primary key:** id · **Rows:** ~7,223 (estimate) · **Size:** 2.7 MB

## Relations

**References:**

- [nodes](nodes.md) via `from_node_id`
- [robots](robots.md) via `robot_id`
- [nodes](nodes.md) via `to_node_id`

![node_links entity relationship diagram](node_links.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column       | Type                     | Null | Default           | Key         | Description                                                                                              |
| ------------ | ------------------------ | ---- | ----------------- | ----------- | -------------------------------------------------------------------------------------------------------- |
| id           | bigint                   | NO   |                   | PK          |                                                                                                          |
| from_node_id | bigint                   | NO   |                   | FK → nodes  | Node the link starts at (the newer state for supersedes; the retired node for merged_into/archived_into) |
| to_node_id   | bigint                   | NO   |                   | FK → nodes  | Node the link points to                                                                                  |
| kind         | text                     | NO   |                   |             | supersedes, merged_into, archived_into, derived_from, refers_to, confirms or contradicts                 |
| transition   | text                     | YES  |                   |             | For supersedes: removed, restored or changed (NULL when unknown)                                         |
| reason       | text                     | YES  |                   |             | Why the change was made                                                                                  |
| robot_id     | bigint                   | YES  |                   | FK → robots | Robot that recorded the link (NULL when unknown)                                                         |
| created_at   | timestamp with time zone | NO   | CURRENT_TIMESTAMP |             |                                                                                                          |
| process      | text                     | YES  |                   |             | What made the link: caller, proposition_job, archivist, consolidator, contradiction_detector             |
| prior_status | text                     | YES  |                   |             | For confirms: the node's epistemic_status before it was confirmed                                        |

## Indexes

| Name                  | Columns                        | Unique | Using | Condition |
| --------------------- | ------------------------------ | ------ | ----- | --------- |
| idx_node_links_kind   | kind                           |        | btree |           |
| idx_node_links_to     | to_node_id, kind               |        | btree |           |
| idx_node_links_unique | from_node_id, to_node_id, kind | YES    | btree |           |

## Foreign Keys

| Column       | References             | On Delete | On Update | Name                |
| ------------ | ---------------------- | --------- | --------- | ------------------- |
| from_node_id | [nodes](nodes.md).id   | cascade   |           | fk_node_links_from  |
| robot_id     | [robots](robots.md).id | nullify   |           | fk_node_links_robot |
| to_node_id   | [nodes](nodes.md).id   | cascade   |           | fk_node_links_to    |

## Check Constraints

| Name                        | Expression                                                                                                                                                           |
| --------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| chk_node_links_no_self_loop | `from_node_id <> to_node_id`                                                                                                                                         |
| chk_node_links_transition   | `transition IS NULL OR (transition = ANY (ARRAY['removed'::text, 'restored'::text, 'changed'::text]))`                                                               |
| chk_node_links_kind         | `kind = ANY (ARRAY['supersedes'::text, 'merged_into'::text, 'archived_into'::text, 'derived_from'::text, 'refers_to'::text, 'confirms'::text, 'contradicts'::text])` |

## Migrations

| Version | Migration                                                              | Changes to this table                                                                                                                                    |
| ------- | ---------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 00013   | [create_node_links](https://github.com/MadBomber/htm/blob/main/db/migrate/00013_create_node_links.rb)       | `create_table`, `add_index [from_node_id, to_node_id, kind]`, `add_index [to_node_id, kind]`, `add_index kind`, `ALTER TABLE (SQL)`, `INSERT INTO (SQL)` |
| 00014   | [add_epistemic_status](https://github.com/MadBomber/htm/blob/main/db/migrate/00014_add_epistemic_status.rb) | `INSERT INTO (SQL)`                                                                                                                                      |

[Back to the index](INDEX.md)
