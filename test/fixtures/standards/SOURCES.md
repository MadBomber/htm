# Fixtures cut from published standards

Small parts of the files listed in issue #124 (downloaded 2026-12-06), for testing the importers. They are test data, not usable copies of the standards: get the current file from its publisher.

| File | Cut from | Licence |
|------|----------|---------|
| `mesh_desc2026_cut.xml` | MeSH 2026 descriptor file `desc2026.gz`, US National Library of Medicine: 22 of 31,110 descriptors, without qualifiers, dates, notes and relations | Courtesy of the U.S. National Library of Medicine, under its [terms for MeSH data](https://www.nlm.nih.gov/databases/download/terms_and_conditions_mesh.html). This is an excerpt of MeSH 2026 and may not reflect the most current data. NLM does not endorse HTM. |
| `go_cut.obo` | Gene Ontology `go-basic.obo`, release 2026-07-26: 14 terms without their `xref` and `relationship` lines; header shortened | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), Gene Ontology Consortium |
| `ro_cut.obo` | Relation Ontology `ro.obo`, release 2026-09-04: 3 terms and 4 relations without their `xref` and `relationship` lines; header shortened | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| `hgnc_cut.txt` | HGNC `hgnc_complete_set.txt`: 7 genes, unchanged | CC0, HUGO Gene Nomenclature Committee |
| `biolink_cut.yaml` | Biolink Model 4.4.6: some classes and slots, with only the keys the importer reads | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| `schemaorg_cut.jsonld` | schema.org `schemaorg-current-https.jsonld`: 14 of its terms, with only the keys the importer reads | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/), schema.org; this file stays under that licence |
| `unesco_cut.nt` | UNESCO Thesaurus (modified 2026-11-16), converted from Turtle to N-Triples: 7 concepts, a collection and the scheme, with labels in 3 of its languages (two French labels left out) | [CC BY-SA 3.0 IGO](https://creativecommons.org/licenses/by-sa/3.0/igo/), UNESCO; this file stays under that licence |
| `semantic_network_handmade.txt` | Written by hand in the format of the UMLS Semantic Network's `SRSTR`; not taken from it | Part of HTM |
