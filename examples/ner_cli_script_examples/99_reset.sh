#!/usr/bin/env bash
# Start over: drop htmner_development and build it again from scratch.
# (Not `htm db reset`: it leaves the nodes_event_time trigger function
# behind, so migration 00012 then fails.)
source "$(dirname "$0")/_common.sh"

printf '\n\033[1;36m$ dropdb --if-exists %s\033[0m\n' "$HTM_DATABASE__NAME"
dropdb --if-exists "$HTM_DATABASE__NAME" || exit 1
run db create
run db setup
rm -f "$NER_TEST_DIR"/entities.html "$NER_TEST_DIR"/globex.html
