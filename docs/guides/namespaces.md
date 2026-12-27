# Namespaces and Sessions

A **namespace** separates the memories of different customers, projects or users in one database. What is remembered in one is never found, linked, merged or changed from another. A **session** groups the memories of one conversation inside a namespace.

Without either, HTM works as it always has: everything is in the namespace `default` and all robots share it.

```ruby
htm = HTM.new(robot_name: "support", namespace: "customer-#{customer.id}", session: conversation.id)

htm.remember("The invoice address is 12 Elm Street")
htm.recall("invoice address")                      # only this customer's memories
htm.recall("invoice address", session: conversation.id)  # only this conversation's
```

## Namespaces

### Choosing one

- `HTM.new(namespace:)` sets the namespace of an instance. Everything the instance remembers goes there and everything it reads comes from there.
- `namespace` in the configuration (`HTM_NAMESPACE`) is used when `HTM.new` is given none. It defaults to `default`.
- `HTM.with_namespace("customer-42") { ... }` sets it for code that uses the models, `HTM::NodeView` or the robot teams directly. Threads and fibers started in the block inherit it.

A name starts with a letter or digit, holds only letters, digits and `_ . @ / + -`, and has at most 255 characters. `all` is reserved. A namespace needs no setup: it exists once something is stored in it. `HTM.namespaces` returns each name with its number of active memories.

### What belongs to a namespace

| Belongs to one namespace | Shared by all |
|--------------------------|---------------|
| Memories, with their embeddings, links, relationships and timelines | Imported vocabularies (`vocabulary_terms`) |
| Tags, including the tags made from a vocabulary | Entity authorities (`authority_records`) |
| Entities, aliases, identifiers and profiles | Configuration and the files of the domain profiles |
| Loaded files and their chunks | The connection pool |
| Robots, and with them their working memory | |
| The recall log | |
| Its [domain](#a-domain-of-its-own), if it is given one | |

So the same sentence remembered in two namespaces is two memories with their own counts, "Alice Chen" is one entity in each, and a file can be loaded into both. A robot name used in two namespaces is two robots.

A call that takes an id refuses the id of another namespace as if it did not exist: `HTM::NotFoundError`, or `HTM::ValidationError` for `supersedes:` and `evidence:`.

### A domain of its own

Namespaces can be about different things. `HTM::Domain.assign` gives one its own [domain profiles](domains.md#a-domain-for-each-namespace); all others keep those of the configuration:

```ruby
HTM::Domain.assign("down-syndrome", %w[biomedical])

HTM.new(namespace: "down-syndrome").remember(abstract)   # MeSH tags, genes and diseases
HTM.new(namespace: "diary").remember(entry)              # people and places
```

### Reading several

`recall(namespace:)` is the only call that reads another namespace, and only when asked:

```ruby
htm.recall("refund policy", namespace: ["customer-42", "shared"])
htm.recall("refund policy", namespace: "shared")
htm.recall("refund policy", namespace: :all, raw: true).map { it.values_at("namespace", "content") }
```

The list replaces the instance's own namespace, so name that one too if it should be read. With `raw: true` each result carries its `namespace`. What is found joins the instance's working memory. Nothing is written elsewhere except the access count of the memories found.

!!! warning
    Do not pass a value a user controls as `namespace:`. HTM checks that the name is well formed, not that the caller may read it. The same holds for `HTM.new(namespace:)`.

### Background work

Jobs read the namespace from the memory they work on, so queued jobs need nothing new. Jobs queued before an upgrade still run, and a job that is retried works in the same namespace.

A robot team works in the namespace it is created in. The supervisor run by one process covers one namespace; to cover all of them:

```ruby
HTM.namespaces.each_key do |name|
  HTM.with_namespace(name) { HTM::Robots.supervisor.cycle }
end
```

`HTM::RobotGroup.new(namespace:)` places every member in one namespace. Two groups with one name in two namespaces do not hear each other.

### Deleting one

There is no single call. To forget everything a customer said, soft-delete the memories and purge them:

```ruby
HTM.with_namespace("customer-42") { HTM::Models::Node.dataset.each { |node| node.soft_delete! } }
HTM.new(namespace: "customer-42").purge_deleted(older_than: Time.now, confirm: :confirmed)
```

`purge_deleted`, and `HTM::Models::Node.purge_deleted` with it, covers one namespace, so a scheduled purge has to run for each:

```ruby
HTM.namespaces.each_key do |name|
  HTM.with_namespace(name) { HTM::Models::Node.purge_deleted(older_than: Time.now - (90 * 86_400)) }
end
```

Tags, entities, profiles, file records and the recall log are not removed by either. `HTM::Domain.unassign("customer-42")` removes the domain it was given.

### What it does not protect against

The boundary is in the library, not in PostgreSQL. Code with the database credentials can read every row, and SQL you write yourself has to name the column. `HTM.db[:nodes]` is not limited; every model in `HTM::Models` is. Give tenants separate databases if a bug in the application must not be able to cross the boundary.

## Sessions

A session is a label, not a boundary. `HTM.new(session:)` puts it on everything the instance remembers, and `remember(session:)` overrides it for one call (`nil` for none).

```ruby
htm.session_nodes(conversation.id)          # its memories, in the order they were remembered
htm.recall("the address", session: "c-17")  # search one session
htm.recall("the address", session: %w[c-17 c-18])
```

- `recall` searches every session of the namespace unless `session:` is given, also when the instance has one.
- Content that was already stored keeps the session it was first remembered in. If it had none, it takes the new one.
- Propositions get the session of the memory they were extracted from. `recall(session:)` finds them; `session_nodes` leaves them out, since they repeat what the memories say.
- File chunks have no session.
- An id may hold any characters, up to 255.

## Upgrading

Migration `00023` puts every existing row in `default`. Run `htm db migrate`. Going back is refused while any other namespace holds rows, because their memories would become one memory.

The design is recorded in ADR-023 (`.architecture/decisions/adrs/023-namespaces.md`).
