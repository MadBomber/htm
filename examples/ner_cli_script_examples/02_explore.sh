#!/usr/bin/env bash
# Look at entities, their aliases, memories and neighbours.
source "$(dirname "$0")/_common.sh"
require_story

run entities list
run entities list --type person
pause
run entities show "Alice Chen"          # "Dr. Chen" should show as an alias
run entities nodes Globex
run entities related "Alice Chen"       # who appears with her, by shared memories
pause
run entities report Globex              # everything held about Globex
run show "$(node_id 'Dr. Chen presented')"   # a memory lists its entities and the enrichment stamp
pause
section "The same, as JSON (CLI and MCP share these shapes)"
run entities show "Alice Chen" --json
