# Named Entities

Embeddings say what a memory is similar to, full-text search says which words it contains, and tags say what topic it is about. None of them says **who and what** a memory is about. Named entity recognition (NER) does: HTM finds the people, organizations, places, products and events a memory names, decides which mentions are the same real-world thing, and keeps one record per thing. "What do we know about Alice Chen?" then has an exact answer, whether a memory wrote "Alice Chen", "Dr. Chen" or "A. Chen".

![Named entities: extraction, resolution, storage, retrieval and upkeep](../assets/images/htm-entity-flow.svg)

## How entities are stored

| Table | Holds |
|-------|-------|
| `entities` | One row per real-world thing: its canonical `name`, its `entity_type`, an optional `description` and `metadata` |
| `entity_aliases` | Other spellings of an entity ("Dr. Chen" for "Alice Chen") |
| `node_entities` | Mentions: which node names which entity, as which text (`surface_text`), at which character offsets, with what `confidence` |

Nothing is counted or dated in these tables. How often and when an entity was mentioned is read from its mentions on **active** nodes, so a forgotten node drops out of every entity answer and comes back on `restore`.

See the [schema reference](../development/schema.md#named-entities) for columns and indexes.

## Turning extraction on

Extraction is **off by default**. It costs one more LLM call for every new memory.

```ruby
HTM.configure do |config|
  config.entity.enabled = true
  # config.entity.provider = :lms                # defaults to tag.provider
  # config.entity.model    = "openai/gpt-oss-20b" # defaults to tag.model
end
```

```bash
export HTM_ENTITY__ENABLED=true
```

```yaml
entity:
  enabled: true
```

The model has to return JSON. No tool calls are needed for extraction. All settings are listed under [Configuration](#configuration).

Everything else in this guide works with extraction off: you can link entities yourself with `remember(entities:)` and `add_entity`, and the filters, timelines and reports read whatever mentions exist.

## Entity types

The default types are `person`, `organization`, `location`, `product` and `event`. They come from the `general` [domain profile](domains.md); a profile for your own field brings its types with descriptions the extractor is shown. Dates and times are not entities; [event time](event-time.md) handles those. Money, quantities and percentages are not extracted either.

Add single types without a profile with `custom_types`:

```ruby
HTM.configure { |config| config.entity.custom_types = %w[project repository] }
HTM.config.entity_types
# => ["person", "organization", "location", "product", "event", "project", "repository"]
```

```bash
export HTM_ENTITY__CUSTOM_TYPES="project, repository"
```

Types are normalized to lowercase with underscores (`"Code-Repo"` becomes `code_repo`). A type is checked against the configuration when a mention is written. The tables do not restrict it, so removing a custom type later leaves the entities stored under it in place.

## How extraction works

When `entity.enabled` is true, `remember` enqueues `HTM::Jobs::GenerateEntitiesJob` next to the embedding, tag and proposition jobs. File chunks and memories remembered with `status: :extracted` get the job too, so loaded files are covered. Only the nodes the proposition job stores are left out: they [inherit](#propositions). The job:

1. Calls `HTM::EntityService.extract` once for the node. The prompt lists the configured types and the newest known entity names of each type (`entity.context_limit`, default 20 per type; only entities that active memories mention), so the model reuses a known canonical name instead of inventing a new spelling.
2. Validates what comes back. A mention is dropped when its type is not configured, its name is empty, has no letter or digit, or is longer than `entity.max_name_length`, or its confidence is below `entity.min_confidence`. A mention whose text or canonical name is a pronoun or a bare generic reference ("she", "the company", "our team") is dropped too; a further word makes it a name ("The Company Store"). A mention with no confidence is kept. Duplicates within the node are removed.
3. Finds where each mention is written in the content. Character offsets are computed in Ruby, never taken from the model, and refer to the stored content. An extracted mention whose text is not in the content is dropped, so every extracted mention has offsets. (A hand-linked mention is kept without them.)
4. Resolves each mention to an entity and writes the `node_entities` row.
5. Passes the mentions down to the node's propositions, and enqueues `GenerateRelationshipsJob` when the node gained mentions.

A node the job has examined is stamped with the time in `metadata.enrichment.entities`, whether or not it named an entity. The stamp shows wherever a node's metadata is shown, like the robot teams' `robot_review`. It is how `htm enrich process_entities` knows which memories are left to do.

Names are compared in Unicode NFC, with runs of whitespace (no-break spaces included) read as one space. A name in a script written without spaces between words (Han, Hiragana, Katakana, Thai, Lao, Khmer, Myanmar) is found inside running text. Lookups by name lower-case both sides in PostgreSQL, so "İstanbul" finds itself.

A failure is logged and leaves the node without mentions and without the stamp. It never fails `remember`, and the `:sidekiq` and `:active_job` backends [retry it](adding-memories.md#when-a-job-fails) when it is temporary. A second run of the job for a stamped node asks nothing; `htm entities rebuild` does. `HTM::EntityService` is guarded by a circuit breaker like the other LLM services.

To see what the extractor finds without storing anything:

```ruby
HTM.extract_entities("Dr. Chen visited Globex")
# => [{ text: "Dr. Chen", type: "person", canonical_name: "Alice Chen", confidence: 0.9, start_offset: 0, end_offset: 8 },
#     { text: "Globex", type: "organization", canonical_name: "Globex", confidence: nil, start_offset: 17, end_offset: 23 }]
```

While extraction is enabled, the tag prompt gains one line (`entity.tag_prompt_note`) asking for no tags that name people, organizations or places, so tags and entities do not duplicate each other.

## How names are resolved

Each mention has the text as written (`text`) and the full name the extractor gave it (`canonical_name`). `HTM::EntityResolver` turns that into one entity. The first step that matches wins, and case is ignored throughout. Names are compared as `HTM::EntityText.normalize_name` stores them: Unicode NFC, whitespace collapsed, and every character written for a hyphen (non-breaking hyphen, en dash, minus sign and the like) stored as `-`, so "scRNA-seq" written with a non-breaking hyphen is the same name. A `-` in a name also matches any of those characters when its place in the text is located.

1. **Exact name**: an entity of the same type with that name.
2. **Merged name or alias**: the name of an entity that was merged into another, or a recorded alias. Both lead to the canonical entity.
3. **Authority** (only when a [domain profile](domains.md) lists one for the type): the entity with the identifier or the approved name that a published authority gives the name. See [Entity authorities](#entity-authorities).
4. **Fuzzy** (`resolution: fuzzy` or `auto`): entities of the same type whose name or alias has pg_trgm similarity of at least `entity.fuzzy_threshold` (default 0.8). It is used only when exactly one entity qualifies.
5. **Disambiguation** (`resolution: auto` only): when several entities qualify, the disambiguator (an LLM by default) is shown the mention, the node's content and the candidates. If it names one of them, that entity is used.
6. **New entity**: in every other case, including "not sure", an error, or an open circuit.

| `entity.resolution` | Steps used |
|---------------------|------------|
| `exact` (default) | 1, 2, 3, 6 |
| `fuzzy` | 1, 2, 3, 4, 6 |
| `auto` | 1, 2, 3, 4, 5, 6 |

An ambiguous name is never merged silently. It becomes a new entity, and the [`entity_curator` team](#robot-teams) can merge it later.

The default is `exact` because a fuzzy pick is written into the mention and cannot be told apart afterwards, while a merge can be undone.

When a mention resolves to an entity under a different spelling, the spelling is recorded as an alias. That is how "Dr. Chen" starts answering for "Alice Chen": the extractor returned `canonical_name: "Alice Chen"` for the text "Dr. Chen".

### Entity authorities

Spelling cannot tell that `HMG14` and `HMGN1` are one gene, or that `GATA1` and `GATA2` are two. Fields with this problem publish authority files: one record per real thing, with an identifier, an approved name and synonyms. HTM can ask one:

```ruby
HTM::DomainImport.run(:tsv, "hgnc_complete_set.txt", as: :authority, name: "hgnc",
                      id: "hgnc_id", label: "symbol", synonyms: %w[alias_symbol prev_symbol], type: "gene")
```

```yaml
# config/domains/genetics.yml
entity_types:
  - name: gene
  - name: disease
authorities:
  - hgnc
  - name: mesh
    case_sensitive: false
```

With that profile active, a mention of `HMG14` becomes the entity `HMGN1` with the identifier `HGNC:4984`, and so does a mention of `HMGN1`.

- **Only for the profile's types.** An authority is asked about the entity types of the profiles that list it, and only its records of the mention's type count.
- **Case counts by default**, because `CAT` is a gene and a cat is not. Set `case_sensitive: false` for an authority whose names are ordinary words; punctuation is then ignored too.
- **An approved name comes before a synonym.** A name that several records share, as approved name or as synonym, is ambiguous: the mention gets an entity of its own, as any ambiguous name does.
- **Similar names are not looked at** for a mention an authority knows, whatever `entity.resolution` says.
- **Several authorities** may know the mention. The entity takes its name from the first in the profile's list, and an identifier from each.
- An entity that existed before the authority was loaded gets its identifier the next time it is mentioned under a name the authority knows.
- The record's synonyms become aliases, except those another record of the authority has too.

Files that name their own entities, or that an annotation service knows, are described in [Document Annotations](annotations.md).

An identifier works wherever a name does:

```ruby
htm.entity("HGNC:4984")
htm.recall("what does it bind", entity: "HGNC:4984")
HTM::Models::EntityIdentifier.by_entity([id])   # => { 201 => { "hgnc" => ["HGNC:4984"] } }
```

`HTM::Authority.stored` lists the loaded authorities and `HTM::Authority.remove(name)` deletes one; entities keep what they learned. The files and formats are described in [Published Standards](standards.md).

The [`entity_curator` team](#robot-teams) merges two entities with the same identifier without asking an LLM, and never considers two entities to which one authority gives different identifiers.

## Aliases and merges

```ruby
htm.alias_entity("Alice Chen", "Dr. Chen")       # idempotent
htm.merge_entities("A. Chen", into: "Alice Chen")
htm.unmerge_entity("A. Chen")                    # undo
```

A merge only sets `merged_into_id` on the merged entity. Its row, its aliases and its mentions stay as they were. From then on its name and aliases resolve to the target, and every answer about the target covers the mentions of everything merged into it (its **family**).

`unmerge_entity` clears the column and is a full undo. While "A. Chen" is merged into "Alice Chen", a mention written under the name "A. Chen" or one of its aliases is stored on the "A. Chen" row, and so is a spelling learned for it during extraction. After the unmerge "A. Chen" has everything that is its own, including what arrived during the merge. Two things stay with the target: a mention matched by fuzzy resolution, which is written against the canonical entity, and an alias added with `alias_entity`, which always records on the canonical entity.

- Merging an entity into itself, or into something already merged into it, raises `HTM::EntityError`.
- Entities of different types are never merged: `merge_entities` raises `HTM::EntityError` ("entities of different types are different things").
- `unmerge_entity` takes the merged entity's own name or id. It raises `HTM::EntityError` when another entity has taken that name and type in the meantime.
- `alias_entity` raises `HTM::EntityError` when the alias is another entity's name. Merge the two instead.
- A merge rewrites no [profile](profiles.md) entry either: the target's profile lists its own entries first, then those of the entities merged into it, and `unmerge_entity` gives them back. Entries past `profile.max_entries` are marked `:over_limit` and left out of contexts.

## Propositions

A [proposition](propositions.md) gets no extraction call. It inherits from the memory it was derived from: each of the source's entities is linked to the proposition when the proposition's text names it, by canonical name, alias or the text the source used (whole words, any case). The inherited mention has the source's entity, the highest confidence the source gave it, and offsets in the proposition.

Inheritance runs after the entity job links a source and after every proposition job, whether or not extraction is enabled. Entities you linked by hand reach the propositions too.

## Naming an entity

Every method, filter and option that takes an entity accepts a **reference**:

- its name or one of its aliases (case ignored),
- its id (an Integer, or digits in a String when no entity has that name), or
- an `HTM::Models::Entity`.

A reference always resolves to the canonical entity, and the answer covers its family.

A name can belong to entities of several types ("Mercury" the product and "Mercury" the location). The API methods then raise `HTM::EntityError` and ask for an id. `htm.entity`, `htm.remove_entity` and `htm.delete_entity` take `type:` to pick one:

```ruby
htm.entity("Mercury", type: :product)[:id]
```

An unknown reference raises `HTM::NotFoundError` from the API methods. In a recall filter it matches nothing.

## Recalling by entity

`recall` takes four entity filters:

```ruby
htm.recall("travel plans", entity: "Alice Chen")
htm.recall("contracts", entities: ["Globex", "Acme Corp"])                     # mentions either
htm.recall("contracts", entities: ["Globex", "Acme Corp"], entity_match: :all) # mentions both
htm.recall("offsite", entity_type: :location)                                  # mentions any location
htm.recall("where does Alice live", entity: "Alice Chen", as_of: "2024-12-31")
```

| Option | Value | Keeps |
|--------|-------|-------|
| `entity` | one reference | Memories that mention it |
| `entities` | a list of references | Combined with `entity` when both are given |
| `entity_match` | `:any` (default) or `:all` | Memories mentioning any of the entities, or every one |
| `entity_type` | a type, a list, or a comma-separated String | Memories mentioning an entity of the type(s). It also limits the types names are looked up in |

- The filters work with every strategy and with `with_relevance: true`, and combine with `timeframe`, `as_of`, `metadata`, `status` and `min_confidence`.
- With `:any`, an unknown entity is ignored when another one is known. If none is known, nothing matches. With `:all`, one unknown entity means nothing matches.
- A name shared by several types selects all of them unless `entity_type` narrows it.
- `entity: nil` is no filter. `entity: ""` is an unknown entity.
- An `entity_match` other than any/all, or a malformed `entity_type`, raises `HTM::ValidationError`.

### Hybrid ranking

Hybrid search has a fourth ranked source next to full-text, tags and vectors. When the query text names known entities, the memories that mention them are ranked by the named entities they mention, each weighted by how rare it is (see [Rarity weighting](#rarity-weighting)), and that rank joins the [reciprocal rank fusion](search-strategies.md#hybrid-search-tag-enhanced). No filter is needed and no LLM is called: the query's words are matched against known names and aliases (whole words, any case, names of up to 6 words). A one-word name or alias shorter than 4 characters ("Go", "IBM", "C") matches only as written, case included, so "where did we go for lunch" does not name the entity "Go".

```ruby
htm.recall("What did Alice Chen do at Globex", strategy: :hybrid, raw: true).first(3).map do
  it.slice("content", "entity_rank", "entity_matches", "sources")
end
# => [{ "content" => "Dr. Chen presented the Globex roadmap", "entity_rank" => 1, "entity_matches" => 2,
#       "sources" => ["vector", "fulltext", "entities"] },
#     { "content" => "Alice Chen joined Globex in Berlin", "entity_rank" => 1, "entity_matches" => 2,
#       "sources" => ["vector", "fulltext", "entities"] },
#     { "content" => "A. Chen moved to Lisbon", "entity_rank" => nil, "entity_matches" => 0,
#       "sources" => ["vector", "fulltext"] }]
```

The first memory never writes "Alice Chen", yet it counts for both named entities because "Dr. Chen" is her alias. The third is about an entity that has not been merged into her yet.

The signal is one RRF term, the same size as a first place in the vector or full-text search. It lifts memories about the named entities. It does not guarantee they come first. To restrict results, use the filters.

#### Rarity weighting

An entity that most memories mention says little about which memory a query wants. A personal memory mentions its owner everywhere, and a project memory mentions the project everywhere. So each named entity has a weight that falls as its mention count rises:

```
weight = ln(1 + active memories / memories mentioning the entity)
```

A memory's score in the entity source is the sum of the weights of the named entities it mentions, and memories with the same score share a rank. Take 4,006 memories, "Acme" mentioned in 4,000 of them and "Dana Whitfield" in 6, and the query "what did Dana Whitfield decide about Acme's login flow":

| Memory mentions | Weight | `entity_matches` | `entity_rank` | `entity_rank` with weighting off |
|-----------------|--------|------------------|---------------|----------------------------------|
| Dana Whitfield and Acme | 6.51 + 0.69 = 7.20 | 2 | 1 | 1 |
| Dana Whitfield only | 6.51 | 1 | 2 | 2 |
| Acme only | 0.69 | 1 | 3 | 2 |

- The mention count is the one `htm.entities` reports as `mention_count`: active memories mentioning the entity or anything merged into it. Forgotten memories count neither as mentions nor as part of the total.
- Both numbers describe all of memory, not the `timeframe` or `metadata` of one recall, so an entity weighs the same in every recall. The filters still decide which memories can be found.
- The weight is never zero. An entity every memory mentions still weighs ln 2 (0.69), so no named entity is dropped and a memory mentioning two of them outranks a memory mentioning one.
- The entity source keeps the heaviest `candidate_limit × 3` memories. When a common entity has more memories than that, the memories of the rare one are the ones kept.
- `entity_matches` is still the number of named entities a memory mentions. The weight itself is not in the rows.
- Everything is computed inside the one hybrid search statement, with no extra query and no LLM call.

`entity.rarity_weighting: false` (`HTM_ENTITY__RARITY_WEIGHTING=false`) ranks by `entity_matches` alone, as HTM 0.2.0 did, so the two rankings can be compared.

## The entity API

```ruby
htm.entities(type: :person, limit: 5)
# => [{ id: 7, name: "Alice Chen", type: "person", description: nil, aliases: ["Dr. Chen"],
#       mention_count: 2, first_seen_at: 2025-03-03 00:00:00 -0600, last_seen_at: 2025-06-01 00:00:00 -0500 }, ...]

htm.entity("Dr. Chen")                 # the same summary, found by alias
htm.entity_nodes("Alice Chen", timeframe: "last year").map(&:content)
htm.related_entities("Alice Chen")
# => [{ id: 9, name: "Globex", type: "organization", weight: 2 }]
```

| Method | Returns |
|--------|---------|
| `entities(type: nil, limit: 20, unmentioned: false)` | Summaries of the most mentioned entities. An entity no active memory mentions is not listed; `unmentioned: true` lists those instead, by name |
| `entity(name_or_id, type: nil)` | One summary: `id`, `name`, `type`, `description`, `aliases`, `mention_count`, `first_seen_at`, `last_seen_at` |
| `entity_nodes(name, as_of: nil, timeframe: nil, limit: 20)` | The active `HTM::Models::Node` records that mention it, latest event first |
| `related_entities(name, limit: 10)` | Entities mentioned in the same memories. `weight` is the number of memories mentioning both |
| `add_entity(node_id, name, type:)` | Links a memory to an entity, creating the entity if it is unknown. Returns `{ id:, name:, type: }` |
| `remove_entity(node_id, name, type: nil)` | Removes every mention of the entity from that memory, and the mentions its propositions inherited. Returns the number removed from the memory |
| `merge_entities(name, into:)` | The target's summary |
| `unmerge_entity(name)` | The restored entity's summary |
| `alias_entity(name, alias_text)` | The entity's summary |
| `entity_report(name)` | Everything memory holds about it (see [below](#reporting-on-and-forgetting-an-entity)) |
| `forget_entity(name, confirm: :confirmed)` | Ids of the memories it soft-deleted |
| `delete_entity(name_or_id, type: nil)` | Soft-deletes an entity no active memory mentions. Returns its summary as it was |

In a summary, `aliases` is every other name the entity answers to: its own aliases plus the names and aliases of entities merged into it. `mention_count` counts distinct active memories, so a memory that names the entity twice counts once. `first_seen_at` and `last_seen_at` are the earliest and latest `occurred_at` of those memories.

The return values are plain Hashes with `Time` objects. `HTM::NodeView.entity_view`, `entities_view`, `related_entities_view` and `entity_report_view` (`require "htm/node_view"`) turn them into JSON-ready Hashes with ISO8601 times.

`add_entity` reaches the memory's propositions that name the entity. `remove_entity` takes the inherited mention away from those propositions again, unless another source of the proposition still mentions the entity.

`delete_entity` is for an entity made by mistake, or left behind once nothing mentions it. Afterwards no lookup finds its name, so it no longer makes a shared name ambiguous, and statistics do not count it. It raises `HTM::EntityError` while active memories mention the entity (use `forget_entity` or `remove_entity` first) or while other entities are merged into it (unmerge them first), or while it has a [profile](profiles.md) (`profile_remove` its entries first; the error lists them).

```ruby
htm.entities(unmentioned: true)
# => [{ id: 163, name: "Orphan", type: "product", description: nil, aliases: [],
#       mention_count: 0, first_seen_at: nil, last_seen_at: nil }]
htm.delete_entity("Orphan")
```

### Remembering with known entities

When you already know who a memory is about, say so:

```ruby
htm.remember("Kickoff with Globex", entities: [{ name: "Globex", type: :organization }])

htm.remember("The billing service was renamed",
             entities: [{ name: "Billing Service", type: :product, surface_text: "billing service" }])
```

Each element needs `name` and `type`. `surface_text` says how the content writes the entity when that differs from the name; it is recorded as an alias. The list is checked before anything is stored: a malformed list raises `HTM::ValidationError`, and a blank name or an unconfigured type raises `HTM::EntityError`.

The links are written as soon as the node is stored, whether or not extraction is enabled. When it is enabled, extraction still runs and adds the entities you did not list. Links are idempotent, so nothing is duplicated.

Models carry their entities too:

```ruby
node = HTM::Models::Node[42]
node.entities.map { [it.name, it.entity_type] }   # => [["Alice Chen", "person"], ["Globex", "organization"]]
alice = HTM::EntityLookup.find!("Alice Chen")     # the HTM::Models::Entity
HTM::Models::Node.mentioning(alice)               # active nodes mentioning her, as a dataset (takes a record or an id)
```

## Timelines and first mentions

`timeline(entity:)` tells everything memory knows about an entity in the order it happened:

```ruby
htm.timeline(entity: "Alice Chen")
# => [{ node_ids: [41, 52, 60],
#       entries: [
#         { type: "state", node_id: 41, status: "current", content: "Alice Chen joined Globex in Berlin", at: 2025-03-03, ... },
#         { type: "state", node_id: 52, status: "current", content: "Dr. Chen presented the Globex roadmap", at: 2025-06-01, ... },
#         { type: "state", node_id: 60, status: "current", content: "A. Chen moved to Lisbon", at: 2026-01-10, ... }
#       ] }]
```

It returns one history: the entity's latest 200 active memories plus the states they replaced, with the [timeline](timeline.md)'s usual entries. `limit:` and `strategy:` do not apply. Give a subject or `entity:`, not both.

[`first_mention`](epistemic-status.md#first-mention) answers "when did we first hear of Globex?" from the entity index instead of a search. When the whole topic is the name or alias of exactly one known entity, the matches are the earliest memories that mention it under any name, and the answer says which entity it took the topic for:

```ruby
htm.first_mention("Dr. Chen")
# => { topic: "Dr. Chen", entity: { id: 7, name: "Alice Chen", type: "person" },
#      established: true, earliest_direct: { node_id: 41, at: 2025-03-03, ... }, matches: 3, ... }
```

For any other topic `entity` is `nil` and the topic is searched as before.

## Reporting on and forgetting an entity

`entity_report` answers "what do we hold about this person?":

```ruby
report = htm.entity_report("Alice Chen")
report[:counts]   # => { nodes: 3, deleted_nodes: 0, mentions: 3 }
report[:related]  # => [{ id: 9, name: "Globex", type: "organization", weight: 2 }]
report[:nodes].first
# => { id: 41, content: "Alice Chen joined Globex in Berlin", mentioned_as: ["Alice Chen"],
#      occurred_at: 2025-03-03 00:00:00 -0600, occurred_until: nil, valid_from: nil, valid_until: nil,
#      created_at: 2026-12-05 17:11:34 -0600, epistemic_status: "asserted", confidence: nil }
```

`nodes` lists the active memories, oldest event first, each with the spellings it uses (`mentioned_as`). `counts[:deleted_nodes]` is the number of soft-deleted memories that still mention the entity. They are still stored until they are purged.

`forget_entity` soft-deletes every active memory that mentions the entity, the [propositions extracted from them](propositions.md#forgetting-a-memory), and every entry of its [profile](profiles.md), in one transaction. It returns the ids of the memories that mention it; restoring those brings the propositions back too:

```ruby
ids = htm.forget_entity("Alice Chen", confirm: :confirmed)
ids.each { htm.restore(it) }   # undo
```

It needs `confirm: :confirmed` and raises `ArgumentError` without it. The entity's own row, with its name and aliases, stays, so `restore` brings the memories back with their mentions (but not the profile: `profile_restore` brings an entry back); `delete_entity` removes the row once nothing mentions it. A forgotten entity's name is no longer sent to the extractor as a known name. To remove the data for good, purge the soft-deleted memories as described in [Long-term Memory](long-term-memory.md).

## Robot teams

Three of the [robot teams](robot-teams.md) use entities.

**`entity_curator`** keeps one record per real-world thing. It looks for pairs of entities of one type, each standing for itself, where any two of their names or aliases are either:

- **similar**: pg_trgm similarity of at least `robots.entity_curator.min_similarity` (default 0.6), or
- **contained**: one name is contained in the other. Names are compared in lower case without punctuation, a person's leading titles and an organization's trailing legal form are left out, the two names must share a whole word, and every word of one must be a word of the other or, when it is a single letter, the initial of one. "Acme" is contained in "Acme Inc"; "Dr. Chen" and "A. Chen" are contained in "Alice Chen".

Sharing a word is not enough: "Alice Chen" and "Bob Chen", or "Bank of America" and "Bank of England", are not compared.

What happens to a pair:

- A pair whose names are **obviously** the same is merged without an LLM call, the less mentioned entity into the more mentioned one. Three rules count as obvious:

    | Rule | Applies to | Example |
    |------|-----------|---------|
    | spelling | any type | "Acme-Corp" and "acme corp". Only case, whitespace, commas, apostrophes, a hyphen against a space, and a period after a letter or digit are ignored. A symbol that carries meaning is not: "C", "C++" and "C#", or ".NET" and "Net", go to a robot |
    | honorific | `person` | "Dr. Alice Chen" and "Alice Chen": the same once leading titles are removed, with at least two words left. "Dr. Chen" and "Chen", or "Mr. Chen" and "Mrs. Chen", are not obvious |
    | legal suffix | `organization` | "Acme", "Acme Inc" and "Acme Incorporated": the same once the legal form is removed. Two different legal forms ("Acme Inc" and "Acme Ltd") are not obvious |

- Every other pair, such as "A. Chen" and "Alice Chen", goes to a fresh robot that reads each entity with sample memories and calls one tool: `merge_entities`, `alias_entity`, `keep_entities_separate` or `pass`.
- No obvious merge is made when it would put two different legal forms ("Acme Inc" and "Acme Ltd", each obvious against a bare "Acme") or two differently titled bare surnames into one family. Those pairs go to a robot.
- A robot's tools act only on the two entities of its case; any other id is refused.
- Every handled pair is stamped reviewed and never examined again, so a merge you undo is not made again.

Some duplicates are not found: an acronym and its long form ("IBM" and "International Business Machines"), a nickname ("Bob" and "Robert"), a name made of initials only, and a misspelling that is neither contained in the other name nor similar enough. Lower `min_similarity` to have more pairs compared, or merge such names yourself. The pair query compares every entity of a type with every other, so its cost grows with the square of their number: about 0.5 seconds for 1,000 entities of one type and 4.6 seconds for 3,000.

The team is in the default `robots.teams` list. With no entities it costs one query per cycle. `htm robots status` and `HTM::Robots.status` count its waiting pairs.

**`consolidator`**: when it merges two memories, the kept memory gets the dropped one's mentions that its own content names. When the kept memory's text is rewritten, its mentions are extracted again; with extraction off it keeps only the mentions whose text the new wording still has. Two near-duplicate memories that each name an entity the other lacks, of the same type, are not merged. "Alice Chen leads billing" and "Bob Ruiz leads billing" are close in embedding space and are about different people. Such a pair gets no robot.

**`contradiction_detector`**: a neighbor that shares no entity with the memory under review is dropped from its case, when both have mentions. A case left with no neighbors gets no robot.

A memory without mentions is handled exactly as it was before entities existed.

## Relationship edges

`GenerateRelationshipsJob` scores a pair of memories two ways: by the cosine similarity of their embeddings (for a node's nearest neighbors) and by the canonical entities they mention (Jaccard similarity). The `related_to` edge between two memories keeps the higher score, and its `origin` says which one it was: `embedding_similarity` or `entity_cooccurrence`.

```ruby
HTM::Models::NodeRelationship.by_origin("entity_cooccurrence").count
```

The job runs after a memory's embedding is stored, and after a memory gains mentions.

## Your own extractor and disambiguator

Both LLM steps are callables you can replace, for example with a local NER model behind HTTP:

```ruby
HTM.configure do |config|
  config.entity_extractor = lambda do |text, existing_entities|
    # existing_entities: { "person" => ["Alice Chen"], "organization" => ["Globex"] }
    MyNer.call(text).map { { text: it.span, type: it.label, canonical_name: it.name, confidence: it.score } }
  end

  config.entity_disambiguator = lambda do |mention, context, candidates|
    # mention:    { name:, type:, surface_text: }
    # context:    the node's content ("" when unknown)
    # candidates: [{ id:, name:, type:, aliases:, description: }, ...]
    MyLinker.pick(mention, context, candidates)&.fetch(:id)   # an id, a name, a Hash, or nil for "not sure"
  end
end
```

The extractor may return a JSON String (bare, in a code fence or inside prose), an Array of Hashes with String or Symbol keys, or `{ "entities" => [...] }`. Each mention needs `text`, `type` and `canonical_name`; `confidence` is optional. Do not return offsets: HTM computes them. The result goes through the same validation as the default extractor's.

The disambiguator is asked only with `resolution: auto`, and only when several entities are similar. Anything it returns that is not one of the candidates means "not sure".

Both are set in Ruby only. The prompts of the default ones are settings: `entity.system_prompt`, `entity.user_prompt_template`, `entity.disambiguation_system_prompt` and `entity.disambiguation_prompt_template`.

## Authors of loaded files

`load_file` keeps a file's YAML frontmatter on its file source, out of the chunk text, so extraction never sees who wrote the file. While `entity.enabled` is on and `person` is an entity type, the loader links each person the frontmatter names under one of the `entity.frontmatter_people` keys (default `author` and `authors`) to the file's first chunk, as a person entity. A value is a name, a list of names, or a list of hashes with a `name`:

```yaml
---
title: Myocardial reprogramming by HMGN1
authors:
- Sanjeev S Ranade
- Feiya Li
---
```

The mention has no offsets, since the name is not in the chunk. Linking happens on every sync of the file and is idempotent; `GenerateEntitiesJob.rebuild` links the first chunk's frontmatter people again, so `htm entities rebuild` keeps them. Set `HTM_ENTITY__FRONTMATTER_PEOPLE=` (empty) to turn it off.

## Rebuilding mentions

`HTM::Jobs::GenerateEntitiesJob.rebuild(node_id:)` replaces a memory's mentions with freshly extracted ones. The old mentions are deleted only after the new extraction succeeds, and the memory's propositions inherit again. It returns the memory's mention count, or `nil` when extraction failed and nothing changed.

```ruby
HTM::Models::Node.not_extracted_propositions.select_map(:id).each do |id|
  HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: id)
end
```

Use it to give memories stored before extraction was enabled their entities, or after changing the model or the types. Three things to know:

- It does not check `entity.enabled`.
- Mentions linked by hand cannot be told from extracted ones, so they are replaced too.
- Entities left with no mentions are not deleted. `entities(unmentioned: true)` lists them and `delete_entity` removes one.

`htm entities rebuild` does this for every memory the proposition job did not store, including the ones already stamped as examined. It shows what it will do and asks first (`--yes` skips the question). It deletes hand-linked mentions too (`htm entities add`, `htm remember --entities`, `remember(entities:)`, `add_entity`); entities, aliases and merges stay, and a memory whose extraction fails keeps the mentions it had.

`htm enrich process_entities` is the lighter choice for memories stored before extraction was enabled: it processes only the memories not yet examined and replaces nothing. Both run whether or not `entity.enabled` is on.

## Configuration

```yaml
entity:
  enabled: false          # opt in
  provider: ~             # defaults to tag.provider
  model: ~                # defaults to tag.model
  timeout: 180            # seconds
  types: ~                # none: the types of the active domain profiles
  custom_types: ~         # appended to those
  min_confidence: 0.5     # rated mentions below this are dropped; unrated ones are kept
  resolution: exact       # exact, fuzzy or auto
  fuzzy_threshold: 0.8    # pg_trgm similarity for fuzzy and auto
  context_limit: 20       # known names per type shown to the extractor
  max_name_length: 200    # longer names are dropped
  frontmatter_people: [author, authors]  # frontmatter keys naming people linked to a file's first chunk
  rarity_weighting: true  # hybrid search weighs a named entity by how rare it is; false counts every entity the same

robots:
  entity_curator:
    min_similarity: 0.6   # pg_trgm similarity of two entities' names or aliases (same type)
```

Every setting has an environment variable: `HTM_ENTITY__ENABLED`, `HTM_ENTITY__PROVIDER`, `HTM_ENTITY__MODEL`, `HTM_ENTITY__TIMEOUT`, `HTM_ENTITY__TYPES` and `HTM_ENTITY__CUSTOM_TYPES` (comma-separated), `HTM_ENTITY__MIN_CONFIDENCE`, `HTM_ENTITY__RESOLUTION`, `HTM_ENTITY__FUZZY_THRESHOLD`, `HTM_ENTITY__CONTEXT_LIMIT`, `HTM_ENTITY__MAX_NAME_LENGTH`, `HTM_ENTITY__FRONTMATTER_PEOPLE` (comma-separated), `HTM_ENTITY__RARITY_WEIGHTING` and `HTM_ROBOTS__ENTITY_CURATOR__MIN_SIMILARITY`.

In Ruby, read the effective values from `HTM.config`: `extract_entities`, `entity_provider`, `entity_model`, `entity_types` (the active profiles' types or `types`, plus custom types), `entity_min_confidence`, `entity_resolution`, `entity_fuzzy_threshold`, `entity_context_limit`, `entity_max_name_length`, `entity_frontmatter_people` and `entity_rarity_weighting`.

## Telemetry

With [telemetry](telemetry.md) enabled, the entity job reports:

- `htm.jobs` with `job: "entities"` and a `status` of `success`, `error` or `circuit_open`
- `htm.entity.latency`, a histogram of extraction time in milliseconds, with `provider` and `status`

Propositions make no extraction call, so they report neither. `HTM::Observability.circuit_breaker_stats` includes `entity_service` and `entity_disambiguator`.

## Command line

The `htm entities` group reads and edits entities, and the memory commands take entity options. Wherever a command takes an entity NAME it is the name, an alias or the id (`htm entities list` shows ids), in any case; quote a name of several words. See the [CLI Reference](https://madbomber.github.io/htm-cli/commands/entities/) for every option.

```bash
htm entities list --type person            # most mentioned first
htm entities list --unmentioned            # entities no memory mentions
htm entities show "Dr. Chen"               # names, counts, first and last seen, co-mentioned entities
htm entities nodes "Alice Chen" --as-of 2025-12-31
htm entities related Globex
htm entities report "Alice Chen" --json > alice.json
htm entities add 42 Globex --type organization
htm entities remove 42 Globex
htm entities merge "A. Chen" "Alice Chen"  # undo: htm entities unmerge "A. Chen"
htm entities alias "Alice Chen" "Dr. Chen"
htm entities delete Mercury --type person  # an entity no memory mentions
htm entities graph Globex -o globex.html   # interactive HTML graph
htm entities rebuild                       # extract again for every memory (asks first)

htm remember "Alice joined Globex" --entities "Alice Chen:person" Globex:organization
htm recall roadmap --entity "Alice Chen" --entity Globex --entity-match all
htm recall "what moved" --entity-type location
htm timeline --entity "Alice Chen"
htm forget --entity "Alice Chen"           # soft delete; asks first
htm enrich process_entities                # extract for memories not yet examined (file chunks included)
```

```text
$ htm entities list
    ID  Memories  Type            Last seen         Name
    26         4  person          2026-06-15 00:00  Alice Chen (A. Chen, Dr. Chen)
    27         4  organization    2026-04-01 00:00  Globex
    30         2  organization    2026-06-15 00:00  Initech
    29         2  person          2026-04-01 00:00  Bob Ruiz
    28         1  location        2025-03-03 00:00  Berlin

$ htm entities show "Dr. Chen"
Alice Chen (person, #26)
  Also known as  A. Chen, Dr. Chen
  Mentioned in   4 memories
  First seen     2025-03-03 00:00
  Last seen      2026-06-15 00:00

Mentioned with:
       3  Globex (organization)
       2  Initech (organization)
       1  Berlin (location)
       1  Bob Ruiz (person)
```

When entities of several types share a name, the command stops and asks for the id or the type (`--type`, or `--entity-type` on `timeline` and `forget`). An unknown name prints `Entity not found: "Nobody"` and exits 1. So does a type that is neither configured nor the type of a stored entity, and a merge of entities of different types. In `htm recall` an unknown `--entity` is not an error: nothing matches.

`htm show` has an `Entities` row, recall results have an `entities:` line, and `htm stats`, `htm db stats` and `htm enrich stats` count entities and mentions.

## MCP

The MCP server has twelve entity tools. Every `entity` argument is a String: the name, an alias, or the id as digits. Every tool that names an entity takes an optional `type` for a name several types share (`unmerge_entity` has none; `timeline` calls it `entity_type`), and answers with `entity` as `{ id, name, type }`.

| Tool | What it does |
|------|--------------|
| `entities` | List entities, most mentioned first; with `query`, search names and aliases (typo-tolerant); with `unmentioned`, list the entities no memory mentions |
| `entity` | One entity's summary |
| `related_entities` | Entities mentioned in the same memories |
| `entity_nodes` | Memories mentioning an entity (`timeframe`, `as_of`, `limit`) |
| `entity_report` | Everything held about an entity |
| `add_entity`, `remove_entity` | Link a memory to an entity, or remove the link |
| `merge_entities`, `unmerge_entity` | Merge a duplicate into another entity of the same type, or undo that |
| `alias_entity` | Record another name |
| `forget_entity` | Soft delete every memory mentioning an entity; needs `confirm: "confirmed"` |
| `delete_entity` | Delete an entity no memory mentions |

Existing tools changed too:

- `remember` takes `entities` (objects with `name`, `type` and optional `surface_text`) and returns the node's `entities`.
- `recall` takes `entity`, `entities`, `entity_match` and `entity_type`.
- `timeline` takes `entity` (and `entity_type`) in place of `query` or `node_id`.
- `first_mention` returns `entity`.
- Every tool that returns memories gives each one `entities: [{ id, name, type }]`.

`enrich_pending` takes the kind `"entities"`: it extracts for the memories not yet examined, and is part of the default kinds only while `entity.enabled` is on.

The `htm://entities` resource lists the 50 most mentioned entities, `htm://statistics` has `total_entities`, and `htm://config` has the `entity` settings. See the [MCP Server guide](https://madbomber.github.io/htm-cli/mcp/server/#entity-tools).

## Limits and known noise

- **Quality depends on the model.** A small local model returns usable JSON for the default prompt, and it also makes mistakes. In one run it typed "pgvector migration" as an event. Raise `entity.min_confidence`, narrow `entity.types`, or correct single memories with `remove_entity`.
- **No coreference.** "She moved to Lisbon" mentions nobody. Only names written in the text are found, and an extracted mention that is a pronoun or a bare generic reference ("she", "the company") is dropped even when the model attaches a canonical name to it. An entity whose real name is such a word ("It") has to be linked by hand; hand-linked names are not checked. Propositions help here, because they are written with full names.
- **Duplicates appear before they are merged.** With the default `exact` resolution, "Globex" and "Globex Inc" start as two entities unless the extractor gives both the same canonical name. Until the `entity_curator` team or you merge them, answers about one do not cover the other. The team does not find every duplicate: acronyms, nicknames and names made of initials only stay until they are merged by hand (see [Robot teams](#robot-teams)).
- **A cached recall can lag.** Mentions written by the background job do not clear a running HTM instance's query cache, as with tags and embeddings. A cached recall can miss them until the cache entry expires or the instance writes something.
- **Query matching is literal.** The hybrid signal and `first_mention` recognize an entity only by a known name or alias written in the query. `first_mention` reads a topic made of digits ("2024") as text, never as an entity id.
- **The hybrid boost depends only on which named entities a memory mentions.** Memories mentioning the same ones share a rank and get the same boost, however prominent the entity is in each. A memory found only through the entity source can outrank a weak hit from one other source. The weight form (`ln(1 + total / mentions)`) has not been benchmarked against other forms yet.
- **Entity-filtered vector recall can return fewer rows than `limit`**, because the filter applies after the vector index has picked its candidates.
- **Fuzzy resolution misses one-letter typos in short names** at the default `entity.fuzzy_threshold` of 0.8 (such a pair scores about 0.75).
- **The other teams do not look again after a merge.** The consolidator and the contradiction detector clear a pair of memories whose entities differ. If those entities ("Alice Chen", "A. Chen") are merged later, the pair is not reviewed again.
- **Edges are not withdrawn.** A pair of memories that no longer shares an entity keeps its last relationship edge, as with tags.
- **`remove_entity` can leave the mention on a proposition.** A proposition with another source that still mentions the entity keeps it. Remove it from that proposition yourself if it should go.

Not built: entity embeddings (matching is by name, alias and trigram similarity only), typed relations between entities ("works at", "located in"), entity priority in working memory, and LLM-written entity summaries. `related_entities` reports co-occurrence, not a typed relation.

## Migration

Migration `00015` creates the three tables. Run `htm db migrate`. Existing memories have no mentions until extraction runs for them: `htm enrich process_entities` extracts for the memories not yet examined, and `htm entities rebuild` extracts again for all of them. See [Rebuilding mentions](#rebuilding-mentions).

## See also

- [Recalling Memories](recalling-memories.md) and [Search Strategies](search-strategies.md)
- [Memory Timelines](timeline.md) and [Epistemic Status](epistemic-status.md)
- [Propositions](propositions.md)
- [Robot Teams](robot-teams.md)
- [Entity Profiles](profiles.md)
- [Database Schema](../development/schema.md#named-entities)
- [Entities example](../examples/entities.md): `examples/13_entities_demo.rb`
- ADR-020: Named Entity Recognition
