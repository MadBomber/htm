# Domain Profiles

A domain profile tells HTM what a collection of memories is about. It is one YAML file that names, for one field:

- its **entity types** (gene, disease, cell type), which [entity extraction](entities.md) then looks for
- its **predicates** (treats, regulates), each with the entity types it relates

The bundled `general` profile is active by default. It holds the five types HTM extracts out of the box: `person`, `organization`, `location`, `product` and `event`.

Two more are bundled and off until you name them: [`biomedical`](biomedical.md), and [`pubtator`](biomedical.md#pubtator), which only looks papers up in PubTator.

!!! note "Predicates are not extracted yet"
    HTM loads and checks predicates and answers questions about them. Extracting relations between entities is designed (ADR-021) but not built, so a profile's predicates have no effect on what is stored.

## Choosing profiles

```ruby
HTM.configure do |config|
  config.domain.path     = "config/domains"       # where your own profiles are
  config.domain.profiles = %w[genetics general]   # the active ones
end
HTM.config.entity_types
# => ["gene", "disease", "person", "organization", "location", "product", "event"]
```

```bash
export HTM_DOMAIN__PATH=config/domains
export HTM_DOMAIN__PROFILES=genetics,general
```

Only the profiles listed are active: name `general` too if you want its types. An unknown or invalid profile raises `HTM::DomainError` when the configuration loads.

Several active profiles are read as one:

- The same type name in two profiles is the same type. The description comes from the profile listed first.
- A predicate two profiles share accepts the type pairs of either one.

`entity.custom_types` still adds a type without a file. `entity.types`, when set, takes the place of the profiles' types, so leave it unset when you use profiles.

Changing the active profiles changes what is extracted from then on. Stored entities keep their types and nothing is extracted again; `HTM::Jobs::GenerateEntitiesJob.rebuild(node_id:)` does that for one memory.

## A domain for each namespace

`domain.profiles` holds for every [namespace](namespaces.md) that has no domain of its own. Give one its own, and two collections in one database are read differently: MeSH tags, genes and diseases in one, people and places in the other.

```ruby
HTM::Domain.assign("down-syndrome", %w[biomedical])   # stored in the database
HTM::Domain.for("down-syndrome").names                # => ["biomedical"]
HTM::Domain.for("diary").names                        # => ["general"], the default
HTM::Domain.assigned                                  # => { "down-syndrome" => ["biomedical"] }
HTM::Domain.unassign("down-syndrome")                 # back to the configured domain
```

or, for namespaces known beforehand, in the configuration:

```yaml
domain:
  profiles: [general]
  namespaces:
    down-syndrome: [biomedical]
    case-law: [general, legal]
```

A namespace uses what was assigned to it, else its entry in `domain.namespaces`, else `domain.profiles`. The list takes the place of `domain.profiles`; it does not add to it. The namespace need not hold anything yet.

- **Every process sees an assignment at once**, and it survives a restart. (A search cached in another process may be returned until it expires, after 5 minutes by default.) Until `htm db migrate` has created the table, the configured domains apply. The profile files must be in `domain.path` of each of them.
- **Everything reads the domain of the namespace it works in**: entity types and their descriptions in the prompt, the tag vocabulary, authorities, front matter rules and annotators. `HTM.config.entity_types` and the methods of `HTM::Domain` answer for the current namespace (`HTM.with_namespace(name) { ... }`). A background job works in the namespace of its memory, on every backend, and keeps to the domain it began with.
- **`tag.mode` applies where there is a vocabulary.** With `controlled` or `mixed`, a namespace whose domain has no `tag_vocabulary` is tagged as in `free`.
- **`entity.types` and `entity.custom_types` stay process-wide.** They replace, or are added to, the types of every namespace.
- **Imported vocabularies and authorities are shared**, so two namespaces using MeSH need one copy.
- **A recall that reads several namespaces** uses the domain of the instance's own, where it matters at all: when tags are matched to a query.

An unknown or invalid profile raises `HTM::DomainError` in `assign`, and nothing is stored. If a stored profile's file is gone later, HTM logs an error when it connects to the database, and `HTM.new` raises in that namespace only.

### Changing the domain of a namespace

Nothing already stored is changed. `assign` and `unassign` return what no longer fits, and `HTM::Domain.drift(name)` asks for it at any time:

```ruby
drift = HTM::Domain.assign("notes", %w[biomedical])
drift.tags      # => 120, memories tagged under other profiles
drift.entities  # => 118, memories whose entities were extracted under other profiles
drift.types     # => { "product" => 9 }, entities of types the domain does not have
drift.any?      # => true
```

The profiles are recorded with each memory's enrichment stamp (`metadata.enrichment.tags` and `.entities`). Memories stamped by an earlier version count as read with `domain.profiles`. To read the listed memories again, with one LLM call for each step:

```ruby
HTM.with_namespace("notes") do
  outdated = ->(kind) { HTM::Models::Node.where(HTM::EnrichmentStamp.under_other_domain(kind)).select_map(:id) }

  outdated.(:entities).each { |id| HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: id) }

  ids       = outdated.(:tags)
  inherit   = HTM.config.proposition_tag_mode == :inherit
  inherited = inherit ? HTM::Models::Node.extracted_propositions.where(id: ids).select_map(:id) : []
  (ids - inherited).each do |id|
    HTM::Models::NodeTag.for_node(id).delete
    HTM::Jobs::GenerateTagsJob.perform(node_id: id)
  end

  # With proposition.tag_mode inherit, propositions take the new tags of their sources
  HTM.db.transaction do
    HTM::Models::NodeTag.where(node_id: inherited).delete
    inherited.each { |id| HTM::EnrichmentStamp.clear(id, :tags) }
    sources = HTM::Models::NodeLink.proposition_ids.where(from_node_id: inherited)
    sources.distinct.select_map(:to_node_id).each { |id| HTM::TagPropagation.to_propositions(id) }
  end
end
```

The model is not asked about inherited tags. If the run is interrupted, start it again: it goes on with what is left.

This also removes tags and entities that were linked to those memories by hand. Entities that nothing mentions afterwards stay; `htm.entities(unmentioned: true)` lists them.

## Writing a profile

```yaml
# config/domains/genetics.yml
name: genetics                  # the file's name
description: Genes, diseases and how they are related

entity_types:
  - name: gene                  # lowercase letters, digits and _
    description: A gene or its protein product, e.g. HMGN1, GATA1
    same_as: biolink:Gene
  - name: disease
    description: A disease, syndrome or clinical finding
    same_as: [biolink:Disease, "umls:Disease or Syndrome"]

predicates:
  - name: gene_associated_with_condition
    subject: [gene]
    object: [disease]
    description: Variation or activity of the gene is linked to the condition
    same_as: biolink:gene_associated_with_condition
```

| Key | Meaning |
|-----|---------|
| `name` | Required, the same as the file's base name |
| `description` | One line for people |
| `entity_types` | `name`, `description`, `same_as` |
| `predicates` | `name`, `subject` and `object` (required lists of this profile's own entity types), `description`, `same_as` |
| `describe_in_prompt` | `false` leaves the type descriptions out of the entity prompt (default `true`) |
| `tag_vocabulary` | The imported vocabulary tags are taken from: its name, or a mapping of `name`, `max_depth` and `stop`. Used while `tag.mode` is `controlled` or `mixed`; see [Tagging from a Published Vocabulary](tags.md#tagging-from-a-published-vocabulary) |
| `authorities` | The imported authorities that mentions of this profile's entity types are looked up in, in order: each a name, or a mapping of `name` and `case_sensitive`. See [Entity authorities](entities.md#entity-authorities) |
| `frontmatter` | What the profile makes of frontmatter keys of loaded files: `{ tags: VOCABULARY }`, with `every_chunk: true` to tag chunks that do not name the heading, or `{ entities: TYPE }`. See [Document Annotations](annotations.md) |
| `annotator` | A service that already knows the entities of a published document, such as `pubtator`: a name, or a mapping of `name` and `types`. **HTM then sends document identifiers to it.** See [Document Annotations](annotations.md#annotation-services) |

The descriptions of the entity types go into the extraction prompt, so write them for the model: say what the type covers and give an example. The text around them is `entity.described_types` in the [configuration](configuration.md#entity-extraction-configuration).

`same_as` records which term of a published standard an entry stands for. HTM keeps it and does nothing with it.

There is no type hierarchy: a predicate accepts exactly the types it lists.

Keep a profile small. About 20 entity types and 30 predicates is as much as a small extraction model copes with; a larger profile loads, and `validate` warns about it.

### Checking a profile

```ruby
report = HTM::Domain.validate("config/domains/genetics.yml")
report.ok?       # => false
report.errors    # => ['predicate "treats": "drug" is not an entity type of this profile']
report.warnings  # => []
```

Every problem is listed at once: unknown keys, missing or repeated names, and predicates naming a type the profile does not define. A profile file is data. It is read without creating Ruby objects, and YAML aliases are not accepted.

To start from a published schema such as Biolink or schema.org, see [Published Standards](standards.md#drafting-a-domain-profile).

## Asking about the active profiles

The answers are for the current namespace.

```ruby
HTM::Domain.entity_types.map(&:name)      # the profiles' types (HTM.config.entity_types adds custom_types)
HTM::Domain.predicates.map(&:name)        # => ["works_for", "member_of", "part_of", ...]
HTM::Domain.predicate(:works_for).description
HTM::Domain.allows?(:person, :works_for, :organization)   # => true
HTM::Domain.allows?(:organization, :works_for, :person)   # => false

HTM::Domain.library.names                 # every profile that can be activated
HTM::Domain.library.profile("general")    # one of them, active or not
```

Profile files are read once per process. After editing one, call `HTM::Domain.reload!`.

A profile of your own named `general` is used in place of the bundled one.
