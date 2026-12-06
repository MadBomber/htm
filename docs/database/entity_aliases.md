# entity_aliases

Alternate spellings of an entity

**Kind:** table · **Primary key:** id · **Size:** 48.0 KB

## Relations

**References:**

- [entities](entities.md) via `entity_id`

![entity_aliases entity relationship diagram](entity_aliases.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column    | Type   | Null | Default | Key           | Description                                                          |
| --------- | ------ | ---- | ------- | ------------- | -------------------------------------------------------------------- |
| id        | bigint | NO   |         | PK            |                                                                      |
| entity_id | bigint | NO   |         | FK → entities | Entity the alias names                                               |
| alias     | text   | NO   |         |               | Another spelling of the entity, unique per entity regardless of case |

## Indexes

| Name                           | Columns                 | Unique | Using | Condition |
| ------------------------------ | ----------------------- | ------ | ----- | --------- |
| idx_entity_aliases_alias_trgm  | alias                   |        | gin   |           |
| idx_entity_aliases_lower_alias | lower(alias)            |        | btree |           |
| idx_entity_aliases_unique      | entity_id, lower(alias) | YES    | btree |           |

## Foreign Keys

| Column    | References                 | On Delete | On Update | Name                     |
| --------- | -------------------------- | --------- | --------- | ------------------------ |
| entity_id | [entities](entities.md).id | cascade   |           | fk_entity_aliases_entity |

## Migrations

| Version | Migration                                                    | Changes to this table |
| ------- | ------------------------------------------------------------ | --------------------- |
| 00015   | [create_entities](https://github.com/MadBomber/htm/blob/main/db/migrate/00015_create_entities.rb) | `create_table`        |

[Back to the index](INDEX.md)
