# Extensions

An application built on HTM may need tables of its own beside HTM's: an index of authors over imported articles, for example, with foreign keys to `nodes`. An **extension** keeps them in HTM's database, with migrations of its own. SQL can then join them with memories, and one transaction can change both.

(An extension here is an HTM extension. PostgreSQL extensions, such as pgvector, are something else.)

## Registering one

```ruby
HTM::Database.register_extension :xyzzy, migrations: File.expand_path("db/migrate", __dir__)
HTM::Database.migrate
```

The name decides the rest:

- Every table, view and free-standing sequence is named `xyzzy_*`.
- `xyzzy_schema_migrations` records which of its migrations have run. Its `00001` has nothing to do with HTM's `00001`.

A name is at most 30 lowercase letters, digits and single underscores, and starts with a letter. It cannot be the start of one of HTM's table names (`node`, `tag`, `file`), nor overlap the prefix of another registered extension (`foo` and `foo_bar`). `HTM::ValidationError` says which rule was broken.

`HTM::Database.setup` and `migrate` run HTM's migrations first, then each extension's in the order they were registered.

**Register the extension in every process that sets up, migrates, dumps, checks or drops the database.** The registration is not stored. A process without it does not run the extension's migrations and reports its tables as drift. Registering the same extension twice changes nothing.

In a Rails application, an initializer is the place:

```ruby
# config/initializers/htm.rb
HTM::Database.register_extension :xyzzy, migrations: Rails.root.join("db/htm")
```

Keep these files out of `db/migrate`, which Rails runs itself, and run them with `bin/rails runner "HTM::Database.migrate"`.

### When a process has not registered it

`HTM::Database.drop` and `dump_schema` look for `*_schema_migrations` tables of extensions the process has not registered. If they find one they raise an `HTM::DatabaseError` that names its tables, and do nothing:

- Dropping only HTM's tables would remove the foreign keys but keep the extension's rows. New memories start again at id 1, so the rows would point at unrelated memories.
- The extension's tables would be written to HTM's `db/schema.sql`.

This applies to `htm db drop`, `htm db reset` and `htm db schema_dump` too. Register the extension and call the method from your application, or say what to do with the tables:

```ruby
HTM::Database.drop(unregistered: :drop)              # drops them as well
HTM::Database.dump_schema(unregistered: :leave_out)  # leaves them out of the file
```

The `htm` command registers an extension when it is told which library does: `htm db drop --require my_app/htm_extension`, or `HTM_REQUIRE=my_app/htm_extension`. `htm db drift` is `HTM::Database.drift` at the terminal. `drop`, `reset` and `schema_dump` in htm-cli have no `unregistered:` option: register the extension, or call the methods as above.

## Writing a migration

A file is named `<number>_<name>.rb` and defines one subclass of `HTM::Migration`, outside any module. Two extensions may use the same class name. Two files of one extension may not have the same number: `HTM::MigrationError` names them, and none of its migrations run.

```ruby
# db/htm/00001_create_authors.rb
class CreateAuthors < HTM::Migration
  def up
    create_table(:xyzzy_authors) do
      primary_key :id
      String :name, text: true, null: false
      foreign_key :node_id, :nodes, type: :Bignum, on_delete: :cascade
      index :node_id
    end
  end
end
```

A migration and its record are one transaction, so one that fails leaves nothing behind. It cannot use what PostgreSQL refuses in a transaction, such as `CREATE INDEX CONCURRENTLY`.

One process migrates a database at a time. A second one, in a deploy to several servers for example, waits for the first and then finds nothing pending. The lock is a PostgreSQL advisory lock, which a connection pooler in transaction mode does not keep: migrate over a direct connection.

HTM runs only `up`. To take an extension out, drop its `xyzzy_*` tables yourself, or `HTM::Database.drop` together with HTM's.

### Only its own tables

HTM compares the schema before and after each migration of an extension. If anything outside the prefix differs, the migration is rolled back:

```
xyzzy migration 00002_tidy_up was rolled back. It may create and change only tables, views and sequences named xyzzy_*, but it left:
  - table authors: added
  - table nodes: column metadata missing
```

A foreign key to one of HTM's tables is allowed. What is compared, in every schema and for other extensions' tables too:

- schemas and PostgreSQL extensions
- tables, views, materialized views, foreign tables and sequences, with their storage options, `UNLOGGED` and row security
- of a table: columns, indexes, constraints, triggers, rules, policies, extended statistics, the sequences that belong to its columns, and the tables it inherits from or that inherit from it
- functions and types (enum, composite, domain, range)
- collations, conversions, operators with their classes and families, and text search objects: that they exist

Schemas, functions, types and the objects of the last group are refused even with the prefix, because they would end up in HTM's `db/schema.sql`. Use a `CHECK` constraint in place of an enum. PostgreSQL extensions are refused as well.

What is not compared:

- **Rows.** A migration that deletes memories is not noticed.
- **The value a sequence has reached.** `ALTER SEQUENCE ... INCREMENT` is refused, `RESTART` is not.
- Comments, owners, privileges, and settings such as a column's storage or statistics target.
- Objects outside any schema: casts, publications, event triggers, foreign servers.

### Assertions

A migration can state what must be true before it runs. HTM's own migrations can do so too.

```ruby
class RequireCountry < HTM::Migration
  assert("every author must have a country") { db[:xyzzy_authors].where(country: nil).empty? }

  def up
    alter_table(:xyzzy_authors) { set_column_not_null :country }
  end
end
```

If the block returns `false` or `nil`, the run stops with an `HTM::MigrationError` holding the message, and nothing is changed. A migration that subclasses another one is checked against the assertions of both.

## Rows that point at memories

- **A soft-deleted memory keeps its row.** `forget`, a merge into a duplicate and a supersession set `nodes.deleted_at`, and `restore` can undo them. Your rows stay, so filter on it: `JOIN nodes n ON n.id = a.node_id AND n.deleted_at IS NULL`.
- **A permanent delete removes the row.** Give the foreign key `on_delete: :cascade` or `:set_null`. Without either, PostgreSQL refuses the delete, and `forget(soft: false)` and `purge_deleted` fail.
- **A merged memory keeps its id.** It is soft-deleted, and a `merged_into` link in `node_links` leads from it to the memory that was kept. Your rows are not moved.

## Drift

`HTM::Database.drift` compares the live schema with `db/schema.sql` and returns what differs:

```ruby
HTM::Database.drift.map(&:to_s)
# => ["table nodes: column mood added (text)", "table nodes: index idx_nodes_session missing", "table stray: added"]
```

It is empty when nothing does. Tables of registered extensions are left out; a table that belongs to neither HTM nor one of them is reported. It compares what the check of [an extension's migrations](#only-its-own-tables) compares, except that another schema is reported as a whole, without what it holds. The order of columns is not compared. Run HTM's pending migrations first, or what they would change is reported too.

To compare, it loads `db/schema.sql` into a temporary schema and rolls that back. The database user must be allowed to create a schema.
