# Document Annotations

Some documents arrive with their subject headings and entities already worked out by the publisher: PubMed records carry MeSH headings, library records carry subject headings, and annotation services mark up the genes and diseases of a paper. HTM can use these in place of its own LLM calls.

Everything here is off until a [domain profile](domains.md) asks for it. Run `htm db migrate` first (migration `00022`).

```yaml
# config/domains/papers.yml
name: papers
entity_types:
  - name: gene
  - name: disease
tag_vocabulary:
  name: mesh
  stop: [Humans, Animals]
frontmatter:
  mesh_major: { tags: mesh, every_chunk: true }
  mesh:       { tags: mesh }
  genes:      { entities: gene }
annotator: pubtator
```

```markdown
---
title: An example
pmid: 41125893
mesh_major: [Down Syndrome, "Heart Defects, Congenital"]
mesh: [Humans, Myocardium]
genes: [HMGN1]
---
```

HTM does not fetch papers or write frontmatter. The script that collects your files should write the headings, as a YAML list: a heading may contain a comma, so one string is one heading.

## Subject headings

A key with `tags: VOCABULARY` holds headings of an [imported vocabulary](standards.md).

- A heading is found by identifier (`D004314`), label or synonym. A qualifier or a star, as indexers write them (`Down Syndrome/genetics*`), is ignored. A heading that is no term of the vocabulary is skipped.
- With `every_chunk: true` the heading tags every chunk of the file. Without it, only chunks whose text contains the heading or one of its synonyms.
- A chunk that gets a tag this way gets no LLM tag call. A chunk that gets none is tagged as usual.
- `max_depth` and `stop` of the profile's `tag_vocabulary` apply when it is the same vocabulary.
- This works in every `tag.mode`. Searches use a term's other positions only when `tag.mode` is `controlled` or `mixed`.
- Loading a file again after its headings changed tags the chunks it already has. Tags of removed headings stay.

## Entities in the frontmatter

A key with `entities: TYPE` holds names of entities of that type. Each is linked to the chunks that name it, or to the first chunk when none does. The names go through the resolver, so [entity authorities](entities.md#entity-authorities) apply. The extractor still runs, since a list of genes says nothing about the diseases in the text. Authors have their own setting, `entity.frontmatter_people`.

## Annotation services

With `annotator: pubtator`, HTM asks [PubTator 3](https://www.ncbi.nlm.nih.gov/research/pubtator3/) (NCBI) about each loaded file with a `pmid` or `pmcid` in its frontmatter while entity extraction is enabled.

- **What leaves your machine** is the PMID or PMCID in the address of one HTTPS request. No text of the file is sent.
- **Once per file.** The answer is kept in `file_sources.annotations`, also when the paper is unknown. A changed PMID is asked about again. To ask again about the same one, set the column to NULL and load the file with `force: true`.
- A chunk is linked to the annotated entities whose text it contains. PubTator annotates the title and abstract; the rest of the paper is matched by those names.
- **No LLM entity call is made for a paper the service knows.** Entities it does not cover, such as people and organizations, are then found only when the frontmatter names them.
- The identifier decides which entity is meant, before any name does: "trisomy 21" and "Down syndrome" are both `MESH:D004314`, so one entity. With MeSH imported as an authority the entity also gets its approved name and synonyms.
- **Fallback.** Without a PMID, for an unknown paper, for a paper with none of your entity types, and when the service fails, the LLM extractor is used. After repeated failures a circuit breaker stops the requests for a while.

PubTator's types become `gene`, `disease`, `chemical`, `species`, `variant`, `cell_line` and `chromosome`. A type your configuration does not have is left out. To map one differently:

```yaml
annotator:
  name: pubtator
  types: { Variant: mutation }
```

PubTator makes mistakes. In one paper it marks "Necroptosis", a cell-death process, as a disease.

### Another service

```ruby
class CourtRecords
  def types = { "Court" => "organization" }
  def document_id(frontmatter) = frontmatter["docket"]&.to_s
  def fetch(document_id)   # [] when the document is unknown
    [{ "text" => "the Ninth Circuit", "type" => "Court", "name" => "Ninth Circuit Court of Appeals",
       "identifiers" => { "courts" => "COURT:ca9" } }]
  end
end

HTM::Annotators.register(:court_records, CourtRecords.new)
```

Raise `HTM::EntityError` when the service cannot be asked, and the extractor is used.
