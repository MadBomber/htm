# ADR-021: Typed Entity Relations from Propositions

**Status**: Proposed

**Date**: 2026-12-06

**Decision Makers**: Dewayne VanHoozer

---

## Context

HTM records three things about what its memories say:

- **Topics**: hierarchical tags. A node carries its most specific tags, and the levels above are implied by the name. This is a taxonomy: its only relations are "is about" and "is under".
- **Entities** (ADR-020): the people, organizations, locations, products and events a node mentions, resolved to one identity each.
- **Edges between memories**: nearest neighbors by embedding, shared entities, and provenance links (`node_links`).

None of these says how two entities are related. `related_entities` reports co-occurrence: Alice Chen and Globex are mentioned in the same memories. It cannot say that Alice Chen works for Globex, that she left in 2025, or which memory says so. ADR-020 deferred this ("typed relations between entities").

The facts are already in memory, as prose. Proposition extraction turns each memory into single-fact statements written with full names and their dates and qualifiers ("Neil Armstrong walked on the Moon in 1969"). A proposition is close to a subject, a relation and an object. What is missing is the structured form: which entity, which relation, which entity.

Two results from the tag system shape this design:

- Tags coined freely by an LLM, one node at a time, did not converge. In the development database 58% of the tags in use were on exactly one node. A relation vocabulary coined the same way would fragment the same way ("works_for", "employed_by", "is_employee_of").
- Every derived structure that was counted or rewritten in place (ancestor tag links, tag co-occurrence edges) had to be removed or rebuilt later. Structures computed from active nodes (entity mention counts, ADR-020) did not.

## Decision

1. **One table, `entity_relations`, holding statements.** A row says that one node states one relation: `node_id`, `subject_entity_id`, `predicate`, `object_entity_id`, `confidence`, `created_at`; unique on all four of node, subject, predicate and object. A row is to a relation what a `node_entities` row is to an entity: a mention, with its evidence.
2. **A fact is read, not stored.** "Alice Chen works for Globex" is the set of statements with that subject, predicate and object on active nodes. How many memories state it, when it was first and last stated, and how confident HTM is are computed at read time.
3. **Time, status and deletion come from the stating node.** A statement is valid when its node is valid (`valid_from`, `valid_until`, ADR-017), happened when its node happened, has its node's epistemic status (ADR-019), disappears when the node is soft-deleted and returns on `restore`. A superseded memory retires its statements with it (ADR-018). `entity_relations` has no dates and no `deleted_at` of its own.
4. **Both ends are entities the node already mentions.** The extractor is given the node's resolved entities and may only relate two of them. It never creates an entity. A node that mentions fewer than two distinct entities gets no LLM call.
5. **Predicates come from a configured vocabulary.** Each entry has a name in snake_case, the entity types allowed as subject and as object, and a one-line meaning. The bundled list is small (`works_for`, `member_of`, `part_of`, `located_in`, `founded`, `created`, `owns`, `participated_in`, `acquired`, `succeeded`); `relation.custom_predicates` adds entries, as `entity.custom_types` adds types. The extractor picks from the list or reports nothing. A predicate not in the list, or one whose subject or object has the wrong type, is dropped in Ruby.
6. **One LLM call per source node, covering its propositions.** `HTM::Jobs::GenerateRelationsJob` runs after a source's propositions have inherited its entities (`HTM::EntityPropagation`). It sends the propositions that mention two or more entities, numbered, with the entity list and the vocabulary, and stores each returned relation against the proposition that states it. A node with no propositions is sent as its own single statement.
7. **A service and a job of their own**, as for the other enrichments (ADR-016): `HTM::RelationService` behind a circuit breaker, `config.relation_extractor` to replace the LLM, a failure that never fails `remember`, and a stamp in `metadata.enrichment.relations` on examined nodes.
8. **Off by default.** The config section is `relation` (`HTM_RELATION__ENABLED`); provider and model fall back to the tag settings. It requires `entity.enabled`.
9. **Entity merges rewrite nothing.** `subject_entity_id` and `object_entity_id` are the entities as resolved when the statement was written. Readers use entity families, so a merge joins the relations of both entities and an unmerge separates them again.
10. **API**: `htm.relations(entity, predicate: nil, direction: :both, as_of: nil, timeframe: nil)` returns facts with their statements; `related_entities` takes `predicate:`; `entity_report` includes relations. CLI: `htm entities relations NAME`, `htm entities rebuild_relations`, `htm enrich process_relations`. MCP: an `entity_relations` tool. `htm entities graph` draws relations as labeled edges.

## Design choices

### Storage

- **Statements, not deduplicated facts.** A fact table would need counters, first and last dates and a validity span, all of which drift when nodes are forgotten, restored or superseded. ADR-020 made the same choice for mentions, and it is the reason entity counts never needed repair.
- **The evidence is the proposition, not the source chunk.** A proposition states one fact, so a relation points at the sentence that says it. The source is one `derived_from` link away.
- **Bitemporal relations at no cost.** "Where did Alice work at the end of 2024?" is `relations("Alice Chen", predicate: :works_for, as_of: "2024-12-31")`, answered by the same node filters recall uses (`HTM::SearchFilters`).
- **Predicates are open strings, checked against configuration when written** and not by a CHECK constraint, like entity types. Removing a predicate from the configuration does not invalidate stored statements.
- **One direction per predicate.** The vocabulary fixes it by type (`works_for`: person to organization). There are no inverse rows; `direction:` reads the same rows from the other end.
- **No new edge in `node_relationships`.** That table relates memories. A relation is between entities and is drawn in the entity graph.

### Extraction

- **A closed vocabulary by default.** This is the lesson of the tag singletons. A list the model must choose from converges by construction, and the type check on both ends is a cheap guard against invented relations, as "the mention's text must be in the content" is for entities.
- **Entities are closed too.** Relating only entities the node already mentions keeps resolution in one place (`HTM::EntityResolver`) and means a relation can never create a duplicate identity.
- **Batched by source.** In the development database there are about 35 propositions per source (5,547 propositions from 156 other nodes). One call per proposition would multiply LLM cost by that factor. The batch is capped (`relation.batch_size`), because small local models degrade with long prompts.
- **A separate call, not a wider proposition prompt.** Asking the proposition extractor for triples would save a call, but entities are not resolved when it runs, and one failure would lose both results.

### Retrieval

- **Recall is not changed at first.** Relations answer entity questions through `relations` and the report. Whether they should add a source to hybrid search is left until there is data.

## Rationale

The design reuses what ADR-020 established: write what a memory says as rows that point at the memory, never rewrite them, and compute everything else from active nodes. That makes every automatic decision reversible (delete the statements of a node and extract again) and keeps relations consistent with forgetting, restoring, superseding and merging without any maintenance code.

Building on propositions puts the expensive, error-prone step (reading prose) where the prose is simplest. A sentence with one fact, full names and its own date gives a small model the best chance of returning the right two entities and one predicate.

## Consequences

### Positive

- Entity questions get exact answers with their evidence: who works for whom, what is part of what, where something is located, and when that was true.
- `related_entities` can tell "mentioned together" from "related as".
- The entity graph becomes a knowledge graph in the usual sense: typed, directed edges between resolved things, each traceable to a sentence.

### Negative

- One more LLM call per source node when enabled, on top of entity extraction, which it requires.
- Relations exist only between entity types HTM extracts. A scientific corpus (genes, pathways, cell types) yields little until custom entity types and predicates are configured for it.
- A closed vocabulary misses relations nobody listed. Nothing is recorded for them, so they cannot be found later without extracting again.
- Objects that are not entities (a date, an amount, a version number) cannot be related. Those facts stay in prose.
- Reads join `nodes` and expand entity families, as every entity read does.

### Neutral

- With `relation.enabled` off, the table stays empty and nothing else changes.
- A relation stated by one memory and denied by another yields two facts. Nothing reconciles them yet.

## Alternatives Considered

- **Open predicates, normalized later by a robot team** (as `tag_curator` does for tags): finds relations nobody anticipated, but the tag data shows free coinage does not converge, and every reader would have to cope with synonyms until the team catches up. Offered as an option (`relation.open_predicates`) only if the closed list proves too narrow.
- **Extracting from source nodes instead of propositions**: fewer statements to read, but long text with pronouns and several facts per sentence is where small models fail, and the evidence would be a whole chunk.
- **One call per proposition**: simplest, at about 35 times the calls.
- **Triples in the proposition prompt**: one call fewer, but no resolved entities at that point and coupled failures.
- **Reusing `node_links` or `node_relationships`**: both relate nodes. Entities would have to be faked as nodes.
- **A deduplicated fact table with counters**: cheaper reads, with the drift and repair problems described above.
- **A graph database or an RDF store**: a second system to run and keep consistent with PostgreSQL (ADR-001) for what is, at this size, two indexed columns.

## Deferred

- **Literal objects** (dates, amounts, versions) as attributes of an entity.
- **Single-valued predicates** (`lives_in`, `works_for` at one time) feeding the contradiction detector, so a new statement can supersede an old one.
- **Relations as a source of hybrid search or of memory-to-memory edges.**
- **Inference** (if A is part of B and B is located in C, then A is located in C). This is what would make the structure an ontology and not only a knowledge graph.
- **Corpus-derived predicates**: proposing vocabulary entries from the verbs that most often connect two entity types.

## To validate before accepting

Entity extraction has not been run on the development database, so none of this is measured:

- **Yield.** What share of propositions mention two or more entities, and what share of those state a relation in the vocabulary. If it is small, the feature costs more than it returns.
- **Accuracy on the default model.** Whether `google/gemma-3-4b` returns the right pair and predicate from a batch of numbered propositions, and at what batch size it degrades.
- **The bundled vocabulary.** Whether ten predicates cover a general corpus, checked against a hand-labeled sample.

## References

- [ADR-016: Async Embedding and Tag Generation](016-async-embedding-and-tag-generation.md)
- [ADR-017: Bitemporal Event Time](017-bitemporal-event-time.md)
- [ADR-018: Memory Timelines and Node Links](018-memory-timelines-and-node-links.md)
- [ADR-019: Epistemic Status, Evidence and Confidence](019-epistemic-status.md)
- [ADR-020: Named Entity Recognition and Resolution](020-named-entity-recognition.md)
