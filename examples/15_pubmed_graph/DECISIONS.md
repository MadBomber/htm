# Decisions to reconsider

Made while building the Atlas without asking. Each says what, why, and what else was possible.

## The whole application

- **It is an app of its own in demo 15, beside the static page.** `pubmed_graph.rb` still writes `pubmed_graph.html`; the app can export the same page. Alternative: remove the script and keep the app only.
- **It has its own `Gemfile`.** Sinatra, Puma, Vega and the robot_lab extensions stay out of htm's bundle and gemspec. `boot.rb` switches to it, so `asgard examples pubmed_atlas` works from htm's bundle.
- **Released gems, not your local clones.** robot_lab 0.6.4, robot_lab-web, -durable and -audit 0.6.1; only htm comes from the checkout. A `Gemfile.local` could point at the clones.
- **`robot_lab-web` brings Falcon and Phlex into the bundle**, though only its event classes are used; the app runs on Puma.
- **No build step and no JavaScript packages.** Plain ES modules; Vega comes from the `vega` gem, so nothing loads from a CDN. Alternative: a bundler and TypeScript.
- **Two fonts are in the repository** (Archivo and Martian Mono, 183 KB, Open Font License, texts beside them), so that the page looks the same offline.
- **It listens on 127.0.0.1 only, without a login**, and refuses writes from other sites. Anyone who can reach the port can use it; do not expose it as it is.
- **Dark theme only.** It follows a fluorescence microscope. A light theme would need its own colour steps.

## What it writes to htm_pubmed

- **Articles, entities and tags are never changed by looking at them.** What the robots note goes in the namespace `atlas`.
- **A search does leave traces:** HTM counts the access on each memory it returns, and the app turns the recall log on (`recall_log.enabled`), because the Memory view shows it. Turn it off in `boot.rb`.
- **It registers robots** whose names start with "Atlas" in the `robots` table; the graph leaves them out.

## How it was tested

- On copies of the database (`htmatlas_pubmed`), not on yours. Drop it with `dropdb htmatlas_pubmed` when you no longer want it.

## Overview

- **The waist of every chromosome is one shared date**, the year start that splits the articles most evenly (now January 2022), so arms can be compared. Alternative: each topic's own middle.
- **Both chromosomes of a pair have the same bands**; only the probe spots differ (left: the text names it, right: MeSH lists it). Alternative: entities on the left, MeSH headings on the right.
- **The six probes are the most common subjects found in both text and MeSH**, which lets in a dull one ("brain"). Alternative: a list chosen by hand.
- **The questions to ask come from fixed patterns, not from a model.** They are instant and always answerable, but plainer.

## Graph

- **The robot's lines are off at first.** All 4,098 come from one point and hide the rest; the old page shows them.
- **Paths go the "most telling" way**, around hubs such as Down syndrome. "Fewest steps" is one click away. Some chains still pass through broad MeSH tags such as "child preschool".
- **Isolating two steps stops at points with more than 60 lines** (`HUB` in `views/graph.js`); without it the neighbourhood is three times as large.
- **Lines between topics have 30% of the strength of others**, which makes the topics stand out.
- **On a phone the drawer covers the graph.** Alternative: a drawer of half the height.

## Moving about

- **What is open and what is lit is not in the address.** A reload in the same tab brings both back, but a copied link does not carry them, and the back button does not close the drawer.
- **A question on the Overview, or "Ask about it", starts the crew at once**, without asking you again.

## Search and the drawer

- **"Only this MeSH branch" filters after the search.** HTM's `recall` can prefer tags but not require them, so the app reads the first 100 results and drops the rest; all 100 may count as accessed. Better: a tag filter in HTM itself.
- **"Propositions only" is `status: extracted`**, which is exactly the propositions today. Better: a filter for them in HTM.
- **Hybrid search takes 4 to 21 seconds**, because HTM asks the tag model about the question first. The page shows words and meaning at once and hybrid when it comes.
- **Two robots search ("Atlas Search", "Atlas Hybrid Search")**, so that a slow hybrid search does not hold up the next question.
- **Similar articles** combine close text and rare shared entities; an entity in more than a quarter of the articles does not count.

## Charts

- **MeSH is an icicle, not a sunburst**, because its labels stay readable. A heading's height is its share among its neighbours; the number and the brightness carry the true count.
- **Down syndrome is left out of the ring of entities**: 92 articles name it, so it would join everything.
- **The entity-type filter also filters the articles**, so that all charts show the same set.
- **Teams of authors instead of a co-author network**: 120 of the 174 articles share no author with another.
- **The map of meaning keeps about half of each article's nearest neighbours** (PCA, then t-SNE, written in Ruby); the page says so. It takes about 4 seconds on the first visit after a start.

## Memory

- **A robot proposes; only you apply.** "Ask the robot" runs the real team's prompt and tools on one case, inside a database transaction that is rolled back. "Apply" says what changes and whether it can be undone, and refuses if a memory changed meanwhile.
- **The robot is also asked for its reason**, because HTM's merge tools have no field for one. That adds a sentence to the team's own prompt.
- **The counts are of cases that need a decision.** `HTM::Robots.status` counts every memory not yet looked at.
- **"Agree and close the case" does not ask again**, as it changes no content.
- **A merge of memories can be undone in part only**: the retired memory comes back, but the kept one keeps its new wording and what it took over. A merge of tags cannot be undone. A merge of entities can, and its case then stays closed.
- **Proposals and the undo list are lost on a restart**; they are kept in the process only.

## Found in HTM on the way, not changed

- **Most of the contradiction detector's cases may be noise**: at its distance of 0.25 it takes in 80% of these memories, about nine hours of model time. A lower `max_distance` would help.
- **The tag curator finds no pair between your own tags and MeSH**, because it compares whole paths; 235 of the 464 own tags end in the name of a MeSH term.
- **412 of the 893 entities match exactly one record of the imported authorities, but none has an identifier**: they were stored before the import.
- **Day-first dates lose their day**: "3 February 2025" is understood as 2025-02-01.
- **The tag curator's prompt still asks for singular tags**, although HTM no longer makes them singular.

## Knowledge

- **The relations are read from the wording by rules, without a model.** Of 103 that the building agent read by hand, 89 were right; most of the others had the direction reversed. Alternative: let a model judge the doubtful ones.
- **The relations are not stored in HTM**, which has no table for them; they are worked out when the view is first opened.
- **A lead must join two topics.** Without that rule there were 60, nearly all from one topic's own vocabulary; now there are about 16. What joins them is in at most eight articles.
- **Pairs tied to nothing else are hidden in the graph** until you press the button for them.
- **The matrix opens on chemicals and diseases**; genes and diseases come down to one column, Down syndrome.

## Ask

- **An answer takes about 78 seconds** (27 to 133 over 20 questions), because every claim is checked by itself. You see the answer being written well before that; the checking follows. Alternative: check several claims at once, which is faster but puts more load on LM Studio.
- **Only the skeptic thinks.** For the other robots thinking is switched off by putting an empty thought in Qwen's mouth, as LM Studio's own switches did nothing. The skeptic reads each claim against whole abstracts and must copy the words that prove it; Ruby then looks whether those words are really there.
- **How far to trust it:** in the last run of 15 questions, 52 statements were shown as supported and all 52 were. The agent that built the crew did that reading itself, and changed three small things afterwards. Five other questions, read afterwards by the main session: 22 of 22 right. Before this round it was 18 of 22.
- **The skeptic is now sometimes too strict**: it can remove a true opening, so that an answer starts with a bullet, and some sentences it corrects read stiffly.
- **"The memory does not answer this" is a normal answer**, followed by what comes nearest.
- **The question's tags are matched by name in Ruby**, because HTM asks a model for them at 5 to 7 seconds a search. Better: an option in HTM's `recall`.
- **Only answers you keep become memories** (namespace `atlas`, status inferred). They name their articles in their metadata, not as evidence links, as HTM keeps namespaces apart. All answers are JSON files in `tmp/pages`.
- **One model call at a time**; `ATLAS_PARALLEL=2` to 4 allows more.
- **Local model only**: `qwen4-35b-a3b-mlx` through LM Studio; `ATLAS_MODEL` names another.
