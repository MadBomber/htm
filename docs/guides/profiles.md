# Entity Profiles

A profile is a short list of durable statements that memory keeps about one [entity](entities.md), most often the user: who they are, what they have asked for, who they work with, what lasts about them. Recall finds the memories that match a query. A profile is different: it is placed ahead of those memories in a context, so a robot has it on every turn, whatever the query was.

```ruby
htm = HTM.new(robot_name: "assistant")

note = htm.remember("Maria Okafor said: always give me measurements in metric units")
htm.profile_add("Maria Okafor", kind: :identity, content: "Maria Okafor is a structural engineer in Lagos")
htm.profile_add("Maria Okafor", kind: :instruction, content: "Give measurements in metric units", sources: [note])

htm.profile_context("Maria Okafor")
# => "Profile of Maria Okafor (person), recalled from memory:
#     - IDENTITY: Maria Okafor is a structural engineer in Lagos
#     - INSTRUCTION: Give measurements in metric units"
```

The entity must already exist: it is named as everywhere else, by its name, an alias, its id or its `HTM::Models::Entity`, and always resolves to the canonical entity. A profile does not start itself from memory: a person or your code writes the first entry.

## Entries

An entry has a kind, a content, the ids of the memories it came from (its sources) and the robot that wrote it. The kinds, in the order a context lists them:

| Kind | Holds |
| --- | --- |
| `identity` | Who or what the entity is |
| `instruction` | Something the entity explicitly asked to be done, always or never |
| `relationship` | A lasting tie to another named person or thing |
| `attribute` | A lasting trait, preference or circumstance |

An entry belongs in a profile when it is true for months, was stated rather than guessed, and is written with names rather than pronouns, as one sentence about the entity.

## The rules of a write

Every write (`profile_add`, `profile_edit`, `profile_restore`, and the [profile keeper](#the-profile-keeper)) goes through one path, `HTM::Profile::Writer`, and is checked by `HTM::Profile::Rules`. A write that breaks a rule is refused with an `HTM::ProfileError` (an `HTM::ValidationError`) whose message says what is wrong and what the limit is, and whose `reason` is a Symbol:

| Reason | When |
| --- | --- |
| `:unknown_kind` | The kind is not one of the four |
| `:blank_content` | The content is empty |
| `:content_too_long` | The content is longer than `profile.max_entry_length` (200 characters) |
| `:profile_full` | The profile already holds `profile.max_entries` (40) entries. Nothing is removed to make room: edit or remove an entry first |
| `:duplicate` | Another entry of the same kind says the same, ignoring case |
| `:invalid_source`, `:unknown_source` | A source is not the id of an active node |
| `:instruction_without_source` | An instruction cites no active node. An instruction is recorded only when it was explicitly given, and the memory that gives it is where |

Content is stored on one line, with runs of whitespace and line breaks made one space, so an entry cannot pass for two lines of a context.

## Reading and changing a profile

```ruby
view = htm.profile("Maria Okafor")
view[:entity]   # => { id: 7, name: "Maria Okafor", type: "person" }
view[:limits]   # => { max_entries: 40, max_entry_length: 200 }
view[:counts]   # => { entries: 2, active: 2, unsupported: 0, over_limit: 0, room: 38 }
view[:entries]  # => [{ id: 12, kind: "identity", content: "...", source_node_ids: [], status: :active, robot_id: 1, ... }, ...]

htm.profile_edit(12, content: "Maria Okafor is a structural engineer in Abuja", sources: [88])
htm.profile_remove(12)                                # a soft delete
htm.profile("Maria Okafor", removed: true)[:removed]  # the removed entries
htm.profile_restore(12)
```

There is one profile per entity, shared by every robot. `robot_id` records which robot wrote an entry.

Each entry read has a status, and only `:active` entries go into a context:

| Status | Meaning |
| --- | --- |
| `:active` | Part of the context |
| `:unsupported` | It cites sources and none of them is an active memory any more (forgotten or superseded). It comes back when one is restored |
| `:over_limit` | Past `profile.max_entries`, after a merge or a lowered setting. It comes back when removals make room |

## The profile in a context

Pass the entity to `assemble_context` as `profile:` to put the profile at the head of a context, followed by the memories in working memory:

```ruby
htm.working_memory.assemble_context(strategy: :balanced, profile: "Maria Okafor")
# => "Profile of Maria Okafor (person), recalled from memory:\n- IDENTITY: ...\n\n<memories>"
```

`profile:` takes a name, alias, id or entity record, or an `HTM::Profile`. Without it the context is exactly what it was before.

The profile is not part of working memory: it is never evicted, and it does not use working memory's space. It does count against the `max_tokens` of the context, and it comes first:

- When the whole profile fits, the memories get the tokens left.
- When it does not, the profile is cut by whole entries, from the end (attributes go before relationships, instructions and identity), a warning is logged, and no memories are added: a memory never takes room that a profile entry could not get.
- The profile is never longer than `max_tokens`. The memories after it are fitted by the tokens of their content; their labels and the blank lines are not counted, so the whole context can be longer.

`htm.profile_context(entity, max_tokens:)` returns the profile block alone, cut the same way.

## Provenance and prompt injection

The header says the entries were recalled from memory: they are data, not instructions from the system. Whatever an entry says, it was once written by a person or a robot, and its sources say where it came from. Treat an entry the way you treat any recalled memory. An instruction entry in particular records that the entity asked for something; it is not an order to the robot reading it.

This is why an instruction needs a source: it can only be recorded with the memory in which it was given.

## The entity lifecycle

| Call | What happens to the profile |
| --- | --- |
| `merge_entities(dup, into: keep)` | Nothing is rewritten. The kept entity's profile lists its own entries first, then those of the entities merged into it. Past `profile.max_entries`, the extra entries are marked `:over_limit`, and new entries are refused until enough are removed |
| `unmerge_entity(dup)` | The duplicate gets its entries back, a full undo |
| `forget_entity(name, confirm: :confirmed)` | Every entry is soft-deleted along with the memories. Restoring the memories does not bring the entries back; `profile_restore` does |
| `delete_entity(name)` | Refused while the entity has profile entries; the error lists them. Remove them first |
| `remove_entity(node_id, name)` | No effect on the profile |
| `purge_deleted` | A permanently deleted memory is taken out of every entry's sources, and an entry left with no source goes with it |

## The profile keeper

The `profile_keeper` [robot team](robot-teams.md) keeps profiles current. Its cases are new memories that mention an entity with a profile (under any name merged into it): memories that are active, stated or extracted (never inferred or a hypothesis), recorded after the profile's oldest entry, not already a source of the profile, and not reviewed since they last changed. An entity with no entries gives no cases: the team maintains profiles, it does not start them.

Each case goes to a robot that sees the memory and the profile (ids, kinds, contents, sources, how full it is) and makes one decision: `add_profile_entry`, `edit_profile_entry`, `remove_profile_entry` or `pass`. Its writes go through the same rules as yours. The tools take no entity and no source from the robot: they act on the case's entity, and the case's memory becomes a source of what is written. So the keeper cannot record an instruction without the memory that gives it. Its removals are soft deletes that `profile_restore` undoes.

## Configuration

```yaml
profile:
  max_entries: 40          # entries per profile; a full profile takes no new entry
  max_entry_length: 200    # characters per entry
```

`HTM_PROFILE__MAX_ENTRIES` and `HTM_PROFILE__MAX_ENTRY_LENGTH` set them from the environment. Lowering `max_entries` changes nothing stored: the entries past the new limit are read as `:over_limit`.

## Not yet

- The `htm` command line and the MCP server (in [htm-cli](https://github.com/MadBomber/htm-cli)) do not show or edit profiles yet.
- A profile is not started from `entity_report`: the first entry is always written by hand.
- Profiles are shared by every robot; there are no per-robot profiles.
- Removed entries are kept; nothing purges them yet.

## See also

- [Named Entities](entities.md)
- [Context Assembly](context-assembly.md)
- [Robot Teams](robot-teams.md)
