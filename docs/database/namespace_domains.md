# namespace_domains

The domain profiles assigned to a namespace; one without a row uses the configured ones

**Kind:** table · **Primary key:** namespace · **Rows:** ~0 (estimate) · **Size:** 48.0 KB

## Relations

No other table is related to this one.

![namespace_domains entity relationship diagram](namespace_domains.svg)

Solid edges are database foreign keys; dashed edges are polymorphic associations the models declare. The table names in the diagram are links, but only when the SVG is opened on its own from a checkout; on GitHub use the list above.

## Columns

| Column     | Type                     | Null | Default           | Key | Description                                      |
| ---------- | ------------------------ | ---- | ----------------- | --- | ------------------------------------------------ |
| namespace  | text                     | NO   |                   | PK  |                                                  |
| profiles   | text[]                   | NO   |                   |     | Names of domain profiles, in order of precedence |
| created_at | timestamp with time zone | NO   | CURRENT_TIMESTAMP |     |                                                  |
| updated_at | timestamp with time zone | NO   | CURRENT_TIMESTAMP |     |                                                  |

## Migrations

| Version | Migration                                                                      | Changes to this table |
| ------- | ------------------------------------------------------------------------------ | --------------------- |
| 00028   | [create_namespace_domains](https://github.com/MadBomber/htm/blob/main/db/migrate/00028_create_namespace_domains.rb) | `create_table`        |

[Back to the index](INDEX.md)
