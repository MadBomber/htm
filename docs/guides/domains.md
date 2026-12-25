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
