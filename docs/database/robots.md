# robots

Registry of all LLM robots using the HTM system

**Kind:** table · **Primary key:** id · **Rows:** ~322 (estimate) · **Size:** 136.0 KB

## Relations

**Referenced by:**

- [node_links](node_links.md) via `robot_id`
- [robot_nodes](robot_nodes.md) via `robot_id`

![robots entity relationship diagram](robots.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column      | Type                     | Null | Default                            | Key | Description                             |
| ----------- | ------------------------ | ---- | ---------------------------------- | --- | --------------------------------------- |
| id          | bigint                   | NO   | nextval('robots_id_seq'::regclass) | PK  |                                         |
| name        | text                     | YES  |                                    |     | Human-readable name for the robot       |
| created_at  | timestamp with time zone | YES  | CURRENT_TIMESTAMP                  |     | When the robot was first registered     |
| last_active | timestamp with time zone | YES  | CURRENT_TIMESTAMP                  |     | Last time the robot accessed the system |

## Referenced By

| Table                         | Column   | On Delete | Name                |
| ----------------------------- | -------- | --------- | ------------------- |
| [node_links](node_links.md)   | robot_id | nullify   | fk_node_links_robot |
| [robot_nodes](robot_nodes.md) | robot_id | cascade   | fk_rails_9b003078a8 |

## Migrations

| Version | Migration                                                | Changes to this table |
| ------- | -------------------------------------------------------- | --------------------- |
| 00002   | [create_robots](https://github.com/MadBomber/htm/blob/main/db/migrate/00002_create_robots.rb) | `create_table`        |

[Back to the index](INDEX.md)
