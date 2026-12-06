# Sourced by every script in this directory.

if [ -z "$NER_TEST_DIR" ] || [ "$HTM_DATABASE__NAME" != "htmner_development" ]; then
  echo "Run 'direnv allow' in examples/ner_cli_script_examples first (HTM must point at htmner_development)." >&2
  exit 1
fi

# The htm command of the htm-cli gem, from the repository's bundle
htm() { BUNDLE_GEMFILE="$RR/$(basename "${BUNDLE_GEMFILE:-Gemfile}")" bundle exec htm "$@"; }

# Print a command (quoted as you would type it), then run it
run() {
  printf '\n\033[1;36m$ htm'
  printf ' %q' "$@"
  printf '\033[0m\n'
  htm "$@"
}

section() {
  printf '\n\033[1;33m== %s ==\033[0m\n' "$*"
}

# Run a command that is meant to fail, and show its exit status
expect_error() {
  printf '\n\033[1;35m$ htm'
  printf ' %q' "$@"
  printf '   # expected to fail\033[0m\n'
  htm "$@"
  printf '\033[2m(exit status %s)\033[0m\n' "$?"
}

# Wait for Enter between sections (skip with NER_NO_PAUSE=1)
pause() {
  [ -n "$NER_NO_PAUSE" ] && return
  printf '\n\033[2m-- press Enter --\033[0m'
  read -r _
}

# ID of the newest active memory whose text contains $1
node_id() {
  psql -X -At -d "$HTM_DATABASE__NAME" -c \
    "SELECT id FROM nodes WHERE deleted_at IS NULL AND content LIKE '%$1%' ORDER BY id DESC LIMIT 1"
}

# Stop unless 01_remember.sh has stored its story (the scripts after it
# look up Alice Chen, Bob Ruiz, Globex and Initech)
require_story() {
  [ -n "$(node_id 'Alice Chen joined Globex')" ] && [ -n "$(node_id 'Bob Ruiz moved from Initech')" ] && return
  echo "This script uses the story 01_remember.sh stores; run ./01_remember.sh first." >&2
  exit 1
}
