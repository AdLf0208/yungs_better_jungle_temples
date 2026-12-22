# tools/multiplayer.sh - helpers for the two-client (LAN host + guest) leg.
#
# Sourced by tools/e2e.sh. Every function is pure (reads its arguments or
# stdin, touches no game), so tools/multiplayer_test.sh checks them offline.

# `census.py merge` output ("count<TAB>block") -> "block<TAB>count", sorted by
# block, so two censuses of the same box compare independent of tile order.
census_normalize() {
    awk -F'\t' 'NF == 2 { print $2 "\t" $1 }' | sort
}

# Compare two `census.py merge` files: a unified diff of the normalized maps,
# empty and exit 0 when they are equal, non-empty and exit 1 when they differ.
census_diff() { # <merged census A> <merged census B>
    diff -u <(census_normalize < "$1") <(census_normalize < "$2")
}

# Whether a guest's disconnect reason (the `menu.disconnected` text) is the
# mod-list refusal and names <mod id>: the server answers "Your mods don't
# match this server's." followed by "Install these mods to join:" and each
# "<id> <version>".
refused_by_mod_list() { # <mod id>  (the reason text on stdin)
    local reason id=$1
    reason=$(cat)
    printf '%s\n' "$reason" | grep -q "mods don't match" || return 1
    printf '%s\n' "$reason" | grep -q -F -- "$id"
}
