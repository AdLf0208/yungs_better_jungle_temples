#!/usr/bin/env bash
# Offline test for tools/multiplayer.sh (bash only, no game): the census
# comparison of the host and the guest, and the mod-list refusal read of a
# host log. Run: bash tools/multiplayer_test.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=multiplayer.sh
. "$HERE/multiplayer.sh"

fails=0
check() { # <what> <got> <want>
    if [ "$2" = "$3" ]; then
        echo "ok   $1: '$2'"
    else
        echo "FAIL $1: got '$2', want '$3'"
        fails=$((fails + 1))
    fi
}

TMP=$(mktemp -d "${TMPDIR:-/tmp}/bjt-mp-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

# census_normalize: `census.py merge` output ("count<TAB>block") becomes
# "block<TAB>count", sorted by block, so the order of the tiles cannot matter.
printf '20026\tminecraft:cobblestone\n9003\tminecraft:mossy_cobblestone\n' > "$TMP/a.txt"
check "normalize line 1" "$(census_normalize < "$TMP/a.txt" | sed -n 1p)" \
    "$(printf 'minecraft:cobblestone\t20026')"
check "normalize line 2" "$(census_normalize < "$TMP/a.txt" | sed -n 2p)" \
    "$(printf 'minecraft:mossy_cobblestone\t9003')"

# census_diff: the same census read in another order is equal.
printf '9003\tminecraft:mossy_cobblestone\n20026\tminecraft:cobblestone\n' > "$TMP/b.txt"
census_diff "$TMP/a.txt" "$TMP/b.txt" >/dev/null
check "equal censuses" "$?" "0"
# One count changed is a difference, and the difference names the block.
printf '9003\tminecraft:mossy_cobblestone\n20025\tminecraft:cobblestone\n' > "$TMP/c.txt"
out=$(census_diff "$TMP/a.txt" "$TMP/c.txt")
check "a changed count" "$?" "1"
if echo "$out" | grep -q "minecraft:cobblestone"; then
    echo "ok   the difference names the block"
else
    echo "FAIL the difference names no block: $out"
    fails=$((fails + 1))
fi
# A block missing on one side is a difference too.
printf '20026\tminecraft:cobblestone\n' > "$TMP/d.txt"
census_diff "$TMP/a.txt" "$TMP/d.txt" >/dev/null
check "a missing block" "$?" "1"

# refused_by_mod_list: the guest's disconnect reason (the `menu.disconnected`
# text) is the mod-list refusal and names the mod.
{
    echo "Your mods don't match this server's."
    echo "Install these mods to join:"
    echo "betterjungletemples 0.2.2"
} > "$TMP/refused.log"
refused_by_mod_list betterjungletemples < "$TMP/refused.log"
check "a mod-list refusal names the mod" "$?" "0"
refused_by_mod_list someothermod < "$TMP/refused.log"
check "another id is not named" "$?" "1"
echo "Disconnected" > "$TMP/plain.log"
refused_by_mod_list betterjungletemples < "$TMP/plain.log"
check "a plain disconnect is not a refusal by the mod" "$?" "1"

if [ "$fails" -eq 0 ]; then
    echo "PASS: the census comparison and the mod-list refusal read"
    exit 0
fi
echo "FAIL: $fails check(s)"
exit 1
