#!/usr/bin/env bash
# Remember a small story. Extraction finds the names and resolves
# "Dr. Chen" to the same person as "Alice Chen".
source "$(dirname "$0")/_common.sh"

section "Extraction finds and resolves the names"
run remember "Alice Chen joined Globex as head of platform engineering in Berlin." --occurred-at 2025-03-03
run remember "Dr. Chen presented the Globex platform roadmap to the board." --occurred-at 2025-11-12
run remember "Bob Ruiz moved from Initech to Globex to work with Alice Chen." --occurred-at 2026-02-10
run remember "Globex chose PostgreSQL for its search service after a review led by Bob Ruiz." --occurred-at 2026-04-01

section "Naming the entities yourself (linked even when extraction misses them)"
run remember "A. Chen signed the Initech support contract." --occurred-at 2026-06-15 \
    --entities "A. Chen:person" Initech:organization

section "What memory knows now"
run entities list
