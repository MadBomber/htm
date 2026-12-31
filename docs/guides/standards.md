# Published Standards

Many fields have already written down their vocabulary: a curated tree of subjects, a list of things with identifiers, or a schema of types and relations. HTM reads the common file formats, so a new field is usually a matter of pointing an importer at another file.

HTM downloads nothing itself and ships none of these files. Fetch a file from its publisher, and check its licence before you pass on anything made from it.

| Format | Reads | Published in it | Can supply |
|--------|-------|-----------------|------------|
| `mesh` | MeSH descriptor XML, plain or gzipped | [MeSH](https://nlmpubs.nlm.nih.gov/projects/mesh/MESH_FILES/xmlmesh/desc2026.gz) (biomedicine) | vocabulary, authority |
| `obo` | OBO text | [Gene Ontology](https://purl.obolibrary.org/obo/go/go-basic.obo), [Relation Ontology](https://purl.obolibrary.org/obo/ro.obo), most of the OBO Foundry | vocabulary, authority, profile |
| `skos` | SKOS as N-Triples | [UNESCO Thesaurus](https://vocabularies.unesco.org/exports/thesaurus/latest/unesco-thesaurus.ttl), AGROVOC, Library of Congress Subject Headings, Getty AAT, ESCO | vocabulary, authority |
| `tsv` | Delimited text with a header line | [HGNC](https://storage.googleapis.com/public-download-files/hgnc/tsv/tsv/hgnc_complete_set.txt) (human genes) | authority |
| `linkml` | LinkML YAML | [Biolink Model](https://raw.githubusercontent.com/biolink/biolink-model/master/biolink-model.yaml) | profile |
| `schema_org` | RDFS as JSON-LD | [schema.org](https://schema.org/version/latest/schemaorg-current-https.jsonld) | profile |
| `umls` | `Type\|relation\|Type` lines | [UMLS Semantic Network](https://www.nlm.nih.gov/research/umls/knowledge_sources/semantic_network/sn_current.tgz) (`SRSTR`, `SRSTRE2`) | profile |

## Loading a tag vocabulary

```ruby
result = HTM::DomainImport.run(:mesh, "desc2026.gz", as: :vocabulary, name: "mesh")
result.to_h
# => { vocabulary: "mesh", read: 31110, inserted: 31110, updated: 0, unchanged: 0, absent: 0, renamed: 0 }

HTM::Vocabulary.stored            # => { "mesh" => 31110 }
HTM::Vocabulary.remove("mesh")    # tags made from it stay, as free tags
```

The terms go into the `vocabulary_terms` table (migration `00020`). To tag from them, see [Tagging from a Published Vocabulary](tags.md#tagging-from-a-published-vocabulary).

- **One tag name per term.** A term that the taxonomy places in several branches gets the shortest of its positions as its `path`; the other positions are kept as `extra_paths`. Down Syndrome has four positions in MeSH and one path, `diseases:congenital-hereditary-and-neonatal-diseases-and-abnormalities:congenital-abnormalities:abnormalities-multiple:down-syndrome`.
- **Large ontologies stay finite.** In an `obo` or `skos` file a term has one position per broader term, each by the shortest route from the top, and not one per possible route.
- **Two terms never share a path.** If only punctuation tells their names apart, the later one gets its identifier appended.
- **Importing again is safe.** The same file changes nothing. A newer edition updates the terms that changed and adds the new ones; terms it no longer has are kept, because tags may stand for them, and are counted as `absent`. A tag whose term has moved is renamed to its new place (`renamed`).
- **All or nothing.** A file that fails half way stores nothing.

## Loading an entity authority

```ruby
HTM::DomainImport.run(:tsv, "hgnc_complete_set.txt", as: :authority, name: "hgnc",
                      id: "hgnc_id", label: "symbol", synonyms: %w[alias_symbol prev_symbol], type: "gene").to_h
# => { authority: "hgnc", read: 45601, inserted: 45601, updated: 0, unchanged: 0, absent: 0 }

HTM::Authority.stored             # => { "hgnc" => 45601 }
```

The records go into the `authority_records` table (migration `00021`). They are used once a domain profile lists the authority; see [Entity authorities](entities.md#entity-authorities). Importing again is as safe as for a vocabulary.

## Import options

Options are the importer's own:

| Format | `as:` | Options |
|--------|-------|---------|
| `skos` | vocabulary | `language:` (default `"en"`): the language of the labels. A concept without a label in it takes one in another language |
| `skos` | authority | `type:` (required), `language:` |
| `obo` | authority | `type:` (required), `namespace:` to take one namespace only |
| `mesh` | authority | `types:`, a map from tree position to entity type (default `HTM::Domain::Importers::Mesh::ENTITY_TYPES`) |
| `tsv` | authority | `id:`, `label:` and `type:` (required), `synonyms:` (column names), `separator:` (default a tab), `list_separator:` (default a vertical bar) |
| `linkml` | profile | `type_root:` (default `"named thing"`), `predicate_root:` (`"related to"`), `prefix:` (`"biolink"`) |

### SKOS files in Turtle or RDF/XML

Only N-Triples is read, because the other two need an RDF library. If the publisher does not offer it, convert the file first with Apache Jena or Raptor:

```bash
riot --output=ntriples unesco-thesaurus.ttl > unesco-thesaurus.nt
rapper -i turtle -o ntriples unesco-thesaurus.ttl > unesco-thesaurus.nt
```

## Drafting a domain profile

A schema becomes the text of a draft [domain profile](domains.md):

```ruby
draft = HTM::Domain.draft_profile(:linkml, "biolink-model.yaml", name: "biomedical")
File.write("biomedical.draft.yml", draft)
```

A draft is raw material. Biolink gives 157 entity types and 247 predicates, and a usable profile has perhaps 15 of each. Cut it down, write the descriptions for your extraction model, and fill in the empty `subject` and `object` lists: many published predicates do not say what they accept (95 of Biolink's 247 have neither end). `HTM::Domain.validate` lists what is left to do. Nothing is written or activated for you.

## Reading records without storing them

```ruby
genes = HTM::Domain.read_standard(:tsv, "hgnc_complete_set.txt", as: :authority,
                                  id: "hgnc_id", label: "symbol", synonyms: %w[alias_symbol prev_symbol], type: "gene")
genes.find { it.external_id == "HGNC:4984" }.synonyms
# => ["FLJ27265", "FLJ31471", "MGC104230", "MGC117425", "HMG14"]
```

## Adding a format

An importer is any object with `call(file, as:, **options)` that returns records: `HTM::Domain::Term` for a vocabulary, `HTM::Domain::AuthorityRecord` for an authority, `HTM::Domain::TypeDef` and `HTM::Domain::PredicateDef` for a profile.

```ruby
HTM::Domain.register_importer(:subjects, lambda do |file, as:, **|
  File.foreach(file, chomp: true).map do |line|
    id, label, parent = line.split(";")
    HTM::Domain::Term.new(external_id: id, label:, positions: [[parent, label].compact])
  end
end)
HTM::DomainImport.run(:subjects, "subjects.csv", as: :vocabulary, name: "subjects")
```

## Files are untrusted data

- XML is scanned for the elements HTM needs and never given to an XML parser: no DTD is fetched and no external entity is read. A MeSH file that declares entities is refused, and so is one with a record over 16 MB.
- YAML is read without creating Ruby objects.
- MeSH, delimited text and N-Triples are read a record or a line at a time. YAML and JSON-LD files are read whole.

Measured on an M2 Max with the complete files, on a development database:

| File | Records | First import | Again | Peak memory |
|------|---------|--------------|-------|-------------|
| MeSH 2026 | 31,110 descriptors, 65,362 positions | 12.7 s | 9.8 s | 342 MB |
| Gene Ontology 2026-07-26 | 38,092 live terms, 57,459 positions | 13.8 s | 10.7 s | 425 MB |
| UNESCO Thesaurus (converted) | 4,500 concepts, 4,928 positions | 2.3 s | 2.2 s | 120 MB |
| HGNC as an authority | 45,601 genes | 3.5 s | 2.5 s | 164 MB |
| MeSH as an authority | 21,710 descriptors | 6.4 s | 4.4 s | 181 MB |
