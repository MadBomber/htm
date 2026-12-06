#!/usr/bin/env bash
# Loaded file chunks get entities; propositions inherit them
# from their source without another LLM call.
#
# gpt-oss-20b does not find every name every time; if an entity below is
# "not found", run `htm entities list` to see what it did find.
source "$(dirname "$0")/_common.sh"
require_story

section "Load a markdown file"
run files load "$NER_TEST_DIR/sample.md"
run entities nodes "Northwind Robotics"
pause
section "A memory with propositions turned on for this one command"
printf '\n\033[1;36m$ HTM_PROPOSITION__ENABLED=true htm remember ...\033[0m\n'
HTM_PROPOSITION__ENABLED=true htm remember \
  "In 2024 Carla Diaz founded Northwind Robotics in Lisbon, and Northwind later hired Bob Ruiz."
run entities nodes "Carla Diaz"   # the source memory plus each proposition that names her (inherited, no LLM call)
