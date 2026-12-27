# ADR-022: Domain Profiles and Published Standards

**Status**: Proposed

**Date**: 2026-12-24

**Decision Makers**: Dewayne VanHoozer

**Issues**: [#124](https://github.com/MadBomber/htm/issues/124) (survey and plan), [#125](https://github.com/MadBomber/htm/issues/125), [#128](https://github.com/MadBomber/htm/issues/128), [#126](https://github.com/MadBomber/htm/issues/126), [#127](https://github.com/MadBomber/htm/issues/127), [#129](https://github.com/MadBomber/htm/issues/129)

---

## Context

HTM's entity types (`person`, `organization`, `location`, `product`, `event`) and its tags are general-purpose. In a specialist corpus the general types find little: in papers on Down syndrome the things that matter are genes, diseases and cell types, and the relations are "is associated with" and "regulates".

Many fields have already written their vocabulary down. The survey in #124 read ten published standards and found that each supplies one or more of four separate things: a **schema** (entity types and the relations allowed between them), a **taxonomy** (a curated tree of subjects), an **authority** (one record per real thing, with an identifier and synonyms) and **annotations** (tags and entities already attached to a document). HTM needs one socket for each of the four, not one per standard.

The schemas are far too large to use whole. The Biolink Model has 157 entity types and 247 predicates, schema.org 1,016 and 1,694. HTM's default extraction model is small, and long prompts degrade it (which is why `entity.context_limit` exists).

## Decision

1. **A domain profile is one YAML file** for one field of discourse: its entity types, its predicates with the types each accepts as subject and as object, and optionally the names of a tag vocabulary and of entity authorities.
2. **`domain.profiles` names the active profiles** (default `[general]`), which are merged. Files are found in `domain.path`, then in the gem (`lib/htm/domains/`).
3. **The bundled `general` profile is the source of the default entity types** and of ADR-021's ten predicates. `entity.types` is empty by default; when it is set it takes the place of the profiles' types, as it took the place of the default list before. `entity.custom_types` still adds to either.
4. **`HTM::Domain` answers** `entity_types`, `predicates`, `predicate(name)` and `allows?(subject_type, predicate, object_type)` for the active profiles. The entity prompt and the check of what the extractor returns both read the types from there.
5. **A profile is a hand-picked subset of a standard**, at most about 20 types and 30 predicates, in HTM's own naming. `same_as` records the standard's term for an entry; HTM never interprets it.
6. **One importer per file format, and none per standard.** Importers return plain records (`Term`, `AuthorityRecord`, `TypeDef`, `PredicateDef`); what stores them does not know the format. Schemas become a draft profile for a person to edit, never an active one. Taxonomies go into `vocabulary_terms`. HTM downloads and ships no standard.
7. **`tag.mode` says whether tags come from a vocabulary**: `free` (default), `controlled` or `mixed`. SQL shortlists the terms a text may be about and the tag extractor chooses among them.
8. **A profile lists the authorities for its entity types.** The resolver asks them after exact names and aliases and before fuzzy matching.
9. **A profile may name an annotation service.** It is the only part of a profile that causes a request to the outside, so of the bundled profiles only `pubtator` names one, and it does nothing else. Its answer is stored per file.
10. **Nothing extracts relations.** ADR-021 is not built. Predicates are loaded, checked and answered for, so that it has its vocabulary when it is.

## Design choices

- **No type hierarchy.** Standards arrange types in a tree (in Biolink a drug is a chemical entity). A profile has no `is_a`: a predicate accepts exactly the types it lists. With 20 types the lists stay short, and the check is a lookup and not a tree walk. It can be added later without invalidating a profile.
- **The same name means the same thing in every profile.** The first active profile's description is used. A predicate two profiles share accepts the pairs of either; the pairs are kept per profile, so `part_of` between organizations and `part_of` between genes never combine into `part_of` between a gene and an organization.
- **A profile stands alone.** Its predicates may name only the entity types it defines itself, so a mistyped type is an error and a file can be checked without knowing what else is active. A profile that needs `person` lists `person`.
- **Strict files, read as data.** An unknown key, a repeated name or an entry of the wrong kind is an error listing every problem at once. Files are read with `YAML.safe_load`: no Ruby objects, symbols or aliases. A profile's name is letters, digits, `-` and `_`, and is matched against the files that exist, so it cannot reach outside the two directories.
- **Mistakes are reported when the configuration loads**, as `HTM::DomainError` (an `HTM::ConfigurationError`), and not in a background job.
- **The general types are not explained in the prompt.** The model knows what a person is, and the prompt stays the one HTM had. A profile's types are explained by default, because the prompt otherwise asks for proper names of people, organizations, places, products and events only; `describe_in_prompt: false` turns that off for a profile.
- **SKOS as N-Triples only.** One pattern per line reads it. Turtle and RDF/XML would need an RDF gem for the sake of a conversion that common tools do.
- **MeSH is scanned, not parsed.** The 300 MB file is read record by record for five elements. With no XML parser there is no DTD to fetch and no entity to expand, and memory is bounded by a record while reading.
- **One tag path per term.** A concept that a taxonomy places in four branches is still one concept, so it is one tag: the shortest position, with the others stored beside it. In an ontology a term gets one position per broader term, because the number of routes to a term grows without bound.
- **An import never deletes.** Terms missing from a newer edition may have tags; they are counted and kept.
- **The shortlist is made of words, not embeddings.** Names and synonyms found in the text, then labels whose words are all in it. Partly matching labels are not offered: they fill the list with noise, and an empty list saves the LLM call. Embedding the 31,110 labels of MeSH is left for later; it would find terms a text describes without naming.
- **An extractor is still `call(text, names)`.** In a vocabulary mode the names are the candidates. Vocabulary tags are taken as published, without singularizing and without `tag.max_depth`; a profile sets a vocabulary's own depth and stop list.
- **Extra positions are read when searching**, not stored as more tags, and only in a vocabulary mode, so the default mode's queries stay as they were.
- **An authority answers only when it has one answer.** A name on several records gives a new entity, never a guess. In HGNC 2,129 of 103,801 names are on more than one record. Such names are not learned as aliases either, since an alias is matched before the authority is asked.
- **Two entities may carry one identifier for a while.** This happens when both existed before the authority was loaded. A unique index would hide it; without one the curator sees the pair and merges it.
- **Changing profiles changes no stored data.** Entity types are open strings, so entities stored under a removed profile stay valid and readable. Nothing is extracted again.
- **A namespace may have its own profiles** (added with [#194](https://github.com/MadBomber/htm/issues/194)). `HTM::Domain.assign` stores them in `namespace_domains`, so every process and queued job sees them; `domain.namespaces` and then `domain.profiles` apply otherwise. All readers go through `HTM::Domain.active`, which asks for the current namespace of ADR-023. The assignment is read from the database each time and not cached in the process: a cache would let a worker read a new collection with the wrong domain. A job, or a call that works on many entities, reads it once and keeps to it. Tag and entity stamps record the profiles, so what was read under another domain can be found.
- **A vocabulary is not required of every namespace.** `tag.mode` is process-wide, so where a domain has no vocabulary it means `free`. Otherwise a biomedical and a general collection could not share a process.

## Consequences

### Positive

- A specialist corpus gets its own entity types from one file that can be shared and reviewed.
- Entity types and predicates have one source.

### Negative

- `HTM.config.entity.types` is `nil` by default where it was a list. `HTM.config.entity_types` is the effective list, as before.
- `entity.types` set in an older configuration file hides the types of the active profiles.
- A profile that needs a general type repeats it.

### Neutral

- With the default configuration, the entity types, the prompts and the number of queries are what they were; `test/domain/config_test.rb` compares the prompts with copies made before the change.

## Alternatives considered

- **Reading the standards directly.** Too large for a prompt, and most of their entries never occur in a given corpus.
- **More lists in the configuration file** (`entity.custom_types`, `relation.custom_predicates`). They cannot say which types a predicate accepts next to what the types mean, and are awkward to share.
- **Profiles as Ruby classes.** A profile is data that people who do not write Ruby should be able to edit, and a file from somebody else must not run code.
- **Type inheritance.** See the design choices.

## References

- [ADR-020: Named Entity Recognition and Resolution](020-named-entity-recognition.md)
- [ADR-021: Typed Entity Relations from Propositions](021-typed-entity-relations.md)
