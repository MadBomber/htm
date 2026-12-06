#!/usr/bin/env bash
# Create htmner_development, set up the schema, and check LM Studio.
source "$(dirname "$0")/_common.sh"

section "LM Studio"
if curl -s -m 3 http://localhost:1234/v1/models >/dev/null; then
  echo "LM Studio is serving at http://localhost:1234/v1"
else
  echo "LM Studio is not reachable. Start it with: lms server start" >&2
  exit 1
fi
echo "Preloading the models keeps concurrent jobs from evicting each other:"
echo "  lms load nomic-ai/nomic-embed-text-v1.5-GGUF; lms load openai/gpt-oss-20b"

section "Database"
run db create
run db setup
run db verify
run env
