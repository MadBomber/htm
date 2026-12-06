# ADR-020: Named Entity Recognition and Resolution

**Status**: Accepted

**Date**: 2026-12-05

**Decision Makers**: Dewayne VanHoozer

**Issue**: [#121](https://github.com/MadBomber/htm/issues/121)

---

## Context

HTM enriched every node with an embedding (what it is similar to), full-text search (which words it contains), tags (what topic it is about) and propositions (which single facts it states). Nothing recorded **who and what** a node is about. That caused problems:

- "What do we know about Alice Chen?" had no exact answer. Vector search returned other people with similar roles, full-text search missed "Dr. Chen", and tags are topical and should not name people.
- The consolidator could merge two near-duplicate memories about different people, and the contradiction detector compared memories about unrelated subjects.
- `first_mention` and `timeline` could only search by text, so a subject written three ways had three partial histories.
- There was no way to list or forget everything held about a person, which data-access and erasure requests need.

Entity recognition alone produces strings. The useful unit is an identity, so recognition has to come with resolution: deciding that "Alice Chen", "Dr. Chen" and "A. Chen" are one person.

## Decision

1. **Three tables** (migration `00015`). `entities` holds one row per real-world thing (`name`, `entity_type`, `description`, `metadata`, `merged_into_id`, `deleted_at`). `entity_aliases` holds other spellings. `node_entities` holds mentions (`node_id`, `entity_id`, `surface_text`, `role`, `start_offset`, `end_offset`, `confidence`), unique on (`node_id`, `entity_id`, `surface_text`).
2. **A service and a job of their own.** `HTM::EntityService` wraps the configured extractor behind a circuit breaker and validates its output. `HTM::Jobs::GenerateEntitiesJob` is enqueued with the embedding, tag and proposition jobs when `entity.enabled` is true, for every node except the ones the proposition job stores (file chunks and nodes remembered as `extracted` included). An examined node is stamped in `metadata.enrichment.entities`.
3. **Extraction is off by default.** The config section is `entity`; provider and model fall back to the tag settings.
4. **Default types** are `person`, `organization`, `location`, `product` and `event`, extended with `entity.custom_types`.
5. **Layered resolution** in `HTM::EntityResolver`: exact name, then merged name or alias, then a single pg_trgm match (`fuzzy`, `auto`), then an LLM disambiguator for several matches (`auto` only), else a new entity. The default mode is `exact`.
6. **Merges are reversible, and only within one type.** A merge sets `merged_into_id` and rewrites nothing. Readers resolve an entity to its family (the entity plus everything merged into it, transitively). A mention or spelling resolved through a merged entity's name or alias is stored on that merged entity's own row, so an unmerge returns everything that is its own. Merging entities of different types raises `HTM::EntityError`.
7. **Propositions inherit** their source's entities by name match (`HTM::EntityPropagation`), with no LLM call.
8. **Retrieval**: `recall(entity:, entities:, entity_match:, entity_type:)`, a fourth reciprocal-rank-fusion source in hybrid search, `timeline(entity:)`, and `first_mention` answered from the entity index when the topic is an entity's name.
9. **API** (`HTM::EntityMemory`): `entities`, `entity`, `entity_nodes`, `related_entities`, `add_entity`, `remove_entity`, `merge_entities`, `unmerge_entity`, `alias_entity`, `entity_report`, `forget_entity`, `delete_entity`, `entities(unmentioned: true)`, and `remember(entities:)`.
10. **Robot teams**: a fifth team, `entity_curator`, merges duplicate entities. The consolidator and the contradiction detector use entity agreement to drop cases before a robot sees them.
11. **Relationship edges**: `GenerateRelationshipsJob` adds entity co-occurrence as a second score for the existing `related_to` edge.
12. **Surfaces**: the `htm entities` command group (`list`, `show`, `nodes`, `related`, `report`, `add`, `remove`, `merge`, `unmerge`, `alias`, `delete`, `graph`, `rebuild`), entity options on the memory commands (`recall --entity/--entity-match/--entity-type`, `timeline --entity`, `remember --entities NAME:TYPE`, `forget --entity`), `htm enrich process_entities`, and twelve MCP tools (`entities`, `entity`, `related_entities`, `entity_nodes`, `entity_report`, `add_entity`, `remove_entity`, `merge_entities`, `unmerge_entity`, `alias_entity`, `forget_entity`, `delete_entity`) with matching arguments on `remember`, `recall` and `timeline` and an `htm://entities` resource.

## Design choices

### Configuration and extraction

- **`entity`, singular** (`HTM_ENTITY__*`). The issue proposed `entities`; `tag`, `embedding` and `proposition` are singular.
- **Off by default.** Extraction is one more LLM call per node, and its quality on the default small model is unmeasured.
- **Its own job and LLM call, not a combined tag-and-entity prompt.** Each enrichment keeps its own retries, provider, model, circuit breaker and telemetry, like the other jobs (ADR-016).
- **No date, time, money, quantity or percent types.** `HTM::EventTime` owns dates (ADR-017), and the others need no identity rows.
- **Offsets are computed in Ruby.** The extractor returns the text as written; HTM locates it in the content. Offsets from an LLM are unreliable.
- **An extracted mention whose text is not in the content is dropped.** It is a cheap guard against entities the model invents, and it means every extracted mention has offsets. Hand-linked entities are not restricted.
- **The prompt's known-entity context is capped** (`entity.context_limit`, 20 names per type, newest first) and lists only entities that active nodes mention. Small local models degrade with long prompts, and the names of forgotten entities are not sent to the LLM. `forget_entity` still leaves the entity row, so `restore` brings the memories back with their mentions.
- **The tag prompt changes while extraction is enabled.** It asks for no tags naming people, organizations or places, so tags and entities do not duplicate each other.
- **Pluggable extractor and disambiguator.** `config.entity_extractor` and `config.entity_disambiguator` are callables, so a non-LLM NER model or a test stub replaces either step without touching the job.

### Storage

- **No `entities.embedding` column.** Matching is by name, alias and trigram similarity. An embedding is not needed until that proves insufficient.
- **No stored `mention_count`, `first_seen_at` or `last_seen_at`.** They are computed from mentions on active nodes. Stored counters drift when nodes are soft-deleted and restored.
- **`node_entities.entity_id` is never rewritten by a merge.** It is the entity as resolved when the mention was written. Undoing a merge is clearing one column.
- **A mention resolved through a merged entity is stored on the merged entity's row** (this corrects the first implementation, which stored it on the canonical entity). While B is merged into A, a mention written as B's name or alias belongs to B, and so does a spelling learned for it. Readers see it under A through the family; `unmerge` gives B everything that is B's. A fuzzy match is still written against the canonical entity, and `alias_entity` records on the canonical entity.
- **Entities of different types are never merged.** Merging a location into a person made later mentions of the location link to the person. The API, the CLI and the MCP tool raise `HTM::EntityError`; the robot's merge tool accepts only the two entities of its case.
- **An entity nothing mentions can be listed and deleted** (`entities(unmentioned: true)`, `delete_entity`). An entity created by mistake could otherwise never be removed and made its name ambiguous for good. Deleting requires that no active node mentions it and that nothing is merged into it.
- **Mentions are unique on (node, entity, surface text)**, so a retried job or a rebuild cannot duplicate them.
- **No `deleted_at` on mentions or aliases.** A soft-deleted node keeps its mentions, and every reader joins active nodes. The mentions return with the node on `restore`.
- **Types are open strings**, checked against configuration when a mention is written and not by a CHECK constraint. Removing a custom type from the configuration does not invalidate stored entities.
- **One canonical name per type among unmerged entities** (a partial unique index on `entity_type, lower(name)`). A merged entity keeps its name, which keeps resolving to its target.

### Resolution

- **Default `exact`, not the issue's `auto`.** A fuzzy pick made when a mention is written cannot be undone, because the mention is stored against the picked entity. A later merge by `entity_curator` can be undone.
- **Ambiguity never merges.** Several alias or fuzzy candidates, a disambiguator that is unsure, an error or an open circuit all produce a new entity. The curator team settles it later.
- **`auto` asks an LLM only when several fuzzy candidates exist.** Most decisions stay out of the LLM.
- **A new spelling is recorded as an alias** of the entity it resolved to, so the next mention resolves without the extractor's help.

### Propositions

- **Inheritance by string match, no LLM call.** One extraction call per source instead of one per proposition. Propositions are already written with full names, which is what makes matching by name work.
- **Inheritance runs after every proposition job, whatever `entity.enabled` says**, so entities linked by hand reach propositions too.

### Retrieval

- **The hybrid signal finds entities in the query by matching known names and aliases, with no LLM call.** Recall must stay fast and must not depend on an LLM.
- **A one-word name shorter than 4 characters matches a query only as written, case included.** "where did we go for lunch" otherwise boosted an entity named "Go".
- **The signal is one RRF term**, the size of a first place in another source. It lifts nodes about the named entities; the filters are what restrict.
- **An unknown entity in a recall filter matches nothing; in an API method it raises.** A filter describes a set, and the set of memories about an unknown entity is empty. A method call about an unknown entity is a mistake worth reporting.
- **A name shared across types raises from the API** and asks for an id, instead of picking one.
- **`forget_entity` requires `confirm: :confirmed`** although it only soft-deletes, because it can remove many memories in one call. It keeps the entity row, so the name stays resolved if memories about it are restored.

### Robot teams and edges

- **Curator candidates are similar or contained names.** A pair of same-type entities is a candidate when two of their names have pg_trgm similarity of at least `robots.entity_curator.min_similarity`, or one name is contained in the other (a shared whole word, and every word of one a word or the initial of a word of the other, after titles and legal forms are removed). Trigram similarity alone misses a short name against its long form ("Acme" and "Acme Inc"); a shared word alone would pair "Alice Chen" with "Bob Chen".
- **The curator clears obvious pairs without an LLM** (same spelling, ignoring only case, whitespace, commas, apostrophes, a hyphen against a space and a period after a letter or digit, so "C", "C++" and "C#" stay apart; a person's name with and without a title when at least two words remain; an organization's name with and without its legal form, but never so that two different legal forms end up in one family) and gives the rest to a robot. This is the pattern of the other teams.
- **Extraction drops pronouns and bare generic references** ("she", "the company"; `HTM::EntityText.generic_reference?`), so a model that attaches a canonical name to a pronoun creates neither a mention nor an alias. Hand-linked names are not checked.
- **Every reviewed pair is stamped and never examined again**, whatever was decided. A merge that someone undoes is therefore not made again.
- **Entity agreement only removes cases.** The consolidator skips a close pair whose nodes name different entities of one type. The contradiction detector drops neighbors that share no entity with the node. A node without mentions on either side is handled as before, so the teams do not depend on extraction being enabled.
- **Entity co-occurrence shares the existing `related_to` edge.** `node_relationships` is unique on (source, target, type), so the edge keeps the higher of the tag and entity scores and its `origin` names the source. No schema change was needed.

## Rationale

Entities follow the pattern HTM already uses for enrichment: a service, a background job, a circuit breaker and a failure that never fails `remember`. That keeps the feature optional and independent of the other jobs.

The storage design favors reversibility. Extraction and resolution are both fallible, and a wrong merge mixes two identities. Keeping mentions as written and expressing a merge as one nullable column makes every automatic decision undoable, which is the same stance the robot teams take with soft deletes.

Computing counts and dates from active nodes costs a join per read. In exchange the entity index needs no maintenance when nodes are forgotten, restored, superseded or purged.

## Consequences

### Positive

- Recall, timelines and first-mention questions can be scoped to a resolved person, organization, place, product or event, under any of its names.
- `entity_report` and `forget_entity` answer access and erasure requests.
- The consolidator and contradiction detector ask a robot about fewer pairs.
- Relationship edges exist between memories that share entities but no tags.

### Negative

- One more LLM call per new memory when extraction is enabled.
- With `exact` resolution, duplicates exist until the curator team or a person merges them; until then an answer about one name does not cover the other. The curator does not find acronyms, nicknames, names made of initials only, or misspellings that are neither contained in the other name nor above its trigram threshold, so some duplicates are left for a person. Its pair query is quadratic in the entities of one type (about 0.5 s at 1,000, 4.6 s at 3,000).
- Every entity read joins `nodes` and expands families with a recursive query.
- Mentions linked by hand cannot be told from extracted ones, so a rebuild replaces both.

### Neutral

- Extraction is opt-in. With it off, the tables stay empty unless a caller links entities, and nothing else changes.
- `entity_curator` is in the default team list. With no entities it costs one query per cycle.
- An entity with no active mentions keeps its row. It is listed only with `unmentioned: true`, and `delete_entity` removes it.

## Alternatives Considered

- **Entities as tags** (`person:alice-chen`): one tag per person would swamp the ontology, and tags have no aliases, no merge and no mention offsets.
- **One combined prompt for tags and entities**: one call fewer, but one failure loses both, and the two could not use different providers or be retried apart.
- **Rewriting `node_entities.entity_id` on merge**: simpler reads, but a merge could not be undone without a log of what was rewritten.
- **Stored counters and dates on `entities`**: cheaper reads, but they drift on soft delete, restore and purge, and need triggers or repair jobs.
- **`auto` resolution by default**: fewer duplicates at first, but irreversible picks made by a small model at write time.
- **An LLM call to find entities in a recall query**: better at paraphrase, but it would put an LLM on the recall path.
- **An extraction call per proposition**: more complete for propositions that name something the source did not, at several times the LLM cost.

## Deferred

- **Entity priority in working memory and LLM-written entity briefs.** The issue words them as possibilities. They need a design of their own.
- **Entity embeddings.** To be reconsidered if name, alias and trigram matching prove insufficient.
- **Typed relations between entities** (an `entity_links` table for "works at", "located in"). `related_entities` reports co-occurrence only.
- **An HTTP NER endpoint as an extractor option.** The extractor is a Ruby callable, which can call HTTP itself.

## Known limits

Left as they are until there is real data to tune against:

- Every node that mentions a query-named entity gets the same hybrid boost, so a hit from the entity source alone can outrank a weak hit from one other source.
- The consolidator and the contradiction detector clear pairs whose entities differ. Two nodes naming duplicates that are not merged yet ("Alice Chen", "A. Chen") are cleared and not looked at again after the entities merge.
- A robot case that keeps failing is retried first in every cycle, as in all teams.
- Entity-filtered vector recall may return fewer rows than `limit`, because the filter applies after the HNSW limit. Not measured.
- The default `fuzzy_threshold` of 0.8 misses one-letter typos in short names (about 0.75).

## References

- [Named Entities guide](../../../docs/guides/entities.md)
- [NER implementation decision log](../../reviews/ner-implementation-decisions.md)
- [ADR-016: Async Embedding and Tag Generation](016-async-embedding-and-tag-generation.md)
- [ADR-018: Memory Timelines and Node Links](018-memory-timelines-and-node-links.md)
- [ADR-019: Epistemic Status, Evidence and Confidence](019-epistemic-status.md)
