# tools/loot.sh - the two carried chest loot tables, proved by name in game.
#
# Sourced by tools/e2e.sh; it uses the caller's `ctl`, `say`, `fail`,
# `$CONTENT` (the content folder or the built .hmod) and `$SCRATCH`.
#
# Every assertion is read from the package's own loot JSON, never from a
# golden item list:
#   * a chest placed with LootTable=<table> and LootTableSeed=<n> is opened by
#     the player (ctl interact from a standable cell; the chest menu is
#     asserted with `ctl ui`), and its slots are read back with `ctl container`;
#   * every rolled item must be a declared entry of that table, no slot may
#     hold more than the entry's declared maximum (opening a chest shuffles and
#     splits stacks, which can only lower a stack), and the per-item total
#     across the chest must stay within [min, max x the pools that declare it];
#   * the seed lists reach every declared entry at least once - chosen with
#     tools/loot_seeds.py, which replays the pin's draw order offline;
#   * a chest with no LootTable and one seeded stick yields exactly that stick,
#     so the rolled items are the table's, not the harness's;
#   * SELFTEST=1 inverts the control (a no-LootTable chest is demanded to yield
#     a carried entry), which must FAIL: the assertions are fail-capable.

# The stage sits outside the temple census box (-32..32 x, 16..112 y, -32..32 z).
LOOT_X=40
LOOT_Y=100
LOOT_Z=40

# One deterministic chest per seed (LootTableSeed). The lists cover every
# declared entry of their table at least once; verify with
#   python3 tools/loot_seeds.py --check campsite "1 2 ..." treasure "1 2 ..."
CAMPSITE_SEEDS="1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30"
TREASURE_SEEDS="1 2 3 4 5 6 7 8"

loot_seeds() { # <table> -> its seed list
    case $1 in
        campsite) echo "$CAMPSITE_SEEDS" ;;
        treasure) echo "$TREASURE_SEEDS" ;;
    esac
}

loot_json() { # <table> -> the carried table's JSON
    local rel="data/betterjungletemples/loot_table/chests/$1.json"
    if [ -d "$CONTENT" ]; then
        cat "$CONTENT/$rel"
    else
        command -v unzip >/dev/null || fail "unzip is needed to read $CONTENT"
        unzip -p "$CONTENT" "$rel"
    fi
}

# One row per declared entry: id, count min, count max, the most rolls any
# pool declaring it can make, and the fewest. The count function is 26.3's
# `modifier` array.
loot_declared() { # <table json>
    jq -r '
        . as $t
        | [.pools[].entries[]] | unique_by(.name) | .[]
        | .name as $n
        | ([.modifier[]? | select(.type == "minecraft:set_count") | .count] | first) as $c
        | ([$t.pools[] | select(any(.entries[]; .name == $n))
            | (if (.rolls | type) == "object" then .rolls.max else .rolls end)] | add // 0) as $rmax
        | ([$t.pools[] | select(any(.entries[]; .name == $n))
            | (if (.rolls | type) == "object" then .rolls.min else .rolls end)] | add // 0) as $rmin
        | [$n, (($c.min // 1) | floor), (($c.max // 1) | floor), ($rmax | floor), ($rmin | floor)] | @tsv' "$1"
}

loot_ids() { cut -f1 "$1" | sort -u; }
loot_field() { # <declared file> <id> <column 2..5>
    awk -F'\t' -v id="$2" -v col="$3" '$1 == id { print $col; exit }' "$1"
}

# The chest's non-empty slots as "item<TAB>count" lines.
loot_slots() { jq -r '.slots[]? | select(. != null) | [.item, .count] | @tsv'; }

loot_check_chest() { # <table> <declared file> <container json> <seed>
    local table=$1 declared=$2 slots=$3 seed=$4 id count max total min rolls
    [ "$(echo "$slots" | jq '[.slots[]? | select(. != null)] | length')" -ge 1 ] \
        || fail "$table seed $seed opened an empty chest"
    while IFS=$'\t' read -r id count; do
        [ -n "${id:-}" ] || continue
        max=$(loot_field "$declared" "$id" 3)
        [ -n "$max" ] \
            || fail "$table seed $seed rolled $id, which that table does not declare"
        [ "$count" -le "$max" ] \
            || fail "$table seed $seed holds $id x$count in one slot, above its declared max $max"
    done < <(echo "$slots" | loot_slots)
    for id in $(echo "$slots" | loot_slots | cut -f1 | sort -u); do
        total=$(echo "$slots" | loot_slots | awk -F'\t' -v i="$id" '$1 == i { s += $2 } END { print s + 0 }')
        min=$(loot_field "$declared" "$id" 2)
        max=$(loot_field "$declared" "$id" 3)
        rolls=$(loot_field "$declared" "$id" 4)
        [ "$total" -ge "$min" ] \
            || fail "$table seed $seed rolled $id x$total in all, below its declared min $min"
        [ "$total" -le $((max * rolls)) ] \
            || fail "$table seed $seed rolled $id x$total in all, above $max x $rolls rolls"
    done
}

loot_stage() { # a floor for the player, outside the temple's census box
    ctl tp $((LOOT_X)).5 100 $((LOOT_Z + 1)).5 >/dev/null 2>&1 || true
    ctl wait 5 >/dev/null
    ctl command "fill $((LOOT_X - 2)) $((LOOT_Y - 1)) $((LOOT_Z - 2)) $((LOOT_X + 2)) $((LOOT_Y - 1)) $((LOOT_Z + 2)) minecraft:stone" >/dev/null
    ctl wait 5 >/dev/null
}

loot_open() { # <x> <y> <z> -> the container JSON once the chest menu is open
    local x=$1 y=$2 z=$3 pos screen
    for pos in "$((x)).5 $((y + 1)) $((z + 1)).5" "$((x)).5 $((y + 1)) $((z - 1)).5" \
               "$((x + 1)).5 $((y + 1)) $((z)).5" "$((x - 1)).5 $((y + 1)) $((z)).5"; do
        ctl close >/dev/null 2>&1 || true
        ctl tp "$pos" >/dev/null 2>&1 || true
        ctl wait 15 >/dev/null
        ctl interact "$x" "$y" "$z" >/dev/null 2>&1 || true
        ctl wait 5 >/dev/null
        screen=$(ctl ui 2>/dev/null | jq -r '.screen // ""' 2>/dev/null || true)
        if [ "$screen" = container ] || [ "$screen" = station ]; then
            ctl container "$x" "$y" "$z"
            ctl close >/dev/null 2>&1 || true
            return
        fi
    done
    echo '{"slots":[]}'
}

loot_roll() { # <table> <seed> -> the opened chest's container JSON
    local table=$1 seed=$2 got
    # Clear first: setblock of the same chest state keeps the old block entity
    # (and its items), and an occupied container never rolls its table.
    ctl command "setblock $LOOT_X $LOOT_Y $LOOT_Z air" >/dev/null
    ctl command "setblock $LOOT_X $LOOT_Y $LOOT_Z minecraft:chest{LootTable:\"betterjungletemples:chests/$table\",LootTableSeed:${seed}L}" >/dev/null
    ctl wait 2 >/dev/null
    got=$(ctl command "data get block $LOOT_X $LOOT_Y $LOOT_Z LootTable" | jq -r '.chat[0] // ""')
    case "$got" in
        *"betterjungletemples:chests/$table"*) ;;
        *) fail "the placed chest does not carry betterjungletemples:chests/$table: $got" ;;
    esac
    loot_open "$LOOT_X" "$LOOT_Y" "$LOOT_Z"
}

# A chest with no LootTable at all, holding one seeded stick.
loot_control() {
    ctl command "setblock $LOOT_X $LOOT_Y $LOOT_Z air" >/dev/null
    ctl command "setblock $LOOT_X $LOOT_Y $LOOT_Z minecraft:chest{Items:[{Slot:0b,id:\"minecraft:stick\",count:1}]}" >/dev/null
    ctl wait 2 >/dev/null
    loot_open "$LOOT_X" "$LOOT_Y" "$LOOT_Z"
}

loot_phase() {
    local table json declared seen missing seed slots emerald id carried min max rolls rolls_min
    say "the carried chest loot tables roll their own entries (each by name)"
    loot_stage
    json=$SCRATCH/loot-campsite.json
    loot_json campsite > "$json"
    [ -s "$json" ] || fail "the package carries no loot_table/chests/campsite.json"

    if [ "$SELFTEST" = 1 ]; then
        # Inverted control: a chest with NO loot table must yield a carried
        # entry. It cannot, so this leg fails here - the same machinery the
        # forward assertions use is thus proved fail-capable.
        slots=$(loot_control)
        echo "$slots" | jq -c '{selftest_control: [.slots[]? | select(. != null) | "\(.item)x\(.count)"]}'
        carried=$(loot_declared "$json" | cut -f1)
        for id in $(echo "$slots" | loot_slots | cut -f1); do
            if echo "$carried" | grep -qx -- "$id"; then
                say "the no-LootTable control yielded $id; the inversion cannot fail here"
                return
            fi
        done
        fail "the no-LootTable control chest yielded nothing from betterjungletemples:chests/campsite (selftest, must fail)"
    fi

    for table in campsite treasure; do
        json=$SCRATCH/loot-$table.json
        declared=$SCRATCH/loot-$table-declared.txt
        loot_json "$table" > "$json"
        [ -s "$json" ] || fail "the package carries no loot_table/chests/$table.json"
        loot_declared "$json" > "$declared"
        [ "$(loot_ids "$declared" | wc -l)" -ge 1 ] || fail "no declared entries read from $table"
        : > "$SCRATCH/loot-$table-seen.txt"
        for seed in $(loot_seeds "$table"); do
            slots=$(loot_roll "$table" "$seed")
            echo "$slots" | jq -c --arg t "$table" --argjson s "$seed" \
                '{table: $t, seed: $s, filled: ([.slots[]? | select(. != null)] | length), items: [.slots[]? | select(. != null) | "\(.item)x\(.count)"]}'
            loot_check_chest "$table" "$declared" "$slots" "$seed"
            echo "$slots" | loot_slots | cut -f1 >> "$SCRATCH/loot-$table-seen.txt"
            if [ "$table" = treasure ]; then
                # Pool 2 always rolls 6-8 times, 2-5 emeralds each: the total
                # proves every one of those rolls ran, not just one stack.
                emerald=$(echo "$slots" | loot_slots | awk -F'\t' '$1 == "minecraft:emerald" { s += $2 } END { print s + 0 }')
                min=$(loot_field "$declared" minecraft:emerald 2)
                max=$(loot_field "$declared" minecraft:emerald 3)
                rolls=$(loot_field "$declared" minecraft:emerald 4)
                rolls_min=$(loot_field "$declared" minecraft:emerald 5)
                { [ "$emerald" -ge $((rolls_min * min)) ] && [ "$emerald" -le $((rolls * max)) ]; } \
                    || fail "treasure seed $seed holds $emerald emeralds in all, outside its $rolls_min-$rolls rolls x $min-$max"
            fi
        done
        seen=$(sort -u "$SCRATCH/loot-$table-seen.txt")
        echo "  $table: $(echo "$seen" | tr '\n' ' ')"
        missing=$(comm -23 <(loot_ids "$declared") <(echo "$seen") | tr '\n' ' ')
        [ -z "$missing" ] || fail "$table never rolled: $missing"
    done

    say "a chest with no LootTable yields only the seeded control item"
    slots=$(loot_control)
    echo "$slots" | jq -c '{control: [.slots[]? | select(. != null) | "\(.item)x\(.count)"]}'
    [ "$(echo "$slots" | jq '[.slots[]? | select(. != null)] | length')" -eq 1 ] \
        || fail "the control chest does not hold exactly one stack"
    [ "$(echo "$slots" | loot_slots)" = "$(printf 'minecraft:stick\t1')" ] \
        || fail "the control chest does not hold exactly the seeded minecraft:stick x1"
    for table in campsite treasure; do
        loot_declared "$SCRATCH/loot-$table.json" | cut -f1 | grep -qx minecraft:stick \
            && fail "minecraft:stick is a declared $table entry, so the control proves nothing"
    done
    ctl command "setblock $LOOT_X $LOOT_Y $LOOT_Z air" >/dev/null
    ctl tp 0.5 80 0.5 >/dev/null 2>&1 || true
    ctl wait 5 >/dev/null
    say "both carried chest tables roll only their declared entries, and a no-LootTable chest rolls none of them"
}
