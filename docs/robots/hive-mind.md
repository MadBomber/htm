# Hive Mind Architecture: Multi-Robot Shared Memory

HTM implements a "hive mind" architecture where multiple robots (AI agents) share a global memory database. This enables cross-robot learning, context continuity across sessions, and collaborative knowledge building without requiring users to repeat information.

## Overview

In the hive mind model, all robots access a single shared long-term memory database while maintaining independent working memory for process isolation. This design provides the best of both worlds: global knowledge sharing with local performance optimization.

![Hive Mind: Shared Long-Term Memory](../assets/images/hive-mind-shared-memory.svg)

!!! note "One memory per namespace"
    The robots of one [namespace](../guides/namespaces.md) share its memory, and by default there is one namespace, `default`. An application that must keep customers apart gives each its own.

!!! info "Related ADR"
    See [ADR-004: Multi-Robot Shared Memory (Hive Mind)](../architecture/adrs/004-hive-mind.md) for the complete architectural decision record.

## Why Hive Mind?

### Problems with Isolated Memory

When each robot has independent memory:

- Users repeat information across robots
- Context lost when switching robots
- No cross-robot learning
- Fragmented conversation history
- Architectural decisions made by one robot unknown to others

### Benefits of Shared Memory

With the hive mind architecture:

- **Context continuity**: User never repeats themselves
- **Cross-robot learning**: Knowledge compounds across agents
- **Seamless switching**: Switch robots without losing context
- **Unified knowledge base**: Single source of truth
- **Collaborative development**: Robots build on each other's work

!!! success "User Experience"
    With shared memory, users can switch from a code helper to a research assistant without explaining the project context again. The research assistant already knows what the code helper learned.

## Architecture Design

### Memory Topology

HTM uses a hybrid memory topology:

- **Long-Term Memory**: Shared globally across all robots
- **Working Memory**: Per-robot, process-local

![Memory Topology: Shared LTM + Local WM](../assets/images/memory-topology.svg)

### Why This Design?

**Shared Long-Term Memory:**

- Global knowledge base accessible to all robots
- Cross-robot context continuity
- Simplified architecture (single database)
- Unified search across all conversations

**Per-Robot Working Memory:**

- Fast O(1) local access without network overhead
- Process isolation (no distributed state synchronization unless you opt in with [Robot Groups](robot-groups.md))
- Independent token budgets per robot
- Simple implementation (Ruby Hash, no Redis needed)

!!! warning "Design Trade-off"
    This architecture optimizes for **single-user, multi-robot** scenarios. For multi-tenant deployments, add row-level security or database sharding by tenant_id.

## Robot Identification System

Every robot in the hive mind has an identity for attribution tracking and activity monitoring.

### Name and ID

HTM identifies a robot by its name:

#### 1. Robot Name (`robot_name`)

- **Type**: String (human-readable)
- **Format**: Any descriptive string (e.g., "Code Helper", "Research Assistant")
- **Generation**: `"robot_" + 8 random hex characters` if not provided (a new robot every time)
- **Purpose**: Identity, display, debugging, logging
- **Lookup**: `HTM.new` finds the robot with that name, or creates it, so the same name means the same robot across sessions and processes

#### 2. Robot ID (`robot_id`)

- **Type**: Integer (the `robots.id` primary key)
- **Generation**: Assigned by the database when the robot is first registered
- **Purpose**: Foreign key references (`robot_nodes`, `node_links`), attribution

### Robot Initialization

```ruby
# Option 1: Named robot (persistent identity)
htm = HTM.new(robot_name: "Code Helper")
# robot_name: "Code Helper"
# robot_id: the existing "Code Helper" robot's id, or a new one

# Option 2: Minimal (generated name, new robot each time)
htm = HTM.new
# robot_name: "robot_3f9a1c2b" (random)
# robot_id: a new id
```

!!! tip "Persistent vs Ephemeral Robots"
    - **Ephemeral**: No `robot_name`, so a new robot every session. Useful for testing or one-off tasks.
    - **Persistent**: Pass a stable `robot_name` (from config or the environment). Recommended for production robots.

### Robot Registry

All robots are registered in the `robots` table on first initialization:

```sql
CREATE TABLE robots (
  id BIGSERIAL PRIMARY KEY,                 -- robot_id
  name TEXT,                                -- robot_name
  created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
  last_active TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);
```

**Registration flow** (`HTM::LongTermMemory#register_robot`):

```ruby
def register_robot(robot_name)
  robot = HTM::Models::Robot.find_or_create(name: robot_name)
  robot.update(last_active: Time.now)
  robot.id
end
```

!!! info "Related ADR"
    See [ADR-008: Robot Identification System](../architecture/adrs/008-robot-identification.md) for detailed design decisions.

## Memory Attribution and Deduplication

HTM uses a many-to-many relationship between robots and nodes, enabling both content deduplication and attribution tracking.

### Attribution Schema

```sql
-- Nodes are content-deduplicated via SHA-256 hash
CREATE TABLE nodes (
  id BIGSERIAL PRIMARY KEY,
  content TEXT NOT NULL,
  content_hash VARCHAR(64),  -- SHA-256 for deduplication
  namespace TEXT NOT NULL DEFAULT 'default',
  ...
);
-- Unique among active nodes only, so a retired or forgotten state never blocks new content
CREATE UNIQUE INDEX idx_nodes_content_hash_unique ON nodes(namespace, content_hash) WHERE deleted_at IS NULL;

-- Robot-node relationships tracked in join table
CREATE TABLE robot_nodes (
  id BIGSERIAL PRIMARY KEY,
  robot_id BIGINT NOT NULL REFERENCES robots(id),
  node_id BIGINT NOT NULL REFERENCES nodes(id),
  first_remembered_at TIMESTAMPTZ,              -- When robot first saw this content
  last_remembered_at TIMESTAMPTZ,               -- When robot last tried to remember
  remember_count INTEGER NOT NULL DEFAULT 1,    -- How many times robot remembered this
  working_memory BOOLEAN NOT NULL DEFAULT FALSE, -- In this robot's working memory now
  created_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ,
  deleted_at TIMESTAMPTZ                        -- Soft delete (follows the node)
);

-- Indexes for efficient queries
CREATE UNIQUE INDEX idx_robot_nodes_unique ON robot_nodes(robot_id, node_id);
CREATE INDEX idx_robot_nodes_robot_id ON robot_nodes(robot_id);
CREATE INDEX idx_robot_nodes_node_id ON robot_nodes(node_id);
CREATE INDEX idx_robot_nodes_working_memory ON robot_nodes(robot_id, working_memory) WHERE working_memory = true;
```

### Content Deduplication

When a robot remembers content, HTM hashes it and looks for a node that already holds it:

```ruby
# Simplified from HTM#remember and HTM::LongTermMemory
content_hash = HTM::Models::Node.generate_content_hash(content)  # SHA-256

# An active node with this hash, else a plainly forgotten one (which is
# restored); a retired state (superseded, merged, archived) is never reused
existing_node = long_term_memory.reusable_node(content_hash)

if existing_node
  # Link robot to existing node (or bump its remember_count)
  long_term_memory.link_robot_to_node(robot_id: robot_id, node: existing_node)
  existing_node.id
else
  # Create a new node, link the robot, and enqueue embedding/tag jobs
  # ...
end
```

### Attribution Queries

#### Which robots remember this content?

```ruby
# Find all robots that have remembered a specific node
def robots_for_node(node_id)
  HTM::Models::RobotNode
    .where(node_id: node_id)
    .eager(:robot)
    .all
    .map do |rn|
      {
        robot_name: rn.robot.name,
        first_remembered_at: rn.first_remembered_at,
        remember_count: rn.remember_count
      }
    end
end

# Example
robots_for_node(123)
# => [
#   { robot_name: "Code Helper", first_remembered_at: 2025-01-15 ..., remember_count: 3 },
#   { robot_name: "Research Bot", first_remembered_at: 2025-01-16 ..., remember_count: 1 }
# ]
```

#### Nodes shared by multiple robots

```ruby
# Find content that multiple robots have remembered
def shared_memories(min_robots: 2, limit: 50)
  robot_count = Sequel.function(:count, Sequel.lit('DISTINCT robot_nodes.robot_id'))

  HTM::Models::Node
    .join(:robot_nodes, node_id: :id)
    .group(Sequel[:nodes][:id])
    .having(robot_count >= min_robots)
    .order(Sequel.desc(robot_count))
    .limit(limit)
    .select_all(:nodes)
    .all
end

# Example
shared_memories(min_robots: 2)
# => Nodes that 2+ robots have remembered
```

#### Robot activity

```sql
-- Which robots have been active?
SELECT id, name, last_active
FROM robots
ORDER BY last_active DESC;

-- Which robot has remembered the most nodes?
SELECT r.name, COUNT(rn.node_id) as memory_count
FROM robots r
LEFT JOIN robot_nodes rn ON rn.robot_id = r.id AND rn.deleted_at IS NULL
GROUP BY r.id, r.name
ORDER BY memory_count DESC;

-- What has a specific robot remembered recently?
SELECT n.content, rn.first_remembered_at, rn.remember_count
FROM robot_nodes rn
JOIN nodes n ON n.id = rn.node_id
WHERE rn.robot_id = 1
ORDER BY rn.last_remembered_at DESC
LIMIT 50;
```

## Cross-Robot Knowledge Sharing

The power of the hive mind lies in automatic knowledge sharing across robots.

### Use Case 1: Cross-Session Context

A user works with Robot A in one session, then Robot B in another session. Robot B automatically knows what Robot A learned.

```ruby
# Session 1 - Robot A (Code Helper)
htm_a = HTM.new(robot_name: "Code Helper A")
htm_a.remember("User prefers debug_me over puts for debugging")
# Stored in long-term memory, linked to robot A via robot_nodes

# === User logs out, logs in next day ===

# Session 2 - Robot B (different process, same or different machine)
htm_b = HTM.new(robot_name: "Code Helper B")

# Robot B recalls preferences
memories = htm_b.recall("debugging preference", timeframe: "last 7 days")
# => Finds preference from Robot A!

# Robot B knows user preference without being told
```

### Use Case 2: Collaborative Development with Deduplication

Different robots working on the same content automatically share nodes.

```ruby
# Robot A (Architecture discussion)
htm_a = HTM.new(robot_name: "Architect Bot")
node_id = htm_a.remember(
  "We decided to use PostgreSQL with pgvector for HTM storage",
  tags: ["architecture", "database"]
)
# => node_id: 123 (new node created)

# Robot B learns the same fact independently
htm_b = HTM.new(robot_name: "Code Bot")
node_id = htm_b.remember(
  "We decided to use PostgreSQL with pgvector for HTM storage"
)
# => node_id: 123 (same node! Content hash matched)

# Both robots now linked to the same node
# Robot A: remember_count = 1
# Robot B: remember_count = 1

# Check shared ownership
rns = HTM::Models::RobotNode.where(node_id: 123)
rns.each { |rn| puts "Robot #{rn.robot_id}: #{rn.remember_count} times" }
# => Robot 1: 1 times
# => Robot 2: 1 times
```

### Use Case 3: Finding Shared Knowledge

Analyze what content is shared across robots:

```ruby
# Find nodes remembered by multiple robots
robot_count = Sequel.function(:count, Sequel.lit('DISTINCT robot_nodes.robot_id'))
shared_nodes = HTM::Models::Node
  .join(:robot_nodes, node_id: :id)
  .group(Sequel[:nodes][:id])
  .having(robot_count >= 2)
  .select_all(:nodes)
  .select_append(robot_count.as(:robot_count))

shared_nodes.each do |node|
  puts "Node #{node.id}: #{node[:robot_count]} robots"
  puts "  Content: #{node.content[0..80]}..."

  # Show which robots
  node.robot_nodes.each do |rn|
    puts "  - Robot #{rn.robot.name}: remembered #{rn.remember_count}x"
  end
end
```

## Robot Activity Tracking

HTM automatically tracks robot activity through:

### 1. Robot Registry Updates

Memory operations (`remember`, `recall`, `forget`, `restore`, file loading, ...) update the robot's `last_active` timestamp:

```ruby
def update_robot_activity(robot_id)
  robot = HTM::Models::Robot.first(id: robot_id)
  robot&.update(last_active: Time.now)
end
```

### 2. Attribution and History Links

HTM keeps no general operations log (the optional recall log, `recall_log.enabled`, off by default, records each `recall` with its robot). Attribution lives in `robot_nodes` (who remembered what, when and how often), and changes to memories are recorded in `node_links` with the `robot_id` that made them (see [Memory Timelines](../guides/timeline.md)).

### 3. Activity Queries

```sql
-- Active robots in last 24 hours
SELECT id, name, last_active
FROM robots
WHERE last_active > NOW() - INTERVAL '24 hours'
ORDER BY last_active DESC;

-- Most active robots by memory contributions
SELECT r.name, COUNT(rn.node_id) as memory_count
FROM robots r
JOIN robot_nodes rn ON rn.robot_id = r.id
WHERE rn.first_remembered_at > NOW() - INTERVAL '30 days'
  AND rn.deleted_at IS NULL
GROUP BY r.name
ORDER BY memory_count DESC;

-- Changes made by each robot (supersedes, merges, archives, ...)
SELECT r.name, nl.kind, COUNT(*) as changes
FROM node_links nl
JOIN robots r ON r.id = nl.robot_id
GROUP BY r.name, nl.kind
ORDER BY changes DESC;
```

## Privacy Considerations

The hive mind architecture has important privacy implications:

### Current Design: Single-User Assumption

HTM assumes a **single-user scenario** where all robots work for the same user:

- All robots see all memories
- No isolation between robots
- No access control or permissions
- Simple, performant, easy to use

!!! warning "Privacy Warning"
    In the current design, **all robots can access all memories**. This is intentional for single-user scenarios but unsuitable for multi-user or multi-tenant deployments without additional security layers.

### Future: Multi-Tenancy Support

For multi-user scenarios, consider these privacy enhancements:

#### 1. Row-Level Security (RLS)

PostgreSQL's RLS can enforce tenant isolation:

```sql
-- Enable RLS on nodes table
ALTER TABLE nodes ENABLE ROW LEVEL SECURITY;

-- Policy: Users can only see their own tenant's nodes
CREATE POLICY tenant_isolation ON nodes
  FOR ALL
  TO PUBLIC
  USING (tenant_id = current_setting('app.tenant_id')::TEXT);

-- Set tenant context per connection
SET app.tenant_id = 'user-123';
```

#### 2. Robot Visibility Levels

A possible schema extension (not part of HTM) adds visibility controls to nodes:

```sql
ALTER TABLE nodes ADD COLUMN visibility TEXT DEFAULT 'shared';
-- Values: 'private' (robot-only), 'shared' (all robots), 'team' (robot group)
```

#### 3. Robot Groups/Teams

`HTM::RobotGroup` already coordinates robots in a group, but only their working memory; long-term memory stays shared by all (see [Robot Groups](robot-groups.md)). Restricting long-term memory to a team would need a schema extension (not part of HTM) such as:

```sql
CREATE TABLE robot_teams (
  id BIGSERIAL PRIMARY KEY,
  name TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE robot_team_members (
  robot_id BIGINT REFERENCES robots(id),
  team_id BIGINT REFERENCES robot_teams(id),
  PRIMARY KEY (robot_id, team_id)
);

-- Query memories by team (attribution lives in robot_nodes)
SELECT DISTINCT n.*
FROM nodes n
JOIN robot_nodes rn ON rn.node_id = n.id
JOIN robot_team_members rtm ON rtm.robot_id = rn.robot_id
WHERE rtm.team_id = $1;
```

## Performance Characteristics

### Shared Long-Term Memory

| Aspect | Performance | Notes |
|--------|------------|-------|
| **Concurrent reads** | Excellent | PostgreSQL read scaling |
| **Concurrent writes** | Good | MVCC handles concurrent inserts |
| **Attribution queries** | Fast | Indexed on `robot_id` |
| **Cross-robot search** | Fast | Same as single-robot search |
| **Registry updates** | Minimal overhead | Simple UPDATE per operation |

### Per-Robot Working Memory

| Aspect | Performance | Notes |
|--------|------------|-------|
| **Memory isolation** | O(1) | No synchronization needed |
| **Process independence** | Excellent | No shared state |
| **Eviction** | O(n log n) | Per-robot, doesn't affect others |
| **Context assembly** | O(n log n) | Per-robot, fast |

### Scalability

#### Vertical Scaling

- **Database connections**: One process-wide pool (`database.pool_size`, default 10) shared by every HTM instance in the process
- **Robot count**: Limited by database connections across processes, not by the number of robots in a process
- **Memory size**: Working memory is bounded by its token budget (`working_memory_size`, default 128,000 tokens per robot)

#### Horizontal Scaling

- **Multi-process**: Each robot process is independent
- **Multi-host**: All hosts share PostgreSQL database
- **Read replicas**: Route reads to replicas, writes to primary
- **Sharding**: Partition by `robot_id` or `tenant_id` for massive scale

## Code Examples

### Example 1: Persistent Robot with Named Identity

```ruby
# Initialize with persistent name
htm = HTM.new(
  robot_name: "Code Helper",
  working_memory_size: 128_000
)

# Add memories (linked to this robot via robot_nodes)
htm.remember("Use PostgreSQL for ACID guarantees and pgvector support")

# Robot ID is stored in database, robot_name is human-readable
puts "Robot ID: #{htm.robot_id}"
puts "Robot name: #{htm.robot_name}"
```

### Example 2: Multi-Robot Collaboration with Deduplication

```ruby
# Robot A: Architecture discussion
robot_a = HTM.new(robot_name: "Architect")
node_id = robot_a.remember(
  "PostgreSQL chosen for ACID guarantees and pgvector support",
  tags: ["architecture:database", "decision"]
)

# Robot B: Implementation (different process, accesses same LTM)
robot_b = HTM.new(robot_name: "Coder")
decisions = robot_b.recall("PostgreSQL", timeframe: "today")
# => Finds Robot A's decision automatically

# If Robot B remembers the same content, it links to existing node
same_node_id = robot_b.remember(
  "PostgreSQL chosen for ACID guarantees and pgvector support"
)
# => same_node_id == node_id (deduplication!)

robot_b.remember(
  "Implemented Database class with connection pooling",
  tags: ["implementation:database", "code:ruby"]
)
```

### Example 3: Robot Activity Dashboard

```ruby
# Get all robots and their activity
stats = []

HTM::Models::Robot.order(Sequel.desc(:last_active)).each do |robot|
  # Count memories via robot_nodes (one row per robot and node)
  memory_count = robot.robot_nodes_dataset.count

  # Get remember statistics
  total_remembers = robot.robot_nodes_dataset.sum(:remember_count).to_i  # Total remembers

  stats << {
    name: robot.name,
    id: robot.id,
    last_active: robot.last_active,
    unique_memories: memory_count,
    total_remembers: total_remembers
  }
end

# Display dashboard
puts "=" * 60
puts "Robot Activity Dashboard"
puts "=" * 60
stats.each do |data|
  puts "#{data[:name]} (ID: #{data[:id]})"
  puts "  Last active: #{data[:last_active]}"
  puts "  Unique memories: #{data[:unique_memories]}"
  puts "  Total remembers: #{data[:total_remembers]}"
  puts
end
```

## Related Documentation

- [Architecture Index](../architecture/index.md) - System overview and component summary
- [Architecture Overview](../architecture/overview.md) - Detailed architecture and data flows
- [Two-Tier Memory System](two-tier-memory.md) - Working memory and long-term memory design
- [ADR-004: Multi-Robot Shared Memory (Hive Mind)](../architecture/adrs/004-hive-mind.md)
- [ADR-008: Robot Identification System](../architecture/adrs/008-robot-identification.md)
- [API Reference](../api/htm.md) - Complete API documentation
