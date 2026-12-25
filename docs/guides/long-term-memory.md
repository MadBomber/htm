# Long-term Memory

Long-term memory is HTM's durable PostgreSQL storage layer. This guide covers database operations, maintenance, performance optimization, and advanced queries.

## Architecture Overview

Long-term memory provides:

- **Permanent storage** for all memories (forgetting is a soft delete unless you confirm a permanent one)
- **Vector embeddings** via pgvector (`sparsevec(2000)` column, HNSW cosine index)
- **Full-text search** via PostgreSQL's tsvector, plus pg_trgm trigram matching for typos
- **Temporal filtering** on event time (`occurred_at`/`occurred_until`), recording time (`created_at`) and validity (`valid_from`/`valid_until`); natural language timeframes are parsed with the Chronic gem
- **Relationship graphs**: embedding-similarity and entity edges (`node_relationships`) and history/provenance links (`node_links`)
- **Shared memory**: every robot reads and writes the same nodes; `robot_nodes` records which robot remembered what

![Long-term Memory Architecture](../assets/images/htm-long-term-memory-architecture.svg)

HTM talks to PostgreSQL through [Sequel](https://sequel.jeremyevans.net/). `HTM.db` is the process-wide `Sequel::Database` (it connects on first use), and the models live under `HTM::Models`.

## Database Schema

The full schema is in `db/schema.sql`; every table is documented in the [database reference](../database/README.md) and the [schema guide](../development/schema.md). The main tables:

### Nodes Table

The primary storage for memories:

| Column | Type | Purpose |
|--------|------|---------|
| `id` | bigint | Primary key |
| `content` | text | The memory |
| `content_hash` | varchar(64) | SHA-256 of the content; unique among the active nodes of a namespace |
| `token_count` | integer | Tokens in the content |
| `embedding` | sparsevec(2000) | Embedding; only non-zero values are stored |
| `embedding_dimension` | integer | The model's real dimension |
| `metadata` | jsonb | Arbitrary key-value data (GIN index) |
| `access_count`, `last_accessed` | integer, timestamptz | Recall statistics |
| `restated_count` | integer | How often it was stated (starts at 1) |
| `created_at`, `updated_at` | timestamptz | When HTM stored/changed the row |
| `occurred_at`, `occurred_until` | timestamptz | When it happened (`occurred_at` is never null) |
| `valid_from`, `valid_until` | timestamptz | When the stated state was true |
| `time_source` | text | Where `occurred_at` came from (`recorded`, `stated`, `inferred`, `derived`, `frontmatter`, `file`) |
| `epistemic_status`, `confidence` | text, real | How it is known (`asserted`, `extracted`, `inferred`, `hypothesis`) and how sure |
| `source_id`, `chunk_position` | bigint, integer | File source and position for loaded file chunks |
| `deleted_at` | timestamptz | Soft delete (null = active) |

Main indexes: `idx_nodes_embedding` (HNSW, `sparsevec_cosine_ops`), `idx_nodes_content_gin` (full-text), `idx_nodes_content_trgm_gist` (fuzzy matching), `idx_nodes_content_trgm` (`ILIKE`), `idx_nodes_metadata` (GIN), `idx_nodes_content_hash_unique` (partial, active nodes) and B-tree indexes on `created_at`, `occurred_at`, `valid_until` and `deleted_at`.

### Relationship Tables

- **`node_relationships`**: weighted `related_to` edges between nodes with similar embeddings or shared entities (`source_id`, `target_id`, `rel_type`, `origin`, `weight` 0-1), written by `GenerateRelationshipsJob`
- **`node_links`**: typed history and provenance links (`from_node_id`, `to_node_id`, `kind`, `transition`, `reason`, `robot_id`); kinds include `supersedes`, `merged_into`, `archived_into` and `derived_from`. See [Memory Timelines](timeline.md)

### Tag Tables

- **`tags`**: one row per hierarchical tag name (`database:postgresql`), unique
- **`node_tags`**: many-to-many join between nodes and tags

### Robot Tables

- **`robots`**: registry (`id`, `name`, `created_at`, `last_active`)
- **`robot_nodes`**: which robot remembered which node (`first_remembered_at`, `last_remembered_at`, `remember_count`) and whether it is in that robot's working memory

### File Sources Table

- **`file_sources`**: files loaded with `load_file`/`load_directory` (path, mtime, frontmatter); see [File Loading](file-loading.md)

## Database Operations

### Direct Database Queries

While HTM provides a high-level API, you can query the database directly through `HTM.db`:

```ruby
require 'htm'

db = HTM.db  # Sequel::Database, connected from HTM's configuration

# Query active nodes
db.fetch("SELECT id, content FROM nodes WHERE deleted_at IS NULL ORDER BY created_at DESC LIMIT 10").each do |row|
  puts "#{row[:id]}: #{row[:content]}"
end

# Query with placeholders
db.fetch(
  "SELECT id, content FROM nodes WHERE deleted_at IS NULL AND metadata @> ?::jsonb",
  { category: "decision" }.to_json
).all

# Or use the Sequel models (HTM::Models::Node only sees active nodes)
HTM::Models::Node.where(epistemic_status: 'inferred').limit(10).all
```

### Using LongTermMemory Directly

Access the long-term memory layer (advanced usage):

```ruby
# Access via HTM instance
ltm = htm.long_term_memory

# The recommended way to add memories is via HTM
node_id = htm.remember(
  "Test memory",
  tags: ["test"],
  metadata: { category: "fact" }
)

# Retrieve a node by ID (counts as an access); returns a Hash with String keys, or nil
node = ltm.retrieve(node_id)
puts "Content: #{node['content']}"
puts "Created: #{node['created_at']}"

# Tags of a node
ltm.node_topics(node_id)  # => ["test"]
```

## Memory Statistics

`ltm.stats` collects the common numbers in one call:

```ruby
stats = htm.long_term_memory.stats
stats[:total_nodes]     # Active nodes
stats[:nodes_by_robot]  # { robot_id => count }
stats[:total_tags]
stats[:oldest_memory]   # created_at of the oldest node
stats[:newest_memory]
stats[:active_robots]
stats[:robot_activity]  # [{ id:, name:, last_active: }, ...]
stats[:database_size]   # Bytes
```

The same numbers from the models:

```ruby
# Total nodes
total_nodes = HTM::Models::Node.count
puts "Total nodes: #{total_nodes}"

# Nodes by robot via robot_nodes join table
robot_counts = HTM::Models::RobotNode.group_and_count(:robot_id).as_hash(:robot_id, :count)
puts "Nodes by robot:"
robot_counts.each do |robot_id, count|
  robot = HTM::Models::Robot[robot_id]
  puts "  #{robot.name}: #{count} nodes"
end

# Total tags
puts "Total tags: #{HTM::Models::Tag.count}"

# Time range
oldest = HTM::Models::Node.min(:created_at)
newest = HTM::Models::Node.max(:created_at)
puts "Oldest memory: #{oldest}"
puts "Newest memory: #{newest}"

# Active robots
puts "Active robots: #{HTM::Models::Robot.count}"
HTM::Models::Robot.order(Sequel.desc(:last_active)).each do |robot|
  puts "  #{robot.name}: last active #{robot.last_active}"
end
```

From the shell, `htm stats` and `htm db stats` print similar summaries.

## Advanced Queries

### Query by Date Range

```ruby
# Get all memories that happened in a specific month
start_date = Time.new(2024, 1, 1)
end_date = Time.new(2024, 1, 31, 23, 59, 59)

rows = HTM.db.fetch(<<~SQL, start_date, end_date).all
  SELECT id, content, occurred_at
  FROM nodes
  WHERE deleted_at IS NULL
    AND occurred_at BETWEEN ? AND ?
  ORDER BY occurred_at DESC
SQL

rows.each do |row|
  puts "#{row[:occurred_at]}: #{row[:content][0..50]}..."
end
```

`htm.recall(topic, timeframe: start_date..end_date)` does the same with a search, and also matches memories whose span (`occurred_at` to `occurred_until`) overlaps the range.

### Query by Metadata and Status

```ruby
# Find inferred decisions
rows = HTM.db.fetch(<<~SQL, { category: "decision" }.to_json, 'inferred').all
  SELECT id, content, confidence, created_at
  FROM nodes
  WHERE deleted_at IS NULL
    AND metadata @> ?::jsonb
    AND epistemic_status = ?
  ORDER BY confidence DESC NULLS LAST, created_at DESC
SQL

puts "Inferred decisions:"
rows.each do |row|
  puts "- [#{row[:confidence]}] #{row[:content][0..100]}..."
end
```

### Query Relationships

```ruby
# Find all nodes related to a specific node
rows = HTM.db.fetch(<<~SQL, node_id).all
  SELECT n.id, n.content, r.weight
  FROM node_relationships r
  JOIN nodes n ON n.id = r.target_id
  WHERE r.source_id = ?
    AND n.deleted_at IS NULL
  ORDER BY r.weight DESC
SQL

puts "Related nodes:"
rows.each do |row|
  puts "- (#{row[:weight].round(2)}) #{row[:content][0..50]}..."
end
```

`htm related ID` prints the same from the shell.

### Query by Tags

```ruby
# Find all nodes with a tag or any tag below it
rows = HTM.db.fetch(<<~SQL, 'architecture', 'architecture:%').all
  SELECT DISTINCT n.id, n.content, n.created_at
  FROM nodes n
  JOIN node_tags nt ON nt.node_id = n.id
  JOIN tags t ON t.id = nt.tag_id
  WHERE n.deleted_at IS NULL
    AND (t.name = ? OR t.name LIKE ?)
  ORDER BY n.created_at DESC
SQL

puts "Architecture-related memories:"
rows.each do |row|
  puts "- #{row[:content][0..80]}..."
end

# The same through LongTermMemory (prefix match by default)
htm.long_term_memory.nodes_by_topic("architecture")
```

### Most Active Robots

```ruby
# Find robots with most contributions
rows = HTM.db.fetch(<<~SQL).all
  SELECT r.name, r.id, COUNT(rn.node_id) AS memory_count
  FROM robots r
  LEFT JOIN robot_nodes rn ON rn.robot_id = r.id
  GROUP BY r.id, r.name
  ORDER BY memory_count DESC
SQL

puts "Robot contributions:"
rows.each do |row|
  puts "#{row[:name]}: #{row[:memory_count]} memories"
end
```

### Time-Based Activity

```ruby
# Get activity by day
rows = HTM.db.fetch(<<~SQL).all
  SELECT DATE(created_at) AS date, COUNT(*) AS count
  FROM nodes
  WHERE created_at >= CURRENT_DATE - INTERVAL '30 days'
  GROUP BY DATE(created_at)
  ORDER BY date DESC
SQL

puts "Activity last 30 days:"
rows.each do |row|
  puts "#{row[:date]}: #{row[:count]} memories"
end
```

## Database Maintenance

### Vacuuming

PostgreSQL requires periodic vacuuming:

```ruby
# Manual vacuum (VACUUM cannot run inside a transaction; Sequel's run does not open one)
%w[nodes node_tags tags node_relationships node_links robot_nodes].each do |table|
  HTM.db.run("VACUUM ANALYZE #{table}")
end

puts "Vacuum completed"
```

### Reindexing

Rebuild indexes for optimal performance:

```ruby
# Reindex vector index
HTM.db.run("REINDEX INDEX idx_nodes_embedding")

# Reindex full-text and trigram indexes
HTM.db.run("REINDEX INDEX idx_nodes_content_gin")
HTM.db.run("REINDEX INDEX idx_nodes_content_trgm")
HTM.db.run("REINDEX INDEX idx_nodes_content_trgm_gist")
```

### Cleanup Old Soft-Deleted Nodes

Periodically purge soft-deleted nodes to reclaim storage:

```ruby
# Purge nodes soft-deleted more than 90 days ago
htm.purge_deleted(older_than: Time.now - (90 * 24 * 60 * 60), confirm: :confirmed)
```

The propositions forgotten with a memory are purged with it (see [Forgetting a Memory](propositions.md#forgetting-a-memory)).

From the shell, `htm purge` does the same, and `htm db purge_all` also removes orphaned tags and links. Each covers one [namespace](namespaces.md#deleting-one). Purged nodes cannot be restored; superseded, merged and archived states are soft-deleted too, so purging them also removes those states from their [timelines](timeline.md).

## Performance Optimization

### Analyzing Query Performance

```ruby
# Explain query plan
query = <<~SQL
  SELECT id, content FROM nodes
  WHERE deleted_at IS NULL
  AND metadata @> '{"category": "decision"}'::jsonb
  ORDER BY occurred_at DESC
  LIMIT 10
SQL

# Get query plan
HTM.db.fetch("EXPLAIN ANALYZE #{query}").each { |row| puts row.values.first }
```

### Index Usage Statistics

```ruby
# Check index usage
rows = HTM.db.fetch(<<~SQL).all
  SELECT
    schemaname,
    relname AS tablename,
    indexrelname AS indexname,
    idx_scan AS scans,
    idx_tup_read AS tuples_read,
    idx_tup_fetch AS tuples_fetched
  FROM pg_stat_user_indexes
  WHERE schemaname = 'public'
  ORDER BY idx_scan DESC
SQL

puts "Index usage statistics:"
rows.each do |row|
  puts "#{row[:indexname]}: #{row[:scans]} scans, #{row[:tuples_read]} tuples"
end
```

### Table Size Analysis

```ruby
# Check table sizes
rows = HTM.db.fetch(<<~SQL).all
  SELECT
    tablename,
    pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename)) AS size
  FROM pg_tables
  WHERE schemaname = 'public'
  ORDER BY pg_total_relation_size(schemaname||'.'||tablename) DESC
SQL

puts "Table sizes:"
rows.each do |row|
  puts "#{row[:tablename]}: #{row[:size]}"
end
```

`htm db info` shows the database size, tables and extensions.

### Optimizing Vector Searches

```ruby
# HNSW index parameters are set when the index is created (db/schema.sql):
#
# CREATE INDEX idx_nodes_embedding ON nodes
#   USING hnsw (embedding sparsevec_cosine_ops)
#   WITH (m = 16, ef_construction = 64);
#
# m: max connections per layer; ef_construction: build time/accuracy tradeoff.
# HNSW on sparsevec indexes at most 1,000 non-zero values, so embedding
# models with more than 1,000 dimensions are rejected.

# For queries, set ef_search before connecting (1 to 1000, default 200;
# higher = more accurate but slower). It applies to every pooled connection.
HTM.configure { |config| config.database.hnsw_ef_search = 400 }
```

The pool applies `database.statement_timeout` to every connection; raise it for long maintenance queries in the [configuration](configuration.md).

## Backup and Restore

### Backup Database

```bash
# Full database backup
pg_dump -h localhost -U user -d htm_production -F c -f htm_backup.dump

# Backup just the schema
pg_dump -h localhost -U user -d htm_production -s -f htm_schema.sql

# Backup just the data
pg_dump -h localhost -U user -d htm_production -a -f htm_data.sql
```

### Restore Database

```bash
# Restore from custom format
pg_restore -h localhost -U user -d htm_production htm_backup.dump

# Restore from SQL format
psql -h localhost -U user -d htm_production -f htm_schema.sql
psql -h localhost -U user -d htm_production -f htm_data.sql
```

Database names follow the `{service}_{environment}` [naming convention](../database/naming-convention.md).

### Backup Ruby Script

```ruby
require 'open3'

def backup_database
  config = HTM::Database.default_config  # PG-style keys: host, port, dbname, user, password

  timestamp = Time.now.strftime("%Y%m%d_%H%M%S")
  backup_file = "htm_backup_#{timestamp}.dump"

  cmd = [
    "pg_dump",
    "-h", config[:host],
    "-p", config[:port].to_s,
    "-U", config[:user].to_s,
    "-d", config[:dbname],
    "-F", "c",  # Custom format
    "-f", backup_file
  ]

  # Set password via environment
  env = { "PGPASSWORD" => config[:password].to_s }

  _stdout, stderr, status = Open3.capture3(env, *cmd)
  raise "Backup failed: #{stderr}" unless status.success?

  backup_file
end

# Usage
backup_database
```

## Monitoring and Observability

### Connection Pooling

HTM keeps one Sequel connection pool per process (`database.pool_size`, default 10; `database.timeout` is the wait for a free connection). You can monitor connections in PostgreSQL:

```ruby
# Check connections to this database
row = HTM.db.fetch(<<~SQL).first
  SELECT
    count(*) AS total,
    count(*) FILTER (WHERE state = 'active') AS active,
    count(*) FILTER (WHERE state = 'idle') AS idle
  FROM pg_stat_activity
  WHERE datname = current_database()
SQL

puts "Connections: #{row[:total]}"
puts "  Active: #{row[:active]}"
puts "  Idle: #{row[:idle]}"
```

### Slow Query Log

Enable slow query logging in PostgreSQL:

```sql
-- In postgresql.conf or via SQL
ALTER DATABASE your_database SET log_min_duration_statement = 1000;  -- Log queries > 1s
```

With telemetry enabled, HTM also reports `htm.search.latency` per strategy; see [Telemetry](telemetry.md).

### Custom Monitoring

```ruby
class DatabaseMonitor
  def initialize(db = HTM.db)
    @db = db
  end

  def health_check
    # Check connectivity and table accessibility
    @db.get(Sequel.lit("1"))
    @db[:nodes].count
    @db[:node_relationships].count

    { status: :healthy, message: "All checks passed" }
  rescue Sequel::Error => e
    { status: :error, message: e.message }
  end

  def performance_report
    {
      total_nodes: HTM::Models::Node.count,
      nodes_size: @db.get(Sequel.function(:pg_size_pretty, Sequel.function(:pg_total_relation_size, 'nodes'))),
      cache_hit_ratio: @db.fetch(<<~SQL).get(:ratio).to_f
        SELECT sum(heap_blks_hit) / NULLIF(sum(heap_blks_hit) + sum(heap_blks_read), 0) AS ratio
        FROM pg_statio_user_tables
        WHERE schemaname = 'public'
      SQL
    }
  end

  def alert_if_unhealthy
    health = health_check

    if health[:status] != :healthy
      # Send alert (email, Slack, etc.)
      warn "Database unhealthy: #{health[:message]}"
    end
  end
end

monitor = DatabaseMonitor.new
puts monitor.health_check
puts monitor.performance_report
```

`htm db verify` checks the connection and the pgvector and pg_trgm extensions from the shell.

## Best Practices

### 1. Use Placeholders

```ruby
# Good: Use placeholders
HTM.db.fetch("SELECT id, content FROM nodes WHERE id = ? AND epistemic_status = ?", node_id, status).all

# Avoid: String interpolation (SQL injection risk)
# HTM.db.fetch("SELECT * FROM nodes WHERE content LIKE '%#{term}%'")
```

### 2. Connection Management

```ruby
# Good: Use HTM's internal connection handling
htm.remember(...)  # Manages connections automatically

# Advanced: borrow a pooled connection for several statements
HTM.db.synchronize do |conn|
  # conn is a PG::Connection; it returns to the pool after the block
end
```

### 3. Batch Operations

```ruby
# Store memories through remember (it deduplicates, links the robot and
# enqueues the embedding, tag and proposition jobs); there is no bulk insert API
facts.each { |fact| htm.remember(fact) }

# For your own multi-statement changes, use a transaction
HTM.db.transaction do
  # ...
end
```

### 4. Regular Maintenance

```ruby
# Schedule regular maintenance, e.g. from cron with the whenever gem
# (schedule.rb)
every 1.day, at: '2:00 am' do
  runner "HTM.db.run('VACUUM ANALYZE nodes')"
end

every 1.week, at: '3:00 am' do
  runner "HTM.db.run('REINDEX INDEX idx_nodes_embedding')"
end
```

### 5. Monitor Growth

```ruby
# Track database growth over time
class GrowthTracker
  def initialize(htm, log_file: "database_growth.log")
    @htm = htm
    @log_file = log_file
  end

  def log_stats
    stats = @htm.long_term_memory.stats

    entry = {
      timestamp: Time.now,
      total_nodes: stats[:total_nodes],
      database_size: stats[:database_size]
    }

    File.open(@log_file, 'a') do |f|
      f.puts entry.to_json
    end
  end
end

# Run daily
tracker = GrowthTracker.new(htm)
tracker.log_stats
```

## Troubleshooting

### Connection Issues

```ruby
# Test connection
begin
  HTM.db.test_connection
  puts "Connection successful"
rescue Sequel::DatabaseConnectionError => e
  puts "Connection failed: #{e.message}"
  puts "Check HTM_DATABASE__URL (or the database: section of your config)"
end
```

From the shell: `htm db verify`.

### Slow Queries

```ruby
# Time a query
start = Time.now
count = HTM::Models::Node.where(epistemic_status: 'asserted').count
elapsed = Time.now - start

puts "Query counted #{count} rows in #{elapsed}s"

if elapsed > 1.0
  puts "Slow query detected! Consider:"
  puts "- Adding indexes"
  puts "- Using LIMIT"
  puts "- Narrowing date range"
end
```

### Disk Space Issues

```ruby
# Check disk usage
size_gb = HTM.db.get(Sequel.function(:pg_database_size, Sequel.function(:current_database))) / (1024.0 ** 3)

puts "Database size: #{size_gb.round(2)} GB"

if size_gb > 10
  puts "Large database. Consider:"
  puts "- Purging old soft-deleted nodes (htm purge)"
  puts "- Archiving cold memories (the archivist robot team)"
  puts "- VACUUM FULL during a maintenance window"
end
```

## Next Steps

- [**Working Memory**](working-memory.md) - Understand the memory tier above long-term
- [**Adding Memories**](adding-memories.md) - Learn how memories are stored
- [**Search Strategies**](search-strategies.md) - Optimize retrieval from long-term memory

## Complete Example

```ruby
require 'htm'

# Initialize HTM
htm = HTM.new(robot_name: "Database Admin")

# Add some test data
puts "Adding test data..."
node_ids = []
10.times do |i|
  node_id = htm.remember(
    "Test memory number #{i}",
    tags: ["test", "batch:#{i / 5}"],
    metadata: { category: "fact", index: i }
  )
  node_ids << node_id
end

# Get statistics from the models
puts "\n=== Database Statistics ==="
puts "Total nodes: #{HTM::Models::Node.count}"
puts "Total tags: #{HTM::Models::Tag.count}"
puts "Active robots: #{HTM::Models::Robot.count}"

# Query by tag
puts "\n=== Query by Tag ==="
test_tag = HTM::Models::Tag.first(name: "test")
if test_tag
  tagged_nodes = test_tag.nodes
  puts "Found #{tagged_nodes.count} nodes with tag 'test'"
  tagged_nodes.each do |node|
    puts "- #{node.id}: #{node.content}"
  end
end

# Performance check
puts "\n=== Performance Metrics ==="
puts "Table sizes:"
puts "  nodes: #{HTM::Models::Node.count} records"
puts "  tags: #{HTM::Models::Tag.count} records"
puts "  node_tags: #{HTM::Models::NodeTag.count} records"

# Cleanup test data (soft delete)
puts "\n=== Cleanup ==="
node_ids.each do |node_id|
  htm.forget(node_id)  # Soft delete by default
end
puts "Test data soft-deleted (recoverable)"
```
