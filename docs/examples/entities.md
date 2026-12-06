# Entities Demo

This example turns on named entity extraction, remembers a few memories that write the same people and organizations in different ways, and then works with the entities HTM found.

**Source:** [`examples/13_entities_demo.rb`](https://github.com/madbomber/htm/blob/main/examples/13_entities_demo.rb)

## Overview

The demo has seven steps:

1. Remember four memories with extraction on, and print each one's mentions: the text as written and the entity it resolved to.
2. Remember a fifth with extraction off, naming its entities with `remember(entities:)`.
3. List the entities with `htm.entities`.
4. Recall by entity: `entity:`, `entities:` with `entity_match: :all`, `entity_type:`, an unknown entity, and hybrid search's `entity_matches`.
5. Show who is mentioned together with `htm.related_entities`.
6. Merge "A. Chen" into "Alice Chen" with `htm.merge_entities`.
7. Print the person's history with `htm.timeline(entity:)` and ask `first_mention` about an organization.

## Running the Example

```bash
asgard examples entities_demo
# or
ruby examples/13_entities_demo.rb [--reset]
```

The demo's memories carry `metadata: { demo: "13_entities_demo" }`. Each run deletes the previous run's memories and the entities left with no mention, so names resolve from the same start every time. Enrichment runs inline, so LM Studio (or your configured provider) must be serving the embedding and tag models; entity extraction uses the tag model unless `entity.model` is set. The demo turns proposition extraction off so it stores only the memories it shows.

Before storing anything the demo asks the entity model about one sentence. If that fails, it prints the reason and stops:

```text
Cannot run the demo: entity extraction failed.

  Entity extraction failed: Failed to open TCP connection to localhost:9 (Connection refused - connect(2) for "localhost" port 9)

The demo needs the lms provider to serve openai/gpt-oss-20b.
For LM Studio, run: ruby examples/00_lms_setup.rb
```

## Extraction and Resolution

```ruby
HTM.configure do |config|
  config.entity.enabled = true   # off by default: one more LLM call per memory
end

htm.remember("Alice Chen joined Globex as head of platform engineering in Berlin.", occurred_at: "2025-03-03")
htm.remember("Dr. Chen presented the Globex platform roadmap to the board.", occurred_at: "2025-11-12")
```

Output from a run with LM Studio's `openai/gpt-oss-20b`:

```text
[1966] Alice Chen joined Globex as head of platform engineering in Berlin.
       "Alice Chen" -> Alice Chen (person)
       "Globex"     -> Globex (organization)
       "Berlin"     -> Berlin (location)

[1967] Dr. Chen presented the Globex platform roadmap to the board.
       "Dr. Chen"   -> Alice Chen (person)
       "Globex"     -> Globex (organization)
```

The second memory never writes "Alice Chen". The extractor is shown the names memory already knows, and it returned "Alice Chen" as the canonical name of "Dr. Chen". HTM linked the mention to that entity and recorded "Dr. Chen" as an alias.

What a model finds can differ from run to run. In some runs the model left "Initech" or "Bob Ruiz" out of the third memory.

## Linking Entities Yourself

```ruby
htm.remember("A. Chen signed the Initech support contract.",
             occurred_at: "2026-06-15",
             entities: [{ name: "A. Chen", type: :person }, { name: "Initech", type: :organization }])
```

The demo turns extraction off for this call to show that the links do not need it. With the default `exact` resolution, "A. Chen" matches no known name or alias, so it becomes a new entity. HTM does not merge a name it is not sure about.

```text
Globex               organization  4 mention(s)
Alice Chen           person        3 mention(s)  also: Dr. Chen
A. Chen              person        1 mention(s)
Initech              organization  1 mention(s)
PostgreSQL           product       1 mention(s)
Bob Ruiz             person        1 mention(s)
Berlin               location      1 mention(s)
```

## Recall by Entity

```ruby
htm.recall("roadmap", entity: "Alice Chen")
htm.recall("Globex", entities: ["Alice Chen", "Bob Ruiz"], entity_match: :all)
htm.recall("engineering", entity_type: :location)
htm.recall("roadmap", entity: "Nobody Known")   # an unknown entity matches nothing
```

Hybrid search also ranks by the entities a query names, with no filter. Raw rows say how many of them each memory mentions:

```text
htm.recall("What did Alice Chen do at Globex", strategy: :hybrid, raw: true)
  - entity_matches 2  Alice Chen joined Globex as head of platform engineering in Berlin.
  - entity_matches 2  Bob Ruiz moved from Initech to Globex to work with Alice Chen.
  - entity_matches 2  Dr. Chen presented the Globex platform roadmap to the board.
  - entity_matches 1  Globex chose PostgreSQL for its search service after a review led by Bob Ruiz.
  - entity_matches 0  A. Chen signed the Initech support contract.
```

The "Dr. Chen" memory counts for both named entities. The "A. Chen" memory counts for neither, because "A. Chen" is still a separate entity at this point.

## Merging Two Names

```ruby
htm.merge_entities("A. Chen", into: "Alice Chen")
```

```text
before: Alice Chen           person        3 mention(s)  also: Dr. Chen
after:  Alice Chen           person        4 mention(s)  also: A. Chen, Dr. Chen
```

The merge sets `merged_into_id` on "A. Chen" and rewrites nothing; `htm.unmerge_entity("A. Chen")` undoes it. From then on a recall for "Alice Chen" includes the contract memory.

The `entity_curator` robot team finds this pair, because "A. Chen" is contained in "Alice Chen" (an initial and a shared surname). It is not one of the pairs merged without an LLM, so a robot would decide; the demo prints how many pairs wait for the team (`HTM::Robots.status`) and merges by hand.

## An Entity's Timeline

```ruby
htm.timeline(entity: "Dr. Chen")   # any of her names
htm.first_mention("Globex")
```

```text
htm.timeline(entity: "Dr. Chen")   # any of her names
  - 2025-03-03  Alice Chen joined Globex as head of platform engineering in Berlin.
  - 2025-11-12  Dr. Chen presented the Globex platform roadmap to the board.
  - 2026-02-10  Bob Ruiz moved from Initech to Globex to work with Alice Chen.
  - 2026-06-15  A. Chen signed the Initech support contract.

htm.first_mention("Globex")
  entity:   Globex, organization
  earliest: 2025-03-03 (4 memories mention it)
```

## See Also

- [Named Entities Guide](../guides/entities.md)
- [Recalling Memories Guide](../guides/recalling-memories.md)
- [Memory Timelines Guide](../guides/timeline.md)
- [Robot Teams Guide](../guides/robot-teams.md)
