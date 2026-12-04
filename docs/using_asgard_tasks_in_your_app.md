# Using HTM's Asgard Tasks in Your Application

HTM ships its maintenance tasks as [asgard](https://github.com/MadBomber/asgard) task files in the gem, under `lib/htm/loki/`. Import them into your application's `.loki` and the `db`, `enrich`, `files` and `tags` groups are available in your project.

## Quick Setup

1. Install asgard (it needs Ruby 4.0+ and a C++17 compiler for one native extension):

    ```bash
    gem install asgard
    ```

2. Import HTM's task files from your application's `.loki`, the file asgard looks for in the current directory and its parents:

    ```ruby
    # .loki
    require "htm/loki"
    import "#{Asgard.glob_escape(HTM.loki_dir)}/*.loki"
    ```

3. Configure the database (see [Environment Configuration](#environment-configuration)) and run a task:

    ```bash
    asgard db help
    asgard db setup
    ```

`require "htm/loki"` loads nothing but `HTM.loki_dir`, the absolute path of the task files. HTM itself is loaded by the first task that needs it, so `asgard help` stays fast and works even before the database is configured. `Asgard.glob_escape` keeps a gem path containing glob characters from being read as a pattern.

### Bundled applications

asgard runs outside Bundler, so `require "htm/loki"` finds the newest htm gem installed on the machine. When the version your Gemfile locks matters (or htm comes from a `path:` or `git:` source), add asgard to the bundle and run it through Bundler:

```ruby
# Gemfile
group :development do
  gem "asgard"
end
```

```bash
bundle exec asgard db migrate
```

### Importing only some groups

Each file loads on its own:

```ruby
# .loki
require "htm/loki"
import File.join(Asgard.glob_escape(HTM.loki_dir), "db.loki")
import File.join(Asgard.glob_escape(HTM.loki_dir), "files.loki")
```

## Available Tasks

```bash
asgard help                 # every task, yours and HTM's
asgard tree                 # the same, grouped

# Database
asgard db create            # create the database with pgvector and pg_trgm
asgard db setup             # schema and migrations
asgard db migrate           # pending migrations
asgard db status            # migration status
asgard db verify            # connection and pgvector check
asgard db info              # size, tables, extensions
asgard db stats             # record counts
asgard db console           # psql
asgard db seed              # sample data
asgard db drop --yes        # drop all HTM tables (destructive)
asgard db reset --yes       # drop and set up again (destructive)

# Node enrichment (embeddings, tags, propositions)
asgard enrich stats
asgard enrich process_all

# Tags
asgard tags tree database
asgard tags export

# Files
asgard files load docs/guide.md --force
asgard files sync
```

The [Asgard Tasks Reference](development/asgard-tasks.md) describes every task.

## Environment Configuration

The tasks pick the database from the environment, `HTM_ENV` > `RAILS_ENV` > `RACK_ENV` > `development`, and expect it to be named `<service>_<environment>` (see the [naming convention](database/naming-convention.md)). `HTM_DATABASE__URL` sets the connection.

### Option 1: direnv (Recommended)

```bash
# .envrc
export HTM_DATABASE__URL="postgresql://user:password@localhost:5432/myapp_development"

# Embedding and tag extraction
export HTM_EMBEDDING__PROVIDER=lms
export HTM_EMBEDDING__MODEL=text-embedding-nomic-embed-text-v1.5
export HTM_TAG__PROVIDER=lms
export HTM_TAG__MODEL=google/gemma-3-4b
```

```bash
direnv allow
```

### Option 2: Export in the shell

```bash
export HTM_DATABASE__URL="postgresql://user:password@localhost:5432/myapp_development"
asgard db info
```

### Option 3: A .env file

asgard's `dotenv` loads a `.env` file before any task runs:

```ruby
# .loki
class Tasks
  dotenv
end

require "htm/loki"
import "#{Asgard.glob_escape(HTM.loki_dir)}/*.loki"
```

## Real-World Example

```ruby
# .loki for MyApp
require "htm/loki"
import "#{Asgard.glob_escape(HTM.loki_dir)}/*.loki"

class Tasks
  default_task :start

  desc "Start the application"
  def start = sh "bundle exec ruby app.rb"

  desc "Set up the HTM database, then start the application"
  def bootstrap
    sh "asgard db setup"
    start
  end

  desc "Reset the HTM database and load sample data (destructive)"
  def dev_reset
    sh "asgard db reset --yes"
    sh "asgard db seed"
  end
end
```

```bash
asgard bootstrap      # first time
asgard dev_reset      # start over
asgard                # normal start
asgard db stats       # HTM database
```

`examples/06_example_app/.loki` in the HTM repository is a working version of this.

## Rails Applications

The HTM Railtie configures HTM's logger and job backend; it does not add Rake tasks. Import the task files from the application's `.loki` as above and keep using `bin/rails` for Rails' own tasks:

```bash
bin/rails db:migrate      # Rails migrations
asgard db migrate         # HTM migrations
```

A Rails project that also imports a `db` group from elsewhere (for example the shared `dev/rails/db.loki`) has two groups registered under one name; the one imported last wins. Register HTM's under another name after both imports:

```ruby
# .loki
import_up "dev/rails/*.loki"

require "htm/loki"
import "#{Asgard.glob_escape(HTM.loki_dir)}/*.loki"

class Tasks
  desc "db SUBCOMMAND", "Rails database tasks"
  subcommand "db", DbCommands          # Rails' db group keeps `db`

  desc "htm_db SUBCOMMAND", "HTM database tasks"
  subcommand "htm_db", HTMDbCommands   # HTM's becomes `htm_db`
end
```

The task classes are `HTMDbCommands`, `HTMEnrichCommands`, `HTMFilesCommands` and `HTMTagsCommands`.

## Without a .loki File

The `htm_mcp` executable runs the same tasks directly (asgard must be installed):

```bash
htm_mcp tasks                 # list
htm_mcp tasks db stats
htm_mcp tasks tags tree database
```

## CI/CD Pipeline

```yaml
# .github/workflows/test.yml
name: Tests
on: [push]

jobs:
  test:
    runs-on: ubuntu-latest

    services:
      postgres:
        image: pgvector/pgvector:pg17
        env:
          POSTGRES_PASSWORD: postgres
        ports: ["5432:5432"]
        options: >-
          --health-cmd pg_isready
          --health-interval 10s
          --health-timeout 5s
          --health-retries 5

    env:
      HTM_ENV: test
      HTM_DATABASE__URL: postgresql://postgres:postgres@localhost:5432/myapp_test

    steps:
      - uses: actions/checkout@v4

      - uses: ruby/setup-ruby@v1
        with:
          ruby-version: "4.0"
          bundler-cache: true

      - name: Set up the HTM database
        run: |
          bundle exec asgard db create
          bundle exec asgard db setup

      - name: Run tests
        run: bundle exec ruby -Itest -e 'Dir["test/**/*_test.rb"].each { require File.expand_path(it) }'
```

## Docker

```yaml
services:
  app:
    build: .
    environment:
      - HTM_DATABASE__URL=postgresql://postgres:postgres@db:5432/myapp_production
      - HTM_ENV=production
    depends_on:
      - db
    command: bash -c "asgard db migrate && asgard start"

  db:
    image: pgvector/pgvector:pg17
    environment:
      - POSTGRES_PASSWORD=postgres
```

## Troubleshooting

### The tasks are not listed

```bash
asgard --doctor
```

lists every `.loki` file that loaded, what each `import` found and which tasks each file defines. Check that:

1. the `.loki` with the `import` is in the directory you run asgard from, or one of its parents;
2. `require "htm/loki"` succeeds (`ruby -e 'require "htm/loki"; puts HTM.loki_dir'`);
3. with `bundle exec asgard`, asgard and htm are both in the Gemfile.

### Database not configured

```
Error: Database configuration not found
```

Set `HTM_DATABASE__URL`:

```bash
export HTM_DATABASE__URL="postgresql://user:password@host:5432/myapp_development"
asgard db info
```

### Permission errors

```
Error: permission denied for table nodes
```

```sql
GRANT ALL ON ALL TABLES IN SCHEMA public TO your_user;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO your_user;
```

## Best Practices

1. Configure the database through environment variables; never hardcode credentials.
2. Run `asgard db migrate`, not `db setup`, against production.
3. Check `asgard db status` before deploying.
4. Never run `db reset` or `db drop` against production.
5. Compose HTM's tasks into your own (`sh "asgard db setup"`) rather than copying them.

## See Also

- [Asgard Tasks Reference](development/asgard-tasks.md)
- [Database Tasks](database_asgard_tasks.md)
- [asgard documentation](https://madbomber.github.io/asgard)
