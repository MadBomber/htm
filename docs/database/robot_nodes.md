# robot_nodes

Join table connecting robots to nodes (many-to-many)

**Kind:** table · **Primary key:** id · **Rows:** ~8,937 (estimate) · **Size:** 2.8 MB

## Relations

**References:**

- [robots](robots.md) via `robot_id`
- [nodes](nodes.md) via `node_id`

![robot_nodes entity relationship diagram](robot_nodes.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column              | Type                     | Null | Default                                 | Key         | Description                                                   |
| ------------------- | ------------------------ | ---- | --------------------------------------- | ----------- | ------------------------------------------------------------- |
| id                  | bigint                   | NO   | nextval('robot_nodes_id_seq'::regclass) | PK          |                                                               |
| robot_id            | bigint                   | NO   |                                         | FK → robots | ID of the robot that remembered this node                     |
| node_id             | bigint                   | NO   |                                         | FK → nodes  | ID of the node being remembered                               |
| first_remembered_at | timestamp with time zone | YES  | CURRENT_TIMESTAMP                       |             | When this robot first remembered this content                 |
| last_remembered_at  | timestamp with time zone | YES  | CURRENT_TIMESTAMP                       |             | When this robot last tried to remember this content           |
| remember_count      | integer                  | NO   | 1                                       |             | Number of times this robot has tried to remember this content |
| working_memory      | boolean                  | NO   | false                                   |             | True if this node is currently in the robot working memory    |
| created_at          | timestamp with time zone | YES  | CURRENT_TIMESTAMP                       |             |                                                               |
| updated_at          | timestamp with time zone | YES  | CURRENT_TIMESTAMP                       |             |                                                               |
| deleted_at          | timestamp with time zone | YES  |                                         |             | Soft delete timestamp                                         |

## Indexes

| Name                               | Columns                  | Unique | Using | Condition                 |
| ---------------------------------- | ------------------------ | ------ | ----- | ------------------------- |
| idx_robot_nodes_deleted_at         | deleted_at               |        | btree |                           |
| idx_robot_nodes_last_remembered_at | last_remembered_at       |        | btree |                           |
| idx_robot_nodes_node_id            | node_id                  |        | btree |                           |
| idx_robot_nodes_robot_id           | robot_id                 |        | btree |                           |
| idx_robot_nodes_unique             | robot_id, node_id        | YES    | btree |                           |
| idx_robot_nodes_working_memory     | robot_id, working_memory |        | btree | `(working_memory = true)` |

## Foreign Keys

| Column   | References             | On Delete | On Update | Name                |
| -------- | ---------------------- | --------- | --------- | ------------------- |
| robot_id | [robots](robots.md).id | cascade   |           | fk_rails_9b003078a8 |
| node_id  | [nodes](nodes.md).id   | cascade   |           | fk_rails_f2fc98d49e |

## Migrations

| Version | Migration                                                          | Changes to this table                                                                                                                              |
| ------- | ------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| 00007   | [create_robot_nodes](https://github.com/MadBomber/htm/blob/main/db/migrate/00007_create_robot_nodes.rb) | `create_table`, `add_index [robot_id, node_id]`, `add_index robot_id`, `add_index node_id`, `add_index last_remembered_at`, `add_index deleted_at` |

[Back to the index](INDEX.md)
