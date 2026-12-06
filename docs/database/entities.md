# entities

Named entities (people, organizations, places, ...): one row per real-world thing

**Kind:** table · **Primary key:** id · **Size:** 56.0 KB

## Relations

**References:**

- [entities](entities.md) via `merged_into_id`

**Referenced by:**

- [entity_aliases](entity_aliases.md) via `entity_id`
- [node_entities](node_entities.md) via `entity_id`

![entities entity relationship diagram](entities.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column         | Type                     | Null | Default           | Key           | Description                                                                                  |
| -------------- | ------------------------ | ---- | ----------------- | ------------- | -------------------------------------------------------------------------------------------- |
| id             | bigint                   | NO   |                   | PK            |                                                                                              |
| name           | text                     | NO   |                   |               | Canonical name of the entity                                                                 |
| entity_type    | text                     | NO   |                   |               | Kind of thing: person, organization, location, product, event or a configured custom type    |
| description    | text                     | YES  |                   |               | Optional short summary of the entity                                                         |
| metadata       | jsonb                    | NO   | {}                |               | Arbitrary key-value data about the entity                                                    |
| merged_into_id | bigint                   | YES  |                   | FK → entities | Entity this one was merged into (NULL when it stands for itself); clear it to undo the merge |
| created_at     | timestamp with time zone | NO   | CURRENT_TIMESTAMP |               |                                                                                              |
| updated_at     | timestamp with time zone | NO   | CURRENT_TIMESTAMP |               |                                                                                              |
| deleted_at     | timestamp with time zone | YES  |                   |               | Soft delete timestamp (NULL when active)                                                     |

## Indexes

| Name                          | Columns                  | Unique | Using | Condition                                             |
| ----------------------------- | ------------------------ | ------ | ----- | ----------------------------------------------------- |
| idx_entities_merged_into      | merged_into_id           |        | btree | `(merged_into_id IS NOT NULL)`                        |
| idx_entities_name_trgm        | name                     |        | gin   |                                                       |
| idx_entities_type_lower_name  | entity_type, lower(name) |        | btree |                                                       |
| idx_entities_type_name_unique | entity_type, lower(name) | YES    | btree | `((deleted_at IS NULL) AND (merged_into_id IS NULL))` |

## Foreign Keys

| Column         | References                 | On Delete | On Update | Name                    |
| -------------- | -------------------------- | --------- | --------- | ----------------------- |
| merged_into_id | [entities](entities.md).id | nullify   |           | fk_entities_merged_into |

## Referenced By

| Table                               | Column         | On Delete | Name                     |
| ----------------------------------- | -------------- | --------- | ------------------------ |
| [entities](entities.md)             | merged_into_id | nullify   | fk_entities_merged_into  |
| [entity_aliases](entity_aliases.md) | entity_id      | cascade   | fk_entity_aliases_entity |
| [node_entities](node_entities.md)   | entity_id      | cascade   | fk_node_entities_entity  |

## Check Constraints

| Name                              | Expression             |
| --------------------------------- | ---------------------- |
| chk_entities_not_merged_into_self | `merged_into_id <> id` |

## Migrations

| Version | Migration                                                    | Changes to this table                                            |
| ------- | ------------------------------------------------------------ | ---------------------------------------------------------------- |
| 00015   | [create_entities](https://github.com/MadBomber/htm/blob/main/db/migrate/00015_create_entities.rb) | `create_table`, `add_index merged_into_id`, `CREATE INDEX (SQL)` |

[Back to the index](INDEX.md)
