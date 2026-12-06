#!/usr/bin/env bash
# Entity filters on recall, and the entity signal in hybrid ranking.
source "$(dirname "$0")/_common.sh"
require_story

section "Filter by one entity (any of its names works)"
run recall roadmap --entity "Alice Chen"
run recall roadmap --entity "Dr. Chen"
pause
section "Several entities: any (default) or all"
run recall Globex --entity "Alice Chen" --entity "Bob Ruiz"
run recall Globex --entity "Alice Chen" --entity "Bob Ruiz" --entity-match all
pause
section "Filter by entity type"
run recall engineering --entity-type location
run recall review --entity-type product
pause
section "Same filter, each search strategy"
run recall Globex --entity "Bob Ruiz" -s fulltext
run recall Globex --entity "Bob Ruiz" -s vector
run recall Globex --entity "Bob Ruiz" -s hybrid
pause
section "Hybrid ranks up memories about entities the question names"
run recall "What did Alice Chen do at Globex" --json | jq -c ".results[] | {id, score, entities: [.entities[].name]}"
pause
section "An unknown entity matches nothing (no unfiltered fallback)"
run recall roadmap --entity "Nobody Known"
