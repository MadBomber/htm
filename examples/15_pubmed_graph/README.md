# PubMed Atlas

A local web application over the memory that demo 14 fills (`htm_pubmed`): the articles, the propositions taken from them, their entities, their tags and MeSH headings, and everything that joins them.

```bash
asgard examples pubmed          # demo 14: reads the feed into htm_pubmed
asgard examples pubmed_atlas    # then open http://127.0.0.1:4715
```

`--port N` picks another port. The first start needs the application's own gems: `bundle install` in this directory.

Search by meaning, hybrid search, the crew and the caretakers need the local models of the `qwen` setup (see [examples_helper.rb](../examples_helper.rb)) in LM Studio. Without them the rest still works, and the page says what is missing.

| View | What it shows | What it uses |
|---|---|---|
| Overview | The topics as a karyogram: a chromosome is a topic, a band an article | tags, entities, MeSH |
| Graph | Every article, proposition, entity and tag as a point; paths, a time slider, export as one HTML file | `node_relationships`, WebGL |
| Knowledge | Entities and how they are related, with the sentences that say so | domain predicates, `node_entities` |
| Charts | Eleven linked charts | embeddings, MeSH, Vega and Vega-Lite |
| Search | One question asked three ways, and why each result stands where it does | `recall(explain: true)`, time phrases, `query_tags` |
| Ask | Six robots answer a question, cite memories and check each other | robot_lab networks, tools and hooks, epistemic status |
| Memory | What waits for HTM's robot teams, the health of the memory, the recall log | `HTM::Robots`, `hygiene_audit`, `RecallLog` |

Press ⌘K to find anything by name. Clicking a thing opens it on the right in any view. "Light up" marks articles in all views at once.

## What it changes

Looking changes nothing. A search counts as an access and goes into the recall log. "Keep this answer" stores a memory in the namespace `atlas`. The caretakers only propose; a change to your memory is made when you press Apply, after it is spelled out. [DECISIONS.md](DECISIONS.md) says what was decided and what else was possible.

The server listens on 127.0.0.1 only and has no login.

## The static page

`pubmed_graph.rb` writes the graph alone as one self-contained file, `pubmed_graph.html`, without a server or Sinatra:

```bash
asgard examples pubmed_graph
```

## Tests

They need no model. Those that need a database use `htmatlas_pubmed`, never `htm_pubmed`; make it once:

```bash
createdb htmatlas_pubmed && pg_dump -Fc htm_pubmed | pg_restore --no-owner -d htmatlas_pubmed
for test in test/*_test.rb; do ruby -Itest $test; done
```

## Where things are

`app.rb` starts the server, `boot.rb` chooses the bundle, the database and the models. `lib/atlas/dataset.rb` reads the memory once and keeps it; `lib/atlas/routes/` has the endpoints of each view, `lib/atlas/` what they answer with. In `public/js`, `views/` has one module for each view, `bus.js` what they share (the selection and the lit articles) and `charts.js` the look of the charts.
