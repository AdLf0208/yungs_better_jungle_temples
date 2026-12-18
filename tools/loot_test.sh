#!/usr/bin/env bash
# tools/loot_test.sh - offline test of tools/loot.sh's assertion logic.
#
# Runs with bash + jq only (no game, no cargo): it feeds synthetic container
# replies to loot_check_chest against the package's real loot JSON and checks
# that every rule rejects what it must reject. The in-game leg in tools/e2e.sh
# is the real proof; this keeps the harness's own parsing honest between runs.
set -uo pipefail
PORT=$(cd "$(dirname "$0")/.." && pwd)
CONTENT=$PORT/content
SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/bjt-loot-test.XXXXXX")
trap 'rm -rf "$SCRATCH"' EXIT

say() { echo "+ $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
SELFTEST=0
# shellcheck source=tools/loot.sh
. "$PORT/tools/loot.sh"

loot_json campsite > "$SCRATCH/campsite.json"
loot_declared "$SCRATCH/campsite.json" > "$SCRATCH/campsite-declared.txt"
loot_json treasure > "$SCRATCH/treasure.json"
loot_declared "$SCRATCH/treasure.json" > "$SCRATCH/treasure-declared.txt"

# A container holding one stack of each declared entry at its minimum count.
valid() { # <declared file>
    awk -F'\t' '{ printf "{\"item\":\"%s\",\"count\":%s}\n", $1, $2 }' "$1" \
        | jq -s '{slots: .}'
}

pass_case() { # <label> <table> <declared> <container> <seed>
    local label=$1
    if ( loot_check_chest "$2" "$3" "$4" "$5" ) >/dev/null 2>&1; then
        say "ok: $label"
    else
        fail "$label was rejected: $(loot_check_chest "$2" "$3" "$4" "$5" 2>&1)"
    fi
}

reject_case() { # <label> <table> <declared> <container> <seed>
    local label=$1 out
    if out=$( ( loot_check_chest "$2" "$3" "$4" "$5" ) 2>&1 ); then
        fail "$label was accepted: $out"
    fi
    say "ok (rejected): $label -> ${out#FAIL: }"
}

for table in campsite treasure; do
    declared=$SCRATCH/$table-declared.txt
    good=$(valid "$declared")
    pass_case "$table: every entry at its minimum" "$table" "$declared" "$good" 1

    first=$(head -n1 "$declared" | cut -f1)
    reject_case "$table: an undeclared item ($first chest + minecraft:stick)" "$table" "$declared" \
        "$(echo "$good" | jq '.slots += [{"item":"minecraft:stick","count":1}]')" 1

    max=$(head -n1 "$declared" | cut -f3)
    reject_case "$table: one slot above $first's max" "$table" "$declared" \
        "$(echo "$good" | jq --arg i "$first" --argjson c "$((max + 1))" '.slots += [{"item":$i,"count":$c}]')" 1

    multi=$(awk -F'\t' '$2 > 1 { print $1; exit }' "$declared")
    if [ -n "$multi" ]; then
        min=$(loot_field "$declared" "$multi" 2)
        reject_case "$table: $multi total below its min" "$table" "$declared" \
            "$(echo "$good" | jq --arg i "$multi" --argjson c "$((min - 1))" '.slots = [.slots[] | select(.item != $i)] + [{"item":$i,"count":$c}]')" 1
    fi

    rolls=$(head -n1 "$declared" | cut -f4)
    reject_case "$table: $first total above max x rolls" "$table" "$declared" \
        "$(echo "$good" | jq --arg i "$first" --argjson c "$max" --argjson n "$((rolls + 1))" '.slots = [.slots[] | select(.item != $i)] + [range(0; $n) | {"item":$i,"count":$c}]')" 1

    reject_case "$table: an empty chest" "$table" "$declared" '{"slots":[]}' 1
done

echo "PASS: loot.sh accepts a declared chest and rejects undeclared, oversized, under-min and over-roll totals"
