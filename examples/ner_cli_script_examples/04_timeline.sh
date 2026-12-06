#!/usr/bin/env bash
# An entity through time, and when memory first heard of something.
source "$(dirname "$0")/_common.sh"
require_story

run timeline --entity "Alice Chen"
run timeline --entity Globex
pause
run first_mention Globex
run first_mention 2024      # a number is read as text, never as an entity id
