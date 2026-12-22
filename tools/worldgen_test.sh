#!/usr/bin/env bash
# Offline test for tools/worldgen.sh (bash only, no game): the /locate reply
# parse, the census box of a located temple, and the walking stage of the
# approach. Run: bash tools/worldgen_test.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=worldgen.sh
. "$HERE/worldgen.sh"

fails=0
check() { # <what> <got> <want>
    if [ "$2" = "$3" ]; then
        echo "ok   $1: '$2'"
    else
        echo "FAIL $1: got '$2', want '$3'"
        fails=$((fails + 1))
    fi
}

check "positive position" \
    "$(printf '%s' 'The nearest betterjungletemples:jungle_temple is at [32, ~, -240] (232 blocks away)' | locate_xz)" \
    "32 -240"
check "negative position" \
    "$(printf '%s' 'The nearest betterjungletemples:jungle_temple is at [-1088, ~, 944] (1264 blocks away)' | locate_xz)" \
    "-1088 944"
check "no structure reply" \
    "$(printf '%s' 'There is no structure with type "betterjungletemples:jungle_temple"' | locate_xz)" \
    ""
check "temple box at y=83" "$(worldgen_box 32 -240 83)" "0 3 -272 64 96 64"
check "temple box at y=64" "$(worldgen_box -1088 944 64)" "-1120 -16 912 64 96 64"
check "temple box from a float player y" "$(worldgen_box 32 -240 67.0)" "0 -13 -272 64 96 64"
check "stage along +x" "$(next_stage 0 0 100 0 64)" "64 0"
check "stage reaches the goal when nearer" "$(next_stage 64 0 100 0 64)" "100 0"
check "stage to a near goal" "$(next_stage 0 0 10 0 64)" "10 0"
check "stage along -z" "$(next_stage 0 0 0 -240 64)" "0 -64"
check "diagonal stage" "$(next_stage 0 0 64 48 64)" "51 38"

if [ "$fails" -eq 0 ]; then
    echo "PASS: locate parsing and the temple census box"
    exit 0
fi
echo "FAIL: $fails check(s)"
exit 1
