#!/usr/bin/env bash
# Forget everything about one entity (soft delete), then bring it back.
source "$(dirname "$0")/_common.sh"
require_story

section "What would go"
run entities report "Bob Ruiz"
pause
section "Forget every memory mentioning Bob Ruiz"
run forget --entity "Bob Ruiz" --yes
run entities list
run recall Globex --entity "Bob Ruiz"
pause
section "Soft-deleted memories"
run deleted
pause
section "Restore them"
for id in $(psql -X -At -d "$HTM_DATABASE__NAME" -c \
  "SELECT DISTINCT n.id FROM nodes n JOIN node_entities ne ON ne.node_id = n.id
   JOIN entities e ON e.id = ne.entity_id
   WHERE n.deleted_at IS NOT NULL AND e.name = 'Bob Ruiz'"); do
  run restore "$id"
done
run entities report "Bob Ruiz"
