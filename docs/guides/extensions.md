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

**Register the extension in every process that sets up, migrates, dumps, checks or drops the database.** The registration is not stored. A process without it leaves the extension's tables in a schema dump, does not drop them, and reports them as drift. Registering the same extension twice changes nothing.

In a Rails application, an initializer is the place:

```ruby
# config/initializers/htm.rb
HTM::Database.register_extension :xyzzy, migrations: Rails.root.join("db/htm")
```

Keep these files out of `db/migrate`, which Rails runs itself, and run them with `bin/rails runner "HTM::Database.migrate"`.

## Writing a migration

A file is named `<number>_<name>.rb` and defines one subclass of `HTM::Migration`, outside any module. Two extensions may use the same class name.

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

HTM runs only `up`. To take an extension out, drop its `xyzzy_*` tables yourself, or `HTM::Database.drop` together with HTM's.

### Only its own tables

HTM compares the schema before and after each migration of an extension. If anything outside the prefix differs, the migration is rolled back:

```
xyzzy migration 00002_tidy_up was rolled back. It may create and change only tables, views and sequences named xyzzy_*, but it left:
  - table authors: added
  - table nodes: column metadata missing
```

This covers tables, columns, indexes, constraints, triggers, views and statistics, those of other extensions included. A foreign key to one of HTM's tables is allowed.

Functions, types and PostgreSQL extensions are refused even with the prefix, because `pg_dump` cannot leave them out of HTM's `db/schema.sql`. Use a `CHECK` constraint in place of an enum.

Rows are not compared: a migration that deletes memories is not noticed.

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

If the block returns `false` or `nil`, the run stops with an `HTM::MigrationError` holding the message, and nothing is changed.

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

It is empty when nothing does. Tables of registered extensions are left out; a table that belongs to neither HTM nor one of them is reported. Rows, comments, privileges and the order of columns are not compared. Run HTM's pending migrations first, or what they would change is reported too.

To compare, it loads `db/schema.sql` into a temporary schema and rolls that back. The database user must be allowed to create a schema.
