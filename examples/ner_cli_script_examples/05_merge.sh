#!/usr/bin/env bash
# Merge two names of one person, undo it, add an alias,
# and watch a cross-type merge be refused.
source "$(dirname "$0")/_common.sh"
require_story

section "Before"
run entities show "Alice Chen"
run recall contract --entity "Alice Chen"
pause
section "Merge A. Chen into Alice Chen"
run entities merge "A. Chen" "Alice Chen"
run entities show "Alice Chen"
run recall contract --entity "Alice Chen"     # now includes the A. Chen memory
pause
section "Unmerge: a full undo"
run entities unmerge "A. Chen"
run entities show "A. Chen"
run recall contract --entity "Alice Chen"
pause
section "Alias"
run entities alias "Alice Chen" "AC"
run entities show AC
pause
section "Merging across types is refused"
expect_error entities merge Globex "Alice Chen"
