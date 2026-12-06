#!/usr/bin/env bash
# Hand-link an entity by mistake, remove it, find it, delete it.
source "$(dirname "$0")/_common.sh"
require_story

id=$(node_id "Initech support contract")
section "Link a wrong entity to memory $id"
run entities add "$id" Mercury --type person
run show "$id"
pause
run entities remove "$id" Mercury
run entities list --unmentioned       # Mercury is still known, mentioned by nothing
pause
run entities delete Mercury --type person
run entities list --unmentioned
