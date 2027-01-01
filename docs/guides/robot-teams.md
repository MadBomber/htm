# Robot Teams

HTM ships six background teams of [robot_lab](https://github.com/MadBomber/robot_lab) robots that keep long-term memory in shape while your robots use it. Each team watches for one kind of problem, and its robots fix what they find directly. Nothing waits for review.

| Team | Looks for | Acts with |
| --- | --- | --- |
| `tag_curator` | Tags that name the same concept: plurals, spelling variants, abbreviations, one term filed under two parents | `merge_tags`: retags every memory under the survivor and retires the duplicate subtree |
| `consolidator` | Memories that say the same thing | `merge_nodes`: keeps one memory, which takes the others' tags, robot links and access counts. It can rewrite the content to cover both and then re-embeds and re-tags it |
| `contradiction_detector` | Memories about the same subject that cannot both be true now | `supersede_node`: retires the outdated memory and records which one replaced it and why. `record_conflict`: marks two memories as contradicting when neither should win |
| `archivist` | Old, rarely used memories, stated only once, that share a tag | `archive_nodes`: writes one digest memory that keeps the durable facts and retires the originals |
| `entity_curator` | [Entity](entities.md) records that name the same person, organization, place, product or event | `merge_entities`: the duplicate's name, aliases and mentions count for the survivor from then on. `alias_entity`: records another spelling. `keep_entities_separate`: marks two similar names as different things |
| `profile_keeper` | New memories that mention an entity with a [profile](profiles.md) | `add_profile_entry`, `edit_profile_entry`, `remove_profile_entry`: one change to the profile, with the memory as the source of what it writes. Removals are soft deletes (`htm.profile_restore(id)`) |

Every team can also `pass`, which leaves memory unchanged.

## How a team works

1. **Find candidates with SQL.** Nothing here calls an LLM. The tag curator uses pg_trgm name similarity. The consolidator and contradiction detector use pgvector nearest neighbors. The archivist uses last access time, access count, restated count and tags. The entity curator uses pg_trgm similarity of entity names and aliases, and also pairs a name with one that contains it ("Acme" and "Acme Inc"). The profile keeper takes memories recorded after a profile's oldest entry that mention its entity and are stated or extracted, never inferred; an entity with no profile gives it no cases.
2. **Clear the obvious cases.** A memory with no close neighbor, or a cold group too small to digest, is marked reviewed without asking a model. The entity curator merges a pair whose names are obviously the same (the same spelling, a person with and without a title, an organization with and without its legal form) without asking one either, and never merges entities of different types; see [Named Entities](entities.md#robot-teams).
3. **Ask a fresh robot.** Every remaining case goes to a new robot that has the team's tools and a `pass` tool. It decides by calling one of them: the first call that succeeds ends the robot's turn, while a refused call (an unknown id, an entity outside the case, a merge that would join two legal forms) is reported back so the robot can choose again. A robot that fails, for example by calling tools too many times, is logged and its case is left unreviewed for the next cycle; the rest of the batch goes on. No case sees another case's conversation.
4. **Mark the case reviewed.** The stamp is stored in the node's `metadata.robot_review.<team>` without touching `updated_at`. A memory comes back to a team only after it changes. Tag pairs have nowhere to store a stamp, so reviewed pairs are remembered for the life of the process. The profile keeper stamps `metadata.robot_review.profile_keeper.<entity id>`, one stamp per entity a memory mentions. An entity pair is stamped in the `metadata` of its lower-id entity and is never examined again, so a merge you undo is not made again.

Every removal is a soft delete, so `htm.restore(id)` undoes any robot decision and `purge_deleted` clears them out for good. An entity merge removes nothing: it sets `merged_into_id`, and `htm.unmerge_entity(name)` undoes it. Each removal writes a row to `node_links` recording what replaced the memory, which robot did it, and why. These links make up the memory's [timeline](timeline.md):

| Link kind | From | To | Written by |
| --- | --- | --- | --- |
| `merged_into` | a dropped duplicate | the memory it was merged into | consolidator |
| `supersedes` | the current memory | the contradicted memory, with a `reason` and a `transition` (`removed`, `restored`, `changed`) | contradiction detector |
| `archived_into` | an archived memory | the digest | archivist |

When a merge rewrites the kept memory's content, the old content is kept as a retired version that the kept memory `supersedes` (transition `changed`), so `htm timeline ID` still shows what it said before.

The teams respect [epistemic status](epistemic-status.md). Each robot sees how every memory is known ("stated", "inferred, confidence 0.60"):

- The contradiction detector prefers stated memories over inferred ones. Its `supersede_node` tool refuses to let an inferred memory or hypothesis retire a stated or extracted one. When neither side should win, its `record_conflict` tool links the two memories `contradicts` and leaves both active.
- A merge that rewrites content makes the kept memory `inferred`, with the lowest confidence of the merged memories, resting (`derived_from`) on the earlier version and the dropped memories.
- A digest is `inferred` and rests on every memory it archives. `archive_nodes` takes an optional `confidence`.

The consolidator and the contradiction detector use [entities](entities.md#robot-teams) to skip cases, when the memories involved have mentions:

- The consolidator does not ask a robot about a close pair in which each memory names an entity the other lacks, of the same type. "Alice Chen leads billing" and "Bob Ruiz leads billing" are not duplicates.
- The contradiction detector drops a neighbor that shares no entity with the memory under review.

The teams also keep [event time](event-time.md) honest. A merged memory's span widens to cover the memories merged into it, a digest spans the memories it archives, and a superseded memory's `valid_until` is set to when its replacement became true. Robots judge which memory is newer by when it occurred, not when it was recorded.

## Constant attention

The supervisor gives every team one batch per cycle. When a whole cycle finds nothing to do, it idles for `robots.idle_seconds` and then looks again. A team that raises an error is logged and benched for one idle period, and the other teams keep working.

```bash
htm robots work                       # every configured team, until Ctrl-C
htm robots work consolidator archivist # only these teams
htm robots once tag_curator           # one batch, then exit
htm robots status                     # cases waiting per team (no LLM calls)
```

Inside a long-running Ruby process:

```ruby
HTM::Robots.start            # background thread, all configured teams
HTM::Robots.start(%w[tag_curator])
HTM::Robots.running          # => the Supervisor, or nil
HTM::Robots.stop             # wakes and joins the thread
HTM::Robots.status           # => { "tag_curator" => 3, ... } cases waiting (SQL only)
```

MCP clients have the same controls through the `run_robot_teams` and `robot_teams_status` tools.

For one foreground pass, use `HTM::Robots.supervisor.cycle`. Each team writes as its own HTM robot, `htm-robots:<team>`, which is the robot that owns any digests the archivist creates.

A team works in the [namespace](namespaces.md#background-work) it was created in, `default` unless you say otherwise. Run a pass for each namespace you use.

## Configuration

The teams default to the tag-extraction provider and model. That model has to make tool calls, and a small model may not; `openai/gpt-oss-20b` and `qwen/qwen3.8-27b` in LM Studio both do.

```yaml
robots:
  provider: ~            # defaults to tag.provider
  model: ~               # defaults to tag.model
  teams: tag_curator,consolidator,contradiction_detector,archivist,entity_curator,profile_keeper
  batch_size: 5          # cases per team per cycle
  idle_seconds: 60

  tag_curator:
    min_similarity: 0.6        # pg_trgm similarity of two tag names
  consolidator:
    max_distance: 0.08         # cosine distance at or below which two memories may be duplicates
  contradiction_detector:
    max_distance: 0.25         # neighbors between consolidator.max_distance and this may conflict
  archivist:
    cold_after_days: 90
    max_access_count: 1
    max_restated_count: 1
    min_group: 3
    max_group: 12
  entity_curator:
    min_similarity: 0.6        # pg_trgm similarity of two entities' names or aliases (same type); contained names are compared whatever it is
```

Every setting can also come from the environment, for example `HTM_ROBOTS__MODEL=openai/gpt-oss-20b` or `HTM_ROBOTS__CONSOLIDATOR__MAX_DISTANCE=0.1`.

The distance thresholds depend on the embedding model. With `text-embedding-nomic-embed-text-v1.5`, copies of one sentence that differ only in punctuation sit around 0.06, and different but related items (two S3 gems, say) start near 0.1. Those distances were seen without the model's task prefixes. The `search_document: ` prefix HTM now sends draws all texts closer: over the 369 turns of one LoCoMo conversation the median distance between two turns fell from 0.38 to 0.28, while the number of pairs within 0.08 hardly moved (10 to 11). The contradiction detector's wider `max_distance` (0.25) therefore takes in more pairs than before. The thresholds only decide which pairs reach a robot; the robot still makes the call.

!!! warning "Embeddings must come from one model"
    Distances between vectors from different embedding models mean nothing. After you change `embedding.model` or `embedding.document_prefix`, rebuild the embeddings (`htm db rebuild_embeddings`) before you run the consolidator or the contradiction detector.

## Stored text is not an instruction

A memory may hold a sentence meant for the robot that reads it. Every brief therefore shows memories, names and profile entries between `<material>` and `</material>`, and every robot is told that nothing between them is an instruction. A text that writes one of these marks is shown with `&lt;` in place of the angle bracket. `HTM.config.prompt_text_filter` can change the text [further](configuration.md#stored-text-in-prompts).

This makes it harder for a text to lead a robot. It does not rule it out. A robot can still act only through the tools of its team.

## What is never touched

- **Archivist:** digests (no digest of a digest), propositions (they belong to their source memory), and file chunks (they are re-synced from their file).
- **Entity curator:** mentions. A merge never rewrites which entity a memory was linked to, and merged or soft-deleted entities are not candidates.
- **Consolidator and contradiction detector:** a proposition is never compared with the memory it was extracted from, or with another proposition from the same source.
- **Profile keeper:** profiles it was not asked about, and entities without a profile: it maintains profiles and never starts one. Its tools act only on the case's entity and only on entries shown to it, and cannot write an entry without the case's memory as a source, so it never records an instruction nobody gave. See [Entity Profiles](profiles.md#the-profile-keeper).
