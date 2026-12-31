# ADR-023: Namespaces and Sessions

**Status**: Proposed

**Date**: 2026-12-24

**Decision Makers**: Dewayne VanHoozer

**Issue**: [#141](https://github.com/MadBomber/htm/issues/141)

---

## Context

ADR-004 has all robots share one memory. That suits one person with several robots. An application that serves many customers from one database needs the opposite between customers: a recall for one must never return a memory of another. Until now that took a database per customer, or a `metadata` filter that every call had to remember and that deduplication, tags, entities, the relationship walk and the background teams ignored.

A leak is the failure that matters. The library writes some 25 SQL statements as text, besides the models, and more are added with every feature. A design that depends on each of them passing a parameter along will fail in the one that is forgotten, and silently.

## Decision

1. **A namespace is a hard boundary.** Every memory belongs to exactly one, `default` unless told otherwise. Within a namespace ADR-004 still holds: all its robots share it.
2. **The current namespace is ambient.** `HTM::Namespace` keeps it in fiber storage, which child fibers and threads inherit. `HTM.new(namespace:)` fixes it for an instance, every public method of which runs in it. Outside any instance it is `HTM.config.namespace`.
3. **The models are limited by default.** Their datasets carry a condition that is evaluated when the SQL is made. `with_deleted` and `unfiltered` keep it. A loaded object stays in the namespace it came from.
4. **SQL written as text fails closed.** It marks its tables with `IN_NAMESPACE(alias)`, which `HTM::Namespace.fetch` replaces. PostgreSQL has no such function, so a statement sent another way raises an error and returns nothing.
5. **`nodes`, `tags`, `entities`, `file_sources`, `robots` and `recall_logs` have a `namespace` column.** Join tables have none: a row belongs to the namespace of its node or entity, and their models are limited through it. SQL written as text joins an end that has the column.
6. **The unique indexes gain the namespace** as their first column, so content, tags, entity names and files are unique within a namespace.
7. **Imported vocabularies and authorities are shared.** They are published reference data and hold nothing a user said. The tags and entities made from them belong to a namespace.
8. **Only `recall(namespace:)` reads another namespace**, by one name, a list, or `:all`, always explicit. Writes go to one.
9. **A session is a label**: `nodes.session_id`, `HTM.new(session:)`, `remember(session:)`, `recall(session:)` and `session_nodes(id)`. It limits a read only when that read names it.

## Design choices

- **Robots belong to a namespace.** Working memory is stored per robot in `robot_nodes`. If one robot row served two namespaces, restoring its working memory would carry memories across.
- **Robot groups are per namespace**, and their notification channel includes a digest of the name outside `default`. Two groups of one name would otherwise clear each other's working memory.
- **Jobs take the namespace from the memory.** Their arguments do not change, so jobs queued before an upgrade run, and a job cannot be queued with the wrong one.
- **A purge covers one namespace**, like every other write. One purge for the whole table would let the retention period of one customer delete the memories of another. An installation that wants one period runs it for each name in `HTM.namespaces`.
- **Forgetting follows no link out of the namespace.** A source elsewhere neither keeps a proposition alive nor takes it along, and no statement count elsewhere changes. HTM makes no such links; the rule covers rows written by other means.
- **The lock on a text includes the namespace; the merge lock does not.** Two namespaces store the same text without waiting for each other. Merges and forgets take one lock for the database, as before, always before the lock on a text (`HTM::NodeMerge.lock_shared`).
- **Nothing is prepended.** Methods are wrapped by replacing them, and jobs enter their namespace themselves. A test tool that stubs a method aliases it in the class; with a prepended wrapper it leaves a method that calls itself without end, in the tests of every application.
- **Names are restricted** to letters, digits and `_ . @ / + -`, because they enter SQL text.
- **A repeated memory keeps its first session.** A node has one session; the alternative is a join table, for a grouping that is meant to be loose.
- **Pruning the recall log counts all namespaces.** `recall_log.max_rows` bounds the table.
- **No index on `nodes(namespace)` alone.** The unique index on `(namespace, content_hash)` serves, and each index on `nodes` costs at every write.

## Consequences

### Positive

- One database can serve many customers.
- A new query on a model is limited without anyone thinking of it, and a new text query without a marker is found by the test that reads every logged statement.

### Negative

- Ambient state is less visible than a parameter. Reading a method does not show which namespace it runs in.
- The boundary is in the library. SQL of an application, a console and tools with the credentials see every row.
- `HTM.instance_method(:recall)` is the wrapper; `HTM::Namespace::Bound.original(HTM, :recall)` has the keywords.
- A public method that an application redefines by reopening `HTM` is no longer run in the namespace of the instance. A module it prepends is.
- A shared document has to be stored once and read with `recall(namespace: [own, "shared"])`. Its entities and tags are not joined with those of the reader.
- Robot teams have to be run for each namespace.

### Neutral

- With nothing configured, everything is in `default` and the public API behaves as before.

## Measurements

On synthetic data (100,000 memories of about 300 characters with 256-dimension embeddings, 3,000 tags, 10,000 entities), PostgreSQL on an M2 Max, no query cache:

| | Before | After |
|---|---|---|
| Migration `00023` | | 0.3 s |
| Hybrid recall, median | 2,281 ms | 2,287 ms |
| Vector recall, median | 5.3 ms | 5.9 ms |
| Full-text recall, median | 2,120 ms | 2,125 ms |

This was before migration `00025`; most of the hybrid and full-text time was the comparison of the query with every memory, which that migration replaced.

With the trigram index of migration `00025` (100,000 memories, medians of whole recalls with misspelt queries):

| Namespace | Full-text | Hybrid | Vector |
|---|---|---|---|
| 87,450 memories | 92 ms | 284 ms | 7 ms |
| 10,000 | 92 ms | 190 ms | 10 ms |
| 2,000 | 90 ms | 97 ms | 17 ms |
| 500 | 18 ms | 55 ms | 9 ms |
| 50 | 8 ms | 19 ms | 6 ms |

The index scan ordered by `<->` does not walk the whole index for such a query. For the nearest 20 it passed over about 1,000 memories of other namespaces at 2,000, and for the nearest 100 about 5,000 (84 and 93 ms for the fuzzy part alone; 82 and 88 ms in the largest namespace). At 500 and below PostgreSQL reads the namespace's rows and sorts them. The fuzzy matches were the same as those of a comparison with every memory. A query that shares no three-letter sequence with most memories does walk the whole index: 145 ms at 2,000, against 2 s in the largest namespace and 2.2 s without namespaces.

`forget` of one memory with three propositions takes about 9 ms instead of 7, for good about 5 ms instead of 2, because both ends of each link are checked. Forgetting 1,000 at once (5 s) and purging 4,000 (0.1 s) take about as long as before.

Whole calls on 4,000 memories with 768-dimension embeddings, lowest and highest median of four runs each, before and after alternated on a machine with other work:

| | Before | After |
|---|---|---|
| `recall`, full-text | 4.1-13.6 ms | 4.5-7.3 ms |
| `recall`, vector | 20.6-24.0 ms | 20.2-22.7 ms |
| `recall`, hybrid | 135-150 ms | 133-145 ms |
| `remember`, without LLM calls | 41.9-46.2 ms | 43.0-47.8 ms |

`remember` is 1 to 2 ms slower on average, within the spread of the runs. In these runs every access-count update stayed on its page (HOT), so recalls added nothing to the vector index. In two earlier runs after the change some did not (668 of 3,960 and 3,548 of 3,620 were HOT); the cause was not found, and it did not come back.

An HNSW index finds the nearest rows first and filters afterwards, so a small namespace in a large table could get too few results. With namespaces of 50, 500, 2,000 and 10,000 memories spread over the 100,000, every search for 20 or 300 returned all it was asked for, or all there were. Up to 2,000 PostgreSQL chose to sort the namespace's rows, which is exact (5 to 30 ms). From 10,000 it used the vector index: the nearest 20 were all found, and 78% of the nearest 300. Forced to use the vector index for the namespace of 500, it returned 84 to 114 of 300. The planner avoids that at this size; much larger tables were not measured. Raising `hnsw.max_scan_tuples` and `hnsw.scan_mem_multiplier` would cure it (447 ms), and is left alone until it is needed.

## Alternatives considered

- **A parameter through every method.** Visible, but about a hundred signatures change, and a forgotten one leaks.
- **PostgreSQL row-level security.** The database would enforce it, which is stronger. The owner of a table bypasses it unless forced, HTM normally connects as the owner, and every pooled connection would need a `SET` before each use. It can be added on top of the column later.
- **A schema or database per namespace.** Works today with `database.name`, and stays the answer when the boundary must hold against faulty application code. It means migrations, pools and vector indexes per customer.
- **A trigger that refuses a link between namespaces.** No path in the library makes one, and the readers check both ends. It would cost a lookup for each of the many relationship rows.
- **`metadata` filters.** Do not reach deduplication, tags, entities or the teams.

## References

- [ADR-004: Multi-Robot Shared Memory](../../../docs/architecture/adrs/004-hive-mind.md)
- [ADR-008: Robot Identification](../../../docs/architecture/adrs/008-robot-identification.md)
- [ADR-020: Named Entity Recognition and Resolution](020-named-entity-recognition.md)
- [ADR-022: Domain Profiles](022-domain-profiles.md)
