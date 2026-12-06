#!/usr/bin/env bash
# Each of these should print one friendly line and exit 1.
# Run 01_remember.sh first: with no entities stored, the graph command
# stops early ("No memory mentions an entity yet.") before it checks the path.
source "$(dirname "$0")/_common.sh"
require_story

expect_error recall x --entities Globex          # unknown option (recall takes --entity)
expect_error recall x --entity-type bogus        # unknown type; lists the valid ones
expect_error forget 1 --entity Globex            # two selectors at once
expect_error entities show "Nobody Known"        # unknown entity
expect_error entities graph -o /nonexistent/x.html
printf '\n\033[1;35m$ HTM_ENTITY__RESOLUTION=bogus htm entities list   # expected to fail\033[0m\n'
HTM_ENTITY__RESOLUTION=bogus htm entities list
printf '\033[2m(exit status %s)\033[0m\n' "$?"
