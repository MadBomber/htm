#!/usr/bin/env bash
# Interactive graphs, the enrich backfill, and statistics.
source "$(dirname "$0")/_common.sh"
require_story

run entities graph -o "$NER_TEST_DIR/entities.html"
run entities graph Globex -o "$NER_TEST_DIR/globex.html"
[ -z "$NER_NO_OPEN" ] && open "$NER_TEST_DIR/entities.html" "$NER_TEST_DIR/globex.html"
pause
run enrich stats
run enrich process_entities     # examines only memories not yet examined
pause
run stats
run db stats
