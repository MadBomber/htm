# Search Strategies Deep Dive

HTM provides three search strategies for retrieving memories: vector search, full-text search, and tag-enhanced hybrid search. This guide explores each strategy in depth, when to use them, and how to optimize performance.

## Overview

| Strategy | Method | Strength | Best For |
|----------|--------|----------|----------|
| **Vector** | Semantic similarity via embeddings | Understanding meaning | Conceptual queries, related topics |
| **Full-text** | PostgreSQL text search + pg_trgm fuzzy matching | Exact keyword matching | Specific terms, proper nouns |
| **Hybrid** | Vector + fulltext + tag + entity rankings fused by RRF | Best overall accuracy | General purpose queries |

<svg viewBox="0 0 900 650" xmlns="http://www.w3.org/2000/svg" style="background: transparent;">
  <!-- Title -->
  <text x="450" y="30" text-anchor="middle" fill="#E0E0E0" font-size="18" font-weight="bold">HTM Search Strategy Comparison</text>

  <!-- Vector Search Strategy -->
  <rect x="30" y="70" width="260" height="250" fill="rgba(33, 150, 243, 0.2)" stroke="#2196F3" stroke-width="3" rx="5"/>
  <text x="160" y="100" text-anchor="middle" fill="#E0E0E0" font-size="16" font-weight="bold">Vector Search</text>
  <text x="160" y="125" text-anchor="middle" fill="#2196F3" font-size="13" font-weight="bold">Semantic Similarity</text>

  <text x="50" y="155" fill="#B0B0B0" font-size="12" font-weight="bold">How it works:</text>
  <text x="50" y="175" fill="#B0B0B0" font-size="11">• Generate query embedding</text>
  <text x="50" y="195" fill="#B0B0B0" font-size="11">• Find nearest neighbors</text>
  <text x="50" y="215" fill="#B0B0B0" font-size="11">• Rank by cosine similarity</text>

  <text x="50" y="245" fill="#4CAF50" font-size="12" font-weight="bold">Best for:</text>
  <text x="50" y="265" fill="#4CAF50" font-size="11">✓ Conceptual queries</text>
  <text x="50" y="285" fill="#4CAF50" font-size="11">✓ Related topics</text>
  <text x="50" y="305" fill="#4CAF50" font-size="11">✓ Understanding intent</text>

  <!-- Full-text Search Strategy -->
  <rect x="320" y="70" width="260" height="250" fill="rgba(76, 175, 80, 0.2)" stroke="#4CAF50" stroke-width="3" rx="5"/>
  <text x="450" y="100" text-anchor="middle" fill="#E0E0E0" font-size="16" font-weight="bold">Full-Text Search</text>
  <text x="450" y="125" text-anchor="middle" fill="#4CAF50" font-size="13" font-weight="bold">Keyword Matching</text>

  <text x="340" y="155" fill="#B0B0B0" font-size="12" font-weight="bold">How it works:</text>
  <text x="340" y="175" fill="#B0B0B0" font-size="11">• Tokenize query</text>
  <text x="340" y="195" fill="#B0B0B0" font-size="11">• Match tsvector, pg_trgm</text>
  <text x="340" y="215" fill="#B0B0B0" font-size="11">• Rank by ts_rank + trigram</text>

  <text x="340" y="245" fill="#2196F3" font-size="12" font-weight="bold">Best for:</text>
  <text x="340" y="265" fill="#2196F3" font-size="11">✓ Exact keywords</text>
  <text x="340" y="285" fill="#2196F3" font-size="11">✓ Proper nouns</text>
  <text x="340" y="305" fill="#2196F3" font-size="11">✓ Acronyms & commands</text>

  <!-- Hybrid Search Strategy -->
  <rect x="610" y="70" width="260" height="250" fill="rgba(156, 39, 176, 0.2)" stroke="#9C27B0" stroke-width="3" rx="5"/>
  <text x="740" y="100" text-anchor="middle" fill="#E0E0E0" font-size="16" font-weight="bold">Hybrid Search</text>
  <text x="740" y="125" text-anchor="middle" fill="#9C27B0" font-size="13" font-weight="bold">Best of Both Worlds</text>

  <text x="630" y="155" fill="#B0B0B0" font-size="12" font-weight="bold">How it works:</text>
  <text x="630" y="175" fill="#B0B0B0" font-size="11">• Run up to four searches</text>
  <text x="630" y="195" fill="#B0B0B0" font-size="11">• Apply RRF scoring</text>
  <text x="630" y="215" fill="#B0B0B0" font-size="11">• Merge & rank results</text>

  <text x="630" y="245" fill="#FFC107" font-size="12" font-weight="bold">Best for:</text>
  <text x="630" y="265" fill="#FFC107" font-size="11">✓ General queries</text>
  <text x="630" y="285" fill="#FFC107" font-size="11">✓ Production default</text>
  <text x="630" y="305" fill="#FFC107" font-size="11">✓ Mixed terminology</text>

  <!-- Example Query -->
  <text x="450" y="365" text-anchor="middle" fill="#E0E0E0" font-size="14" font-weight="bold">Example Query: "improve database performance"</text>

  <!-- Vector Results -->
  <rect x="30" y="390" width="260" height="230" fill="rgba(33, 150, 243, 0.1)" stroke="#2196F3" stroke-width="2" rx="3"/>
  <text x="160" y="415" text-anchor="middle" fill="#2196F3" font-size="13" font-weight="bold">Vector Results</text>
  <text x="50" y="440" fill="#B0B0B0" font-size="10">1. "Query optimization" (0.92)</text>
  <text x="50" y="460" fill="#B0B0B0" font-size="10">2. "Caching strategies" (0.87)</text>
  <text x="50" y="480" fill="#B0B0B0" font-size="10">3. "Index tuning" (0.85)</text>
  <text x="50" y="500" fill="#B0B0B0" font-size="10">4. "Connection pooling" (0.82)</text>
  <text x="160" y="530" text-anchor="middle" fill="#4CAF50" font-size="11" font-weight="bold">Finds conceptually</text>
  <text x="160" y="550" text-anchor="middle" fill="#4CAF50" font-size="11" font-weight="bold">related memories</text>
  <text x="160" y="570" text-anchor="middle" fill="#FF9800" font-size="10">(May miss exact terms)</text>
  <text x="160" y="600" text-anchor="middle" fill="#B0B0B0" font-size="10">Speed: ~80ms</text>

  <!-- Full-text Results -->
  <rect x="320" y="390" width="260" height="230" fill="rgba(76, 175, 80, 0.1)" stroke="#4CAF50" stroke-width="2" rx="3"/>
  <text x="450" y="415" text-anchor="middle" fill="#4CAF50" font-size="13" font-weight="bold">Full-Text Results</text>
  <text x="340" y="440" fill="#B0B0B0" font-size="10">1. "Database performance" (0.72)</text>
  <text x="340" y="460" fill="#B0B0B0" font-size="10">2. "Performance testing" (0.32)</text>
  <text x="340" y="480" fill="#B0B0B0" font-size="10">3. "Improve query speed" (0.20)</text>
  <text x="340" y="500" fill="#B0B0B0" font-size="10">(May miss related concepts)</text>
  <text x="450" y="530" text-anchor="middle" fill="#2196F3" font-size="11" font-weight="bold">Finds exact keyword</text>
  <text x="450" y="550" text-anchor="middle" fill="#2196F3" font-size="11" font-weight="bold">matches</text>
  <text x="450" y="570" text-anchor="middle" fill="#FF9800" font-size="10">(Needs right words)</text>
  <text x="450" y="600" text-anchor="middle" fill="#B0B0B0" font-size="10">Speed: ~30ms</text>

  <!-- Hybrid Results -->
  <rect x="610" y="390" width="260" height="230" fill="rgba(156, 39, 176, 0.1)" stroke="#9C27B0" stroke-width="2" rx="3"/>
  <text x="740" y="415" text-anchor="middle" fill="#9C27B0" font-size="13" font-weight="bold">Hybrid Results</text>
  <text x="630" y="440" fill="#B0B0B0" font-size="10">1. "Database performance"</text>
  <text x="630" y="460" fill="#B0B0B0" font-size="10">2. "Query optimization"</text>
  <text x="630" y="480" fill="#B0B0B0" font-size="10">3. "Improve query speed"</text>
  <text x="630" y="500" fill="#B0B0B0" font-size="10">4. "Caching strategies"</text>
  <text x="740" y="530" text-anchor="middle" fill="#FFC107" font-size="11" font-weight="bold">Balanced precision</text>
  <text x="740" y="550" text-anchor="middle" fill="#FFC107" font-size="11" font-weight="bold">& recall</text>
  <text x="740" y="570" text-anchor="middle" fill="#4CAF50" font-size="10">(Recommended!)</text>
  <text x="740" y="600" text-anchor="middle" fill="#B0B0B0" font-size="10">Speed: ~120ms</text>
</svg>

## Vector Search (Semantic)

Vector search finds memories based on semantic similarity using embeddings.

### How It Works

```
User Query: "database optimization techniques"
      ↓
   The model's query prefix, if it needs one ("search_query: " for nomic)
      ↓
   Embedding via RubyLLM (LM Studio, Gemini, etc.)
      ↓
  [0.234, -0.567, 0.123, ...]  ← Vector representation
      ↓
   PostgreSQL + pgvector
      ↓
  Find nearest neighbors by cosine distance (HNSW index on the sparsevec embedding column)
      ↓
  Results ranked by similarity score (1 - cosine distance)
```

Memories whose embedding has not been generated yet (the background job has not run, or failed) are not found by vector search.

Memories embedded with another model or document prefix are found, but ranked by meaningless distances. HTM logs a warning when it sees some; see [Task prefixes](configuration.md#task-prefixes).

### Basic Usage

```ruby
memories = htm.recall(
  "improving application performance",
  timeframe: "last month",
  strategy: :vector,
  limit: 10,
  raw: true  # Get full node data with scores
)

memories.each do |m|
  puts "#{m['content']}"
  puts "Similarity: #{m['similarity']}"  # 0.0 to 1.0
  puts
end
```

### Understanding Similarity Scores

Similarity scores indicate how related the memory is to your query:

```ruby
# High similarity (0.8-1.0): Very relevant
# - Query: "PostgreSQL optimization"
# - Result: "Optimizing PostgreSQL queries with indexes" (0.92)

# Medium similarity (0.6-0.8): Moderately relevant
# - Query: "database performance"
# - Result: "Caching strategies for web applications" (0.72)

# Low similarity (0.4-0.6): Loosely related
# - Query: "user authentication"
# - Result: "Session management best practices" (0.58)

# Very low similarity (<0.4): Probably not relevant
# - Query: "database backup"
# - Result: "Frontend styling with CSS" (0.23)
```

### When Vector Search Excels

**1. Conceptual Queries**

```ruby
# Query about concepts, not specific keywords
memories = htm.recall(
  "ways to speed up slow applications",
  timeframe: "last year",
  strategy: :vector
)

# Finds:
# - "Database query optimization" (0.89)
# - "Caching strategies" (0.87)
# - "Code profiling techniques" (0.85)
# - "Load balancing approaches" (0.82)
```

**2. Related Topics**

```ruby
# Find related concepts even without exact keywords
memories = htm.recall(
  "machine learning",
  strategy: :vector
)

# Finds:
# - "Neural network architecture" (no "ML" keyword!)
# - "Training data preparation"
# - "Model evaluation metrics"
# - "Predictive analytics"
```

**3. Understanding Intent**

```ruby
# Different phrasings of same intent
queries = [
  "how to make code faster",
  "performance optimization techniques",
  "speeding up application execution",
  "reducing runtime overhead"
]

queries.each do |q|
  results = htm.recall(q, strategy: :vector)
  # All queries return similar results!
end
```

**4. Multilingual Support**

```ruby
# If embeddings support multiple languages
memories = htm.recall(
  "base de données",  # French: database
  strategy: :vector
)

# Can find English memories about databases
# (depends on embedding model's training)
```

### Vector Search Limitations

**1. Specific Terms**

```ruby
# Bad for exact technical terms
memories = htm.recall(
  "JWT",  # Specific acronym
  strategy: :vector
)

# May miss exact "JWT" mentions
# Better to use full-text for acronyms
```

**2. Proper Nouns**

```ruby
# Not ideal for names
memories = htm.recall(
  "Alice Thompson",
  strategy: :vector
)

# May not prioritize exact name matches
# Use full-text or hybrid instead
```

### Optimizing Vector Search

**1. Adjust Similarity Threshold**

```ruby
def vector_search_with_threshold(topic, threshold: 0.7)
  results = htm.recall(
    topic,
    strategy: :vector,
    limit: 50,
    raw: true  # Get hash with similarity scores
  )

  # Filter by threshold
  results.select { |m| m['similarity'].to_f >= threshold }
end

high_quality = vector_search_with_threshold("database", threshold: 0.8)
```

**2. Use Descriptive Queries**

```ruby
# Vague: Returns less relevant results
htm.recall("API", strategy: :vector)

# Descriptive: Returns more relevant results
htm.recall("RESTful API design patterns and best practices", strategy: :vector)
```

**3. Query Expansion**

```ruby
def expanded_vector_search(base_query, related_terms)
  # Combine base query with related terms
  expanded = "#{base_query} #{related_terms.join(' ')}"

  htm.recall(
    expanded,
    strategy: :vector,
    limit: 20
  )
end

results = expanded_vector_search(
  "database",
  ["PostgreSQL", "SQL", "relational", "ACID"]
)
```

## Full-text Search (Keywords)

Full-text search uses PostgreSQL's powerful text search capabilities for exact keyword matching.

### How It Works

```
User Query: "PostgreSQL indexing"
      ↓
   plainto_tsquery('english', query)
      ↓
  Stemmed terms: 'postgresql' & 'index' (every term must match)
      ↓
   Match against to_tsvector('english', content)   ← GIN index
      ↓
  Keyword matches: rank = 1.0 + ts_rank
      +
  Fuzzy fallback (pg_trgm): similarity(content, query) >= 0.1,
  rank = similarity (always below keyword matches)
      ↓
  Results ordered by rank; match_type is 'tsvector' or 'trigram'
```

### Basic Usage

```ruby
memories = htm.recall(
  "PostgreSQL indexing",
  timeframe: "last month",
  strategy: :fulltext,
  limit: 10,
  raw: true  # Get hash with rank scores
)

memories.each do |m|
  puts "#{m['content']}"
  puts "Rank: #{m['rank']}"  # Higher = better match
  puts
end
```

### When Full-text Search Excels

**1. Exact Keywords**

```ruby
# Finding specific technical terms
memories = htm.recall(
  "JWT OAuth2 authentication",
  strategy: :fulltext
)

# Finds memories containing these exact terms
```

**2. Proper Nouns**

```ruby
# Finding people, places, products
memories = htm.recall(
  "Alice Thompson",
  strategy: :fulltext
)

# Exact name matches prioritized
```

**3. Acronyms**

```ruby
# Technical acronyms
memories = htm.recall(
  "REST API CRUD SQL",
  strategy: :fulltext
)

# Finds exact acronym matches
```

**4. Code and Commands**

```ruby
# Finding specific code or commands
memories = htm.recall(
  "pg_dump VACUUM",
  strategy: :fulltext
)

# Exact command matches
```

### Full-text Search Features

The query is plain text: HTM passes it to `plainto_tsquery`, which ignores punctuation and operators and requires every word. There is no OR, NOT or phrase syntax.

**1. Every Word Must Match**

```ruby
# A keyword match needs both "PostgreSQL" and "indexing"
memories = htm.recall(
  "PostgreSQL indexing",
  strategy: :fulltext
)
```

**2. Typo Tolerance**

```ruby
# Trigram similarity can still find "PostgreSQL" memories
# (similarity is measured against the whole content, so short memories match best)
memories = htm.recall(
  "Postgresq",
  strategy: :fulltext,
  raw: true
)
memories.map { |m| m['match_type'] }  # => ["trigram", ...]
```

**3. Stemming**

```ruby
# PostgreSQL automatically stems words
# "running" matches "run" and "runs" (but not "runner")

memories = htm.recall(
  "optimize",  # Matches "optimizing", "optimized", etc.
  strategy: :fulltext
)
```

### Full-text Search Limitations

**1. No Semantic Understanding**

```ruby
# Doesn't understand meaning
memories = htm.recall(
  "database",
  strategy: :fulltext
)

# Won't find "PostgreSQL" unless query includes it
# (PostgreSQL doesn't match "database" keyword)
```

**2. Keyword Dependency**

```ruby
# Must use exact keywords
memories = htm.recall(
  "speed up application",
  strategy: :fulltext
)

# Won't find "performance optimization"
# (different keywords, same concept)
```

### Optimizing Full-text Search

**1. Use Few, Distinctive Keywords**

```ruby
# Every word must appear for a keyword match, so extra synonyms narrow the results
memories = htm.recall("PostgreSQL replication", strategy: :fulltext)

# For synonyms, run one search per term (or use :vector / :hybrid)
%w[PostgreSQL Postgres].flat_map { |term| htm.recall(term, strategy: :fulltext, raw: true) }
                       .uniq { |m| m['id'] }
```

**2. Wildcard Searches**

```ruby
# Prefix matching needs direct SQL (HTM.db is the Sequel connection)
rows = HTM.db.fetch(<<~SQL, 'postgres:*').all  # Matches postgresql, postgres, etc.
  SELECT id, content
  FROM nodes
  WHERE deleted_at IS NULL
    AND to_tsvector('english', content) @@ to_tsquery('english', ?)
SQL
```

## Hybrid Search (Tag-Enhanced)

Hybrid search combines full-text, vector, and tag matching for optimal results. This is the recommended strategy for most use cases.

### How It Works

```
User Query: "PostgreSQL performance tuning"
      ↓
  Step 1: Prepare the query
  - Embed the query (embedding provider)
  - Extract hierarchical tags from it (tag LLM), e.g. "database:postgresql",
    and look up the stored tags that match them
      ↓
  Step 2: Up to five searches over all memories (one SQL query)
  - Full-text: tsvector + pg_trgm matches, ranked by text_rank
  - Tags: nodes carrying a matching tag, ranked by how many match
  - Vector: nearest neighbours of the query embedding, ranked by similarity
  - Entities: nodes mentioning an entity the query names, ranked by the
    summed rarity of the ones they mention
  - Relationships (off by default): nodes one edge away from the best vector
    matches, ranked by the summed weight of the edges
  Each keeps its top candidate_limit × 3 rows
      ↓
  Step 3: Reciprocal Rank Fusion
  - rrf_score = Σ 1 / (60 + rank) over the searches that found the node
  - A node found by several searches outranks one found by a single search
      ↓
  Fused results (ordered by rrf_score; equal scores newest first), then reranked
```

Without a usable query embedding the vector search is skipped, and without query tags the tag search is skipped; full-text runs unless `search.disabled_sources` names it.

The entity search takes part only when the query text names a known [entity](entities.md) by its name or an alias ("What did Alice Chen do at Globex"). The names are matched against the entity tables with no LLM call. Each named entity weighs `ln(1 + active nodes / nodes mentioning it)`, so an entity few nodes mention counts for more than one most nodes mention; a node is ranked by the sum over the named entities it mentions, and nodes with the same sum share a rank. `entity.rarity_weighting: false` ranks by the number of named entities mentioned instead. Raw rows carry `entity_rank` and `entity_matches`, and `sources` lists `entities` for a node this search found. See [Named Entities](entities.md#hybrid-ranking).

#### Reranking

Fusion orders memories by how well they match. The rerank stage then settles near-ties among the best `rerank.candidates` (50), before the limit is applied. It is on by default; `recall(topic, strategy: :hybrid, rerank: false)` or `rerank.enabled: false` keeps the fused order. It applies to `:hybrid` only: `:vector` and `:fulltext` rank on one score that means something by itself, and `with_relevance: true` has weights of its own. `rerank: true` with those raises `HTM::ValidationError`.

1. **Relevance.** Each RRF score is divided by the best one's, so the best is 1.0 and the ratios between scores are kept. With `config.reranker` set, relevance is the score that callable gives instead.
2. **One bounded adjustment.** Recency, how often the memory was stated and its confidence are each put on a scale from -1 to 1 and averaged by weight. The factor is `(1 + max_adjustment) ** (average / 2)`. An unrated memory counts as confidence 1.0. Ages are measured from `now:` when it is given, else from `as_of:`, else from the current time.
3. **Collapse.** A proposition and the memory it was extracted from say the same thing. When both are candidates only the better-ranked one is returned; raw rows list the other under `collapsed` (`id`, `content`).
4. **Diversity**, off by default. Results are chosen one at a time, and a candidate's score is multiplied by `1 - diversity × similarity` to the closest result already chosen (maximal marginal relevance). Similarities come from the stored embeddings, in one query.

**What it guarantees.** With R = `1 + max_adjustment` (1.1) and d = `diversity`:

- A memory whose relevance is **more than R times** another's is never overtaken by the adjustments, whatever its age, restatements and confidence. The bound is on the three together, so they cannot add up beyond it.
- Diversity reorders by design, so it can go further, but never beyond its own bound: with both, a memory more than **R / (1 − d)** times as relevant is never overtaken. That is 2.2 times at d = 0.5; at d = 1 there is no bound.
- Collapsing removes a row, and only one whose proposition or source is ranked above it.

For scale: a memory ranked 1st by two searches is twice as relevant as one ranked 1st by a single search, which R = 1.1 never reverses. Among memories found by the same one search, R = 1.1 covers about six neighboring ranks at the top.

**A model that scores the candidates.** `config.reranker` takes `(query, texts)` and returns one number from 0 to 1 for each text, such as a cross-encoder's score after a sigmoid. Each text starts with the memory's date (`2025-03-04: Alice moved to Lisbon`). If it raises, or returns anything else, HTM logs a warning and uses the RRF relevance.

```ruby
HTM.configure do |config|
  config.reranker = ->(query, texts) { MyCrossEncoder.scores(query, texts) }
end
```

Raw rows carry `rerank_relevance`, `rerank_factor` and `rerank_score` (after the diversity penalty), and `explain: true` lists the stage under `adjustments`.

#### The relationship walk

A memory can hold the answer without matching the question: "Certificates are now renewed by a cron job on the ops host" says nothing of the checkout outage an expired certificate caused. HTM stores a weighted edge between memories with similar embeddings or shared entities (`node_relationships`). With `relationships.recall_enabled: true` hybrid search follows them:

1. **Seeds:** the best vector matches, at most `seed_limit` (5), with a similarity of at least `seed_min_similarity` (0.6). No second vector search is made, and without a query embedding the walk is skipped.
2. **One hop:** from each seed, the heaviest edges in either direction, to at most `max_neighbors_per_seed` (5) memories. Forgotten memories, and those the recall's timeframe, metadata or other filters leave out, are not reached and take no place.
3. **Rank:** by the sum of the edge weights that reach a memory, so one tied to several seeds comes above one tied to one. Equal sums share a rank.

A memory found only by the walk gets one RRF term; one that another search found too is boosted. Raw rows carry `relationship_rank` and `relationship_weight`, `sources` lists `relationships`, and `explain: true` shows both.

!!! warning "Off by default: measure it on your own memories"
    The walk counts as much as any other search in the fusion, so edges that say little push good matches down. On the [benchmark](../development/benchmark.md#the-relationship-walk) recall@10 fell from 0.70 to 0.59 with the default settings. Those conversations have two entities, their speakers, so nearly every pair of turns has an entity edge of weight 1.0. Memories with many distinct entities may do better; that has not been measured.

### Basic Usage

```ruby
memories = htm.recall(
  "PostgreSQL performance optimization",
  timeframe: "last month",
  strategy: :hybrid,
  limit: 10,
  raw: true  # Get full node data with scores
)

# Results carry each search's score and rank, and the fused score
memories.each do |m|
  puts "#{m['content']}"
  puts "RRF score: #{m['rrf_score']}"        # Fused score (higher is better)
  puts "Found by: #{m['sources'].join(', ')}" # vector, fulltext, tags, entities, relationships
  puts "Similarity: #{m['similarity']}"      # Vector similarity (0.0 if not found by vector)
  puts "Text rank: #{m['text_rank']}"        # Full-text score (0.0 if not found by full-text)
  puts "Matched tags: #{m['matched_tags'].join(', ')}"
  puts
end
```

Each row also has `vector_rank`, `fulltext_rank` and `tag_rank` (nil for a search that did not find it) and `tag_depth_score` (0 to 1, how deeply its matched tags agree with the query's tags).

### Tag Matching

The hybrid search automatically:

1. **Extracts tags from the query** with the configured tag LLM, using the most popular stored tags as context
2. **Matches them to stored tags**: exactly, by a parent path, or by one of their levels
3. **Searches the nodes carrying those tags** as one of the ranked lists fused by RRF

```ruby
# Check which stored tags match a query (calls the tag LLM)
matching_tags = htm.long_term_memory.find_query_matching_tags("PostgreSQL database")
# => ["database:postgresql", "database:postgresql:extensions", "database:sql"]

# Nodes carrying these tags form the tag ranking in hybrid search
```

### When Hybrid Search Excels

**1. General Purpose Queries**

```ruby
# Best for most use cases
memories = htm.recall(
  "how to improve database query speed",
  timeframe: "last year",
  strategy: :hybrid,
  raw: true
)

# Combines:
# - Keyword matches (database, query, speed)
# - Semantic understanding (optimization, performance)
# - Tag matches (nodes tagged with the query's database tags)
```

**2. Mixed Terminology**

```ruby
# Query with both specific and general terms
memories = htm.recall(
  "JWT token authentication security best practices",
  timeframe: "last year",
  strategy: :hybrid,
  raw: true
)

# Finds:
# - Exact "JWT" mentions (full-text)
# - Related security concepts (vector)
# - Nodes tagged with the query's tags, e.g. "security:authentication:jwt" (tag search)
```

**3. Production Applications**

```ruby
# Recommended default for production
class ProductionSearch
  def initialize(htm)
    @htm = htm
  end

  def search(query, timeframe: "in the last 90 days")
    @htm.recall(
      query,
      timeframe: timeframe,
      strategy: :hybrid,  # Best all-around
      limit: 20,
      raw: true
    )
  end
end
```

### Hybrid Search Parameters

**Candidate Limit**

Each search (full-text, tags, vector and entities) runs over all memories and keeps its
top `candidate_limit × 3` results before they are fused. No search filters
another, so a memory that is semantically close to the query but shares no
keyword or tag with it is still found.

```ruby
# In LongTermMemory#search_hybrid:
# candidate_limit: 100 (default)

# Direct access with more candidates per search
results = htm.long_term_memory.search_hybrid(
  query: "database optimization",
  limit: 10,
  embedding_service: HTM,  # anything that responds to embed(text); embed_query(text) is used when it has it
  candidate_limit: 200,    # More candidates per search
  filters: HTM::SearchFilters.build(timeframe: (Time.now - 365*24*3600)..Time.now)
)
```

**Sources**

`recall(sources:)` chooses the searches to fuse for one call, in place of what
`search.disabled_sources` leaves. Leaving out `:tags` saves the tag model's
reading of the query, and leaving out `:vector` saves its embedding.

```ruby
htm.recall("database optimization", strategy: :hybrid, sources: [:fulltext, :vector, :entities])
```

### Optimizing Hybrid Search

**1. Balance Keywords and Concepts**

```ruby
# Good: Mix of specific keywords and concepts
htm.recall(
  "PostgreSQL query optimization indexing performance",
  strategy: :hybrid
)

# Suboptimal: Only keywords
htm.recall("PostgreSQL SQL", strategy: :hybrid)

# Suboptimal: Only concepts
htm.recall("making things faster", strategy: :hybrid)
```

**2. Use Appropriate Timeframes**

```ruby
# Narrow timeframe: Faster, more recent results
htm.recall(
  "recent errors",
  timeframe: "last week",
  strategy: :hybrid
)

# Wide timeframe: Comprehensive, slower
htm.recall(
  "architecture decisions",
  timeframe: "last year",
  strategy: :hybrid
)
```

**3. Check Tag Coverage**

```ruby
# See which tags exist for better query formulation
popular = htm.long_term_memory.popular_tags(limit: 20)
popular.each do |tag|
  puts "#{tag[:name]}: #{tag[:usage_count]} nodes"
end
```

## Strategy Comparison

### Performance Benchmarks

Approximate performance on 10,000 nodes:

```ruby
require 'benchmark'

Benchmark.bm(15) do |x|
  x.report("Vector:") do
    htm.recall("database", timeframe: "last month", strategy: :vector)
  end

  x.report("Full-text:") do
    htm.recall("database", timeframe: "last month", strategy: :fulltext)
  end

  x.report("Hybrid:") do
    htm.recall("database", timeframe: "last month", strategy: :hybrid)
  end
end

# Typical results (vary by query and data):
#                       user     system      total        real
# Vector:           0.150000   0.020000   0.170000 (  0.210000)
# Full-text:        0.080000   0.010000   0.090000 (  0.110000)
# Hybrid:           0.180000   0.025000   0.205000 (  0.250000)
```

### Accuracy Comparison

```ruby
# Test query: "improving application speed"

# Vector results (semantic understanding):
# 1. "Performance optimization techniques" (0.91)
# 2. "Code profiling for bottlenecks" (0.88)
# 3. "Caching strategies" (0.85)
# 4. "Database query optimization" (0.82)

# Full-text results (no memory has every word, so these are trigram matches):
# 1. "Application deployment speed" (0.46) - Has "application" & "speed"
# 2. "Improving code quality" (0.24) - Has "improving"
# (May miss relevant results without exact keywords)

# Hybrid results (best of both, ordered by rrf_score):
# 1. "Performance optimization techniques"
# 2. "Application caching strategies"
# 3. "Code profiling for bottlenecks"
# 4. "Database query optimization"
```

## Strategy Selection Guide

### Decision Tree

```
Start
  ↓
Do you need exact keyword matches?
  YES → Do you also need semantic understanding?
          YES → Use HYBRID
          NO  → Use FULL-TEXT
  NO  → Do you need conceptual/semantic search?
          YES → Use VECTOR
          NO  → Use HYBRID (default)
```

### Use Case Matrix

| Use Case | Recommended Strategy | Why |
|----------|---------------------|-----|
| General search | Hybrid | Best overall |
| Finding specific terms | Full-text | Exact matches |
| Conceptual queries | Vector | Understanding |
| Proper nouns/names | Full-text or Hybrid | Exact matching |
| Technical acronyms | Full-text | Keyword precision |
| Related topics | Vector | Semantic similarity |
| Production default | Hybrid | Balanced performance |
| Code/command search | Full-text | Exact syntax |
| Research queries | Vector | Conceptual understanding |

### Code Examples

```ruby
class SmartSearch
  def initialize(htm)
    @htm = htm
  end

  def search(query, timeframe: "last month")
    # Automatically choose strategy based on query
    strategy = detect_strategy(query)

    @htm.recall(
      query,
      timeframe: timeframe,
      strategy: strategy,
      limit: 20
    )
  end

  private

  def detect_strategy(query)
    # Check for proper nouns (capital words)
    has_proper_nouns = query.match?(/\b[A-Z][a-z]+\b/)

    # Check for acronyms (all caps words)
    has_acronyms = query.match?(/\b[A-Z]{2,}\b/)

    # Check for specific technical terms
    has_technical_terms = query.match?(/\b(JWT|OAuth|SQL|API|REST)\b/)

    if has_acronyms || has_technical_terms
      :fulltext  # Use full-text for exact matches
    elsif has_proper_nouns
      :hybrid    # Mix of exact and semantic
    else
      :vector    # Conceptual search
    end
  end
end

# Usage
search = SmartSearch.new(htm)
search.search("JWT authentication")    # → Uses :fulltext
search.search("Alice Thompson said")   # → Uses :hybrid
search.search("performance issues")    # → Uses :vector
```

## Advanced Techniques

### 1. Multi-Strategy Search

```ruby
def comprehensive_search(query, timeframe: "last month")
  # Run all three strategies with raw: true for hash access
  vector_results = htm.recall(
    query,
    timeframe: timeframe,
    strategy: :vector,
    limit: 10,
    raw: true
  )

  fulltext_results = htm.recall(
    query,
    timeframe: timeframe,
    strategy: :fulltext,
    limit: 10,
    raw: true
  )

  hybrid_results = htm.recall(
    query,
    timeframe: timeframe,
    strategy: :hybrid,
    limit: 10,
    raw: true
  )

  # Combine and deduplicate
  all_results = (vector_results + fulltext_results + hybrid_results)
    .uniq { |m| m['id'] }

  # Sort by best score
  all_results.sort_by do |m|
    -(m['similarity']&.to_f || m['rank']&.to_f || 0)
  end.first(15)
end
```

### 2. Fallback Strategy

```ruby
def search_with_fallback(query, timeframe: "last month")
  # Try hybrid first
  results = htm.recall(
    query,
    timeframe: timeframe,
    strategy: :hybrid,
    limit: 10
  )

  # If no results, try vector (more flexible)
  if results.empty?
    warn "No hybrid results, trying vector search..."
    results = htm.recall(
      query,
      timeframe: timeframe,
      strategy: :vector,
      limit: 10
    )
  end

  # If still no results, try full-text
  if results.empty?
    warn "No vector results, trying full-text search..."
    results = htm.recall(
      query,
      timeframe: timeframe,
      strategy: :fulltext,
      limit: 10
    )
  end

  results
end
```

### 3. Match Scoring

```ruby
def search_with_match_percent(query)
  results = htm.recall(
    query,
    strategy: :hybrid,
    limit: 20,
    raw: true  # Need hash access for scoring
  )

  # Add a 0-100 match percentage from the vector similarity
  # (raw rows already use 'confidence' for the memory's epistemic confidence)
  results.map do |m|
    m.merge('match_percent' => (m['similarity'].to_f * 100).round(2))
  end.sort_by { |m| -m['match_percent'] }
end
```

To filter on how certain a memory is rather than how well it matches, pass `min_confidence:` or `status:` to `recall`; see [Epistemic Status](epistemic-status.md).

### 4. Seeing What Each Search Contributed

`recall(..., explain: true)` adds an `explain` hash to every result: its rank and raw score in each search that found it, each search's share of the RRF score, and the fused score. Use it to judge a weight, a threshold or a new search source by what each source contributed, not by guessing from the final order. See [Explaining Results](recalling-memories.md#explaining-results).

```ruby
htm.recall("pgvector index limits", strategy: :hybrid, explain: true).each do |m|
  puts "#{m['id']}: #{m['explain']['searches'].transform_values { |search| search['rank'] }}"
end
# 1905: {"fulltext"=>1, "vector"=>10}
# 1904: {"vector"=>45}
```

## Troubleshooting

### No Results with Vector Search

```ruby
# If vector search returns nothing:
# 1. Check your LLM provider is accessible (LM Studio server running, API key set, etc.)
# 2. Try broader query
# 3. Widen timeframe
# 4. Fall back to full-text

if vector_results.empty?
  # Try full-text as fallback
  htm.recall(query, strategy: :fulltext)
end
```

### Poor Quality Results

```ruby
# Filter by quality threshold
def quality_search(query, min_similarity: 0.7)
  results = htm.recall(
    query,
    strategy: :hybrid,
    limit: 50,
    raw: true
  )

  results.select { |m| m['similarity'].to_f >= min_similarity }
end
```

## Complete Example

```ruby
require 'htm'

htm = HTM.new(robot_name: "Search Demo")

# Add test data
htm.remember("PostgreSQL indexing tutorial", tags: ["code:sql"], metadata: { category: "code" })
htm.remember("Performance optimization guide", tags: ["performance"], metadata: { category: "fact" })
htm.remember("Caching strategies for speed", tags: ["caching"], metadata: { category: "decision" })

# Compare strategies
query = "how to make database faster"

puts "=== Vector Search (Semantic) ==="
vector = htm.recall(query, strategy: :vector, raw: true)
vector.each { |m| puts "- #{m['content']} (#{m['similarity']})" }

puts "\n=== Full-text Search (Keywords) ==="
fulltext = htm.recall(query, strategy: :fulltext, raw: true)
fulltext.each { |m| puts "- #{m['content']} (#{m['rank']})" }

puts "\n=== Hybrid Search (Combined) ==="
hybrid = htm.recall(query, strategy: :hybrid, raw: true)
hybrid.each { |m| puts "- #{m['content']} (#{m['rrf_score']}, found by #{m['sources'].join('+')})" }
```

## Next Steps

- [**Recalling Memories**](recalling-memories.md) - Learn more about recall API
- [**Context Assembly**](context-assembly.md) - Use search results with LLMs
- [**Long-term Memory**](long-term-memory.md) - Understand the storage layer
