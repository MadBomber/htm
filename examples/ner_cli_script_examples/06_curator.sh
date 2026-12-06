#!/usr/bin/env bash
# The entity_curator robot team finds and merges duplicate entities.
# Obvious cases merge without an LLM; the rest go to a robot.
source "$(dirname "$0")/_common.sh"

section "Create some near-duplicates"
run remember "Acme hired three engineers." --entities Acme:organization
run remember "Acme Inc opened an office in Austin." --entities "Acme Inc:organization"
run remember "Acme Ltd filed its UK accounts." --entities "Acme Ltd:organization"
run remember "C++ and C# are both used at Globex." --entities "C++:product" "C#:product" Globex:organization
run remember "The C language runs the firmware." --entities C:product
run entities list
pause
section "Pairs waiting for the curator"
run robots status entity_curator
pause
section "One batch"
# Acme / Acme Inc: obvious (legal suffix), merged without an LLM.
# Acme Inc / Acme Ltd: two legal forms, never auto-merged.
# C / C++ / C#: differ in a symbol, go to a robot.
# A. Chen / Alice Chen: an initial, goes to a robot.
run robots once entity_curator
pause
run entities list
run robots status entity_curator
