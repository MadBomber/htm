# ner_cli_script_examples: HTM's named entities from the command line

Everything here runs against its own database, `htmner_development`,
so `htm_development` is never touched.

    direnv allow          # once
    ./00_setup.sh         # LM Studio check, create the database and schema
    ./01_remember.sh      # store a short story; extraction finds the names
    ./02_explore.sh       # list, show, nodes, related, report, JSON
    ./03_recall.sh        # entity filters on every search strategy
    ./04_timeline.sh      # timeline --entity, first_mention
    ./05_merge.sh         # merge, unmerge (a full undo), alias, cross-type refusal
    ./06_curator.sh       # the entity_curator robot team on near-duplicates
    ./07_forget_restore.sh  # forget --entity, deleted, restore
    ./08_mistakes.sh      # add, remove, list --unmentioned, delete
    ./09_files_and_propositions.sh  # file chunks and proposition inheritance
    ./10_graph_enrich_stats.sh      # HTML graphs, enrich backfill, stats
    ./11_errors.sh        # the one-line errors
    ./99_reset.sh         # drop the database and start over

Run 01 first; the later scripts use its story and stop with a hint
if it is missing (06 makes its own data and runs on its own). Scripts pause between
sections; `NER_NO_PAUSE=1 ./03_recall.sh` runs straight through.
Each command is printed before it runs, so you can copy and vary it.

Extraction uses openai/gpt-oss-20b in LM Studio. It does not find
every name every time, so your lists may differ from run to run.
