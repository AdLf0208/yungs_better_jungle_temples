#!/usr/bin/env bash
# In-game check for the betterjungletemples content `.hmod`.
#
# The temple is placed through the game's own `/place structure` in **The End**
# around the spawn island: a generated arena (the chunks exist before the
# command), no vanilla jungle temple can be there, and the ground is end stone,
# so every counted block is the structure's.
#
# One leg per run:
#   MODE=place    (default) place `betterjungletemples:jungle_temple` and assert
#                 the temple stands: its blocks are there, its **placeholders are
#                 gone** (the mod's own processor lists replaced them), no jigsaw
#                 block is left, its chest holds loot from its own loot tables,
#                 and `/locate structure` finds a world-generated one. It also
#                 reads the placed cave vines' *state*: YUNG's processor gives
#                 them a random age and 25% berries, so at least one of the 16
#                 nearest must have age>0 and one must have berries=true.
#   MODE=vanilla  the same command with `minecraft:jungle_pyramid`: the vanilla
#                 temple places (cobblestone) while none of our markers appear —
#                 so the assertions above are about *our* structure.
#   MODE=absent   the same commands with **no content mod loaded**: our id is
#                 refused by `/place` and `/locate`, and nothing of ours exists,
#                 while the vanilla id still places.
#
# SELFTEST=1 runs MODE=place with the carried-loot phase inverted: a chest with
# no LootTable is demanded to yield a carried-table entry (it cannot), so the run
# MUST fail with a `FAIL:` verdict - proving the loot assertions are not vacuous.
# The placeholders' own inversion stays later in the script (granite must still
# be there); with the loot inversion failing first it is reached only if that
# inversion ever passes.
#
# The place leg also proves the carried archaeology loot end to end: the
# challenge-room template is placed as a template, its suspicious gravel's
# block entity names betterjungletemples:archaeology/emerald, and brushing one
# (brush in hand, reachable face, use button held) turns it into gravel and
# drops exactly one emerald. A bare suspicious gravel (no loot table) is
# brushed the same way and drops none, so both assertions can fail.
#
# Logs: ports/_shared/evidence/betterjungletemples/. Run hosted (Tier G):
#   ports/tools/gh-slice.sh prepare betterjungletemples
#   ports/tools/gh-slice.sh dispatch betterjungletemples
#   ports/tools/gh-slice.sh watch-bg betterjungletemples <run-id>
#   ports/tools/gh-slice.sh await betterjungletemples <run-id>
#   ports/tools/gh-slice.sh mirror betterjungletemples <run-id>
set -uo pipefail

PORT=$(cd "$(dirname "$0")/.." && pwd)
CAMPAIGN=$(cd "$PORT/../.." && pwd)
ROOT=$CAMPAIGN/ports
[ -n "${CTL:-}" ] || { eval "$("$ROOT/tools/shared-bin.sh" env)"; }
GAME=${GAME:-}
# The prepared 26.3 resources: `HORIZON_RES`, the checkout's own copy, or the
# campaign's (chipped and the shared-binary guide use the same order).
RES=${RES:-${HORIZON_RES:-}}
if [ -z "$RES" ]; then
    for candidate in "$CAMPAIGN/horizon/.local/horizon-client/26.3" \
                     "$CAMPAIGN/../horizon/.local/horizon-client/26.3"; do
        [ -d "$candidate/assets" ] && { RES=$candidate; break; }
    done
fi
SOCK=${SOCK:-${E2E_TMP:-/tmp/opencode}/betterjungletemples-e2e.sock}
CONTENT=${CONTENT:-$PORT/content}
MODE=${MODE:-place}
SELFTEST=${SELFTEST:-0}
CONTROL_FAIL=${CONTROL_FAIL:-0}
# Re-roll leg: MODE=reroll adds an assertion that the four flagged processors'
# output stairs read a facing/half different from the 0.2.1 placeholder states.
# The reference is the states 0.2.1 places (keep_properties copies the
# placeholder's facing/half), captured once with CAPTURE_REF=1 against 0.2.1.
REROLLED_REF=${REROLLED_REF:-$PORT/tools/reroll-ref.json}
CAPTURE_REF=${CAPTURE_REF:-0}

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
# CONTENT is the content mod: the folder (`content/`, `horizon-mod.toml`+data)
# or the built package (`content/betterjungletemples.hmod`). Both load through
# `--dev-mod`, so the delivered file is proved too.
if [ -d "$CONTENT" ]; then
    [ -f "$CONTENT/horizon-mod.toml" ] || { echo "missing content mod: $CONTENT" >&2; exit 1; }
else
    [ -f "$CONTENT" ] || { echo "missing content mod: $CONTENT" >&2; exit 1; }
fi

mkdir -p "${E2E_TMP:-/tmp/opencode}"
SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/bjt-e2e.XXXXXX")
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$SCRATCH/game"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { echo "+ $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

cleanup() {
    local status=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" 2>/dev/null || true
    echo "EXIT:$status"
}
trap cleanup EXIT

# The temple lands around the End spawn island; this box held all of it when
# measured (20,026 cobblestone of it) and is 64 x 96 x 64 = 96 tile reads.
BOX=(-32 16 -32 64 96 64)
CENSUS=$SCRATCH/census.jsonl

census() {
    : > "$CENSUS"
    while read -r x1 y1 z1 x2 y2 z2; do
        ctl blocks "$x1" "$y1" "$z1" "$x2" "$y2" "$z2" >> "$CENSUS" 2>/dev/null || true
    done < <("$PORT/tools/census.py" tiles "${BOX[@]}")
    local total
    total=$("$PORT/tools/census.py" merge "$CENSUS" | awk '{s+=$1} END {print s+0}')
    [ "$total" -gt 1000 ] || fail "the box reads $total non-air blocks: the arena is not loaded"
    echo "  box: $total non-air blocks"
}
count() { "$PORT/tools/census.py" get "$CENSUS" "$1"; }
at_least() {
    local got
    got=$(count "$1")
    [ "$got" -ge "$2" ] || fail "$1 is $got, expected at least $2"
    echo "  $1 = $got (>= $2)"
}
is_zero() {
    local got
    got=$(count "$1")
    [ "$got" -eq 0 ] || fail "$1 is $got, expected none"
    echo "  $1 = 0"
}

DEV_ARGS=()
if [ "$CONTROL_FAIL" = 1 ]; then
    MODE=absent
fi
[ "$MODE" = absent ] || DEV_ARGS=(--dev-mod "$CONTENT")

# The carried chest loot tables' own proof (chest by table name, declared
# entries, no-LootTable control, SELFTEST inversion): tools/loot.sh.
# shellcheck source=tools/loot.sh
. "$PORT/tools/loot.sh"

cd "$SCRATCH"
# --offscreen renders (and screenshots) when the caller has a display and a
# shots dir (the hosted e2e job sets both); --headless otherwise.
RENDER=--headless
[ -n "${DISPLAY:-}" ] && [ -n "${SHOT_DIR:-}" ] && RENDER=--offscreen
say "launch (The End, creative, $RENDER, mode=$MODE selftest=$SELFTEST)"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world "BJT-$MODE-$SELFTEST" \
    --seed 20261118 --creative "$RENDER" --wait --game-dir "$SCRATCH/game" \
    --resources "$RES" "${DEV_ARGS[@]}" || fail "the game did not launch"
ctl wait-ready 180

say "the End spawn island (a generated arena)"
ctl command "execute in minecraft:the_end run tp @s 0.5 80 0.5" >/dev/null
ctl wait 40
ctl command "execute in minecraft:the_end run kill @e[type=minecraft:ender_dragon]" >/dev/null 2>&1 || true
ctl command "execute in minecraft:the_end run kill @e[type=minecraft:end_crystal]" >/dev/null 2>&1 || true
ctl state | jq -c '{dimension, pos: .player.position}'
[ "$(ctl state | jq -r '.dimension')" = "minecraft:the_end" ] || fail "the player is not in the End"

if [ "$MODE" = place ]; then
    loot_phase
fi

if [ "$MODE" = absent ]; then
    # ---------------------------------------------------------------- absent
    say "our structure id is unknown without the content mod"
    reply=$(ctl command "execute in minecraft:the_end run place structure betterjungletemples:jungle_temple 0 64 0")
    echo "$reply" | jq -c '.chat'
    if echo "$reply" | grep -q "Generated structure"; then
        fail "place structure betterjungletemples:jungle_temple succeeded without the content mod"
    fi
    if [ "$CONTROL_FAIL" = 1 ]; then
        fail "control: without --dev-mod betterjungletemples:jungle_temple is unknown ($(echo "$reply" | jq -r '.chat[0] // ""')), so the default run's temple is the package's"
    fi
    reply=$(ctl command "locate structure betterjungletemples:jungle_temple")
    echo "$reply" | jq -c '.chat'
    if echo "$reply" | grep -q "betterjungletemples:jungle_temple is at"; then
        fail "locate found our structure without the content mod"
    fi
    say "the same commands still work for vanilla (the arena and the harness are fine)"
    ctl command "execute in minecraft:the_end run place structure minecraft:jungle_pyramid 0 64 0" | jq -c '.chat'
    ctl wait 40
    census
    at_least minecraft:cobblestone 100
    for marker in minecraft:infested_cobblestone minecraft:mossy_stone_bricks \
                  minecraft:moss_block minecraft:cave_vines minecraft:hanging_roots; do
        is_zero "$marker"
    done
    echo "PASS: without the content mod our structure cannot be placed or found, while the vanilla temple still places"
    exit 0
fi

# ------------------------------------------------------------------ place it
# 26.3's vanilla jungle temple: the structure is `minecraft:jungle_pyramid`
# (its structure set is `minecraft:jungle_temples`).
if [ "$MODE" = vanilla ]; then id=minecraft:jungle_pyramid; else id=betterjungletemples:jungle_temple; fi
say "place structure $id 0 64 0 (The End)"
reply=$(ctl command "execute in minecraft:the_end run place structure $id 0 64 0")
echo "$reply" | jq -c '.chat'
echo "$reply" | grep -q "Generated structure" || fail "/place structure $id did not report a generated structure"
ctl wait 40

say "census of the box around it"
census

if [ "$MODE" = vanilla ]; then
    say "the vanilla temple is there, and none of ours is"
    at_least minecraft:cobblestone 100
    for marker in minecraft:infested_cobblestone minecraft:mossy_stone_bricks \
                  minecraft:moss_block minecraft:grass_block minecraft:cave_vines \
                  minecraft:hanging_roots minecraft:orange_stained_glass minecraft:pink_concrete; do
        is_zero "$marker"
    done
    echo "PASS: minecraft:jungle_pyramid places its own blocks and none of betterjungletemples'"
    exit 0
fi

say "the temple stands: its own blocks, from its 127 templates and 17 pools"
at_least minecraft:cobblestone 5000
at_least minecraft:mossy_cobblestone 2000
at_least minecraft:mossy_stone_bricks 500
at_least minecraft:stone_bricks 200
at_least minecraft:infested_cobblestone 300
at_least minecraft:mossy_stone_brick_stairs 50
at_least minecraft:cobblestone_slab 50

say "its processor lists ran: every placeholder is replaced"
if [ "$SELFTEST" = 1 ]; then
    # The template palette is granite and red sandstone; the mod's own lists
    # replace all of it. A run that still finds granite did not process the
    # pieces, and this run must fail here.
    at_least minecraft:polished_granite 1
fi
for placeholder in minecraft:polished_granite minecraft:polished_granite_stairs \
                   minecraft:smooth_red_sandstone minecraft:red_sandstone \
                   minecraft:red_sandstone_stairs minecraft:orange_stained_glass \
                   minecraft:green_stained_glass minecraft:pink_concrete \
                   minecraft:blue_concrete minecraft:jigsaw; do
    is_zero "$placeholder"
done

say "the granite / red-sandstone placeholder picks reached their rare outcomes"
at_least minecraft:moss_block 1
at_least minecraft:mossy_cobblestone_stairs 20

say "the cave vines carry YUNG's random age and 25% berries"
# CaveVineDecorationProcessor draws age 0..25 and berries with 25% chance
# (FINDINGS.md). The carried pick lists one state per (age, berries) pair, 104
# in all, so test the *state* with vanilla `execute if block ...[props]`, not
# the block id: a pick keeping the default state still places cave_vines and
# would pass a block-id census. `ctl block` reports ids only at this pin.
vines=$(ctl find-block minecraft:cave_vines 64)
echo "$vines" | jq -c '{count, nearest: (.nearest | .[:16])}'
vine_count=$(echo "$vines" | jq -r '.count')
[ "$vine_count" -ge 16 ] || fail "find-block cave_vines found $vine_count, expected at least 16"
aged=0
berried=0
while read -r vx vy vz; do
    [ -n "${vx:-}" ] || continue
    id=$(ctl block "$vx" "$vy" "$vz" | jq -r '.block // ""')
    echo "  $vx $vy $vz -> $id"
    [ "$id" = minecraft:cave_vines ] || fail "find-block returned a non-cave-vine at $vx $vy $vz"
    reply=$(ctl command "execute in minecraft:the_end run execute if block $vx $vy $vz minecraft:cave_vines[berries=true] run say BJT_BERRY")
    echo "$reply" | jq -c '.chat'
    echo "$reply" | grep -q 'BJT_BERRY' && berried=$((berried + 1))
    reply=$(ctl command "execute in minecraft:the_end run execute unless block $vx $vy $vz minecraft:cave_vines[age=0] run say BJT_AGED")
    echo "$reply" | jq -c '.chat'
    echo "$reply" | grep -q 'BJT_AGED' && aged=$((aged + 1))
done < <(echo "$vines" | jq -r '.nearest[]? | .pos | @tsv')
echo "  of 16 nearest cave vines: $aged with age>0, $berried with berries=true"
# A vine can grow a little age from vanilla random ticks during the leg (the
# 0.2.0 control showed one), so require the clear majority the 104-state pick
# produces, and at least one berried vine (0.2.0 showed none).
[ "$aged" -ge 5 ] || fail "only $aged of 16 cave vines have age>0: the pick's states list did not run"
[ "$berried" -ge 1 ] || fail "no placed cave vine has berries=true: the pick's states list did not run"

say "the chests are there and hold the mod's loot tables"
chests=$(ctl find-block minecraft:chest 96)
echo "$chests" | jq -c '{count, nearest: (.nearest | .[:2])}'
[ "$(echo "$chests" | jq -r '.count')" -ge 1 ] || fail "no chest in the placed temple"
# 0b14f8a unpacks a chest's loot table when a player opens it, not when the
# structure places it: stand in an adjacent cell and `ctl interact`, then read
# the menu (a chest embedded in a wall refuses some faces: try all four).
open_chest() { # x y z -> container JSON with items, or {"slots":[]}
    local x=$1 y=$2 z=$3 pos reply
    for pos in "$((x)).5 $((y + 1)) $((z + 1)).5" "$((x)).5 $((y + 1)) $((z - 1)).5" \
               "$((x + 1)).5 $((y + 1)) $((z)).5" "$((x - 1)).5 $((y + 1)) $((z)).5"; do
        ctl tp $pos >/dev/null 2>&1 || true
        ctl wait 15 >/dev/null
        ctl interact "$x" "$y" "$z" >/dev/null 2>&1 || true
        ctl wait 5 >/dev/null
        reply=$(ctl container "$x" "$y" "$z" 2>/dev/null || true)
        if echo "$reply" | jq -e '(.slots | type) == "array" and ([.slots[] | select(. != null)] | length) > 0' >/dev/null 2>&1; then
            echo "$reply"
            return
        fi
    done
    echo '{"slots":[]}'
}
slots='{"slots":[]}'
rolled=0
while read -r cx cy cz; do
    [ -n "${cx:-}" ] || continue
    loot=$(ctl command "data get block $cx $cy $cz LootTable" | jq -r '.chat[0] // ""')
    case "$loot" in
        *"betterjungletemples:chests/"*) ;;
        *) echo "chest $cx $cy $cz carries $loot, not a carried table"; continue ;;
    esac
    echo "chest $cx $cy $cz table $loot"
    slots=$(open_chest "$cx" "$cy" "$cz")
    echo "$slots" | jq -c '{filled: ([.slots[] | select(. != null)] | length), items: [.slots[] | select(. != null) | .item]}'
    [ "$(echo "$slots" | jq -r '[.slots[] | select(. != null)] | length')" -ge 1 ] && { rolled=1; break; }
done < <(echo "$chests" | jq -r '.nearest[]? | .pos | @tsv')
[ "$rolled" = 1 ] || fail "no carried betterjungletemples chest rolled its loot table"
echo "$slots" | jq -r '[.slots[] | select(. != null) | .item] | join(",")' \
    | grep -Eq 'minecraft:(bamboo|bone|rotten_flesh|iron_ingot|saddle|iron_horse_armor|diamond|gold_ingot)' \
    || fail "the chest holds nothing from betterjungletemples:chests/campsite or /treasure"

say "the structure set places it in real world generation"
# `/locate` searches the executing level: run it in the Overworld, where the
# structure's biome tag lives (the player is still in the End arena).
located=$(ctl command "execute in minecraft:overworld run locate structure betterjungletemples:jungle_temple")
echo "$located" | jq -c '.chat'
echo "$located" | grep -q "betterjungletemples:jungle_temple is at" \
    || fail "locate structure did not find a world-generated betterjungletemples:jungle_temple"
echo "$located" | grep -Eq '[0-9]+ blocks away' \
    || fail "locate structure found no position"

say "locate itself works: a vanilla structure the world always has"
control=$(ctl command "execute in minecraft:overworld run locate structure minecraft:mineshaft")
echo "$control" | jq -c '.chat'
echo "$control" | grep -q "minecraft:mineshaft is at" \
    || fail "locate structure minecraft:mineshaft found nothing, so the check above proves nothing"

if [ "$MODE" = reroll ]; then
    say "randomize_facing / randomize_half re-roll the affected stairs"
    # `find-block` returns only the 16 nearest positions, so sample from five
    # vantage points across the placed temple and compare each stair at the
    # same position to the reference (0.2.1 kept the placeholder's properties).
    STAIR_POS=$SCRATCH/stair-pos.txt
    STAIR_STATES=$SCRATCH/stair-states.txt
    : > "$STAIR_POS"
    for vantage in "0.5 80 0.5" "24.5 80 0.5" "-24.5 80 0.5" "0.5 80 24.5" "0.5 80 -24.5"; do
        ctl tp $vantage >/dev/null 2>&1 || true
        ctl wait 5 >/dev/null
        ctl find-block minecraft:mossy_cobblestone_stairs 64 2>/dev/null \
            | jq -r '.nearest[]? | .pos | @tsv' >> "$STAIR_POS"
    done
    sort -u -n -k1,1 -k2,2 -k3,3 "$STAIR_POS" -o "$STAIR_POS"
    stair_state() { # x y z -> "half|facing", read with vanilla state predicates
        local x=$1 y=$2 z=$3 h=none f=none h_ f_
        for h_ in top bottom; do
            ctl command "execute in minecraft:the_end run execute if block $x $y $z minecraft:mossy_cobblestone_stairs[half=$h_] run say BJT_Y" 2>/dev/null \
                | grep -q BJT_Y && h=$h_
        done
        for f_ in north south east west; do
            ctl command "execute in minecraft:the_end run execute if block $x $y $z minecraft:mossy_cobblestone_stairs[facing=$f_] run say BJT_Y" 2>/dev/null \
                | grep -q BJT_Y && f=$f_
        done
        echo "$h|$f"
    }
    : > "$STAIR_STATES"
    while read -r x y z; do
        [ -n "${x:-}" ] || continue
        echo "$x $y $z $(stair_state "$x" "$y" "$z")" >> "$STAIR_STATES"
    done < "$STAIR_POS"
    echo "  sampled $(wc -l < "$STAIR_STATES") mossy_cobblestone_stairs positions"
    if [ "$CAPTURE_REF" = 1 ]; then
        cp "$STAIR_STATES" "$REROLLED_REF"
        echo "  captured the 0.2.1 placeholder states to $REROLLED_REF"
        echo "PASS: captured the reference; no assertion in capture mode"
        exit 0
    fi
    [ -f "$REROLLED_REF" ] || fail "missing re-roll reference $REROLLED_REF (run CAPTURE_REF=1 against 0.2.1 first)"
    changed=0
    compared=0
    while read -r x y z half face; do
        ref=$(awk -v x="$x" -v y="$y" -v z="$z" '$1==x && $2==y && $3==z {print $4, $5}' "$REROLLED_REF")
        [ -n "$ref" ] || continue
        compared=$((compared + 1))
        [ "$ref" = "$half $face" ] || { changed=$((changed + 1)); echo "    $x $y $z: ref($ref) -> now($half $face)"; }
    done < "$STAIR_STATES"
    echo "  re-rolled $changed of $compared stairs vs the 0.2.1 placeholder states"
    [ "$compared" -ge 8 ] || fail "only $compared positions matched the reference: the harness did not sample enough affected stairs"
    [ "$changed" -ge 1 ] || fail "$changed re-rolled properties: the placeholder facing/half was kept, so the pick's states list did not re-roll"
    echo "PASS: the affected stairs re-roll their facing/half (0.2.1 keeps the placeholder's)"
    exit 0
fi

# ---------------------------------------------------------------- archaeology
# The carried archaeology table end to end. The challenge-room template holds
# 8 `minecraft:suspicious_gravel` block entities naming
# `betterjungletemples:archaeology/emerald`; brushing one the way a player does
# (a brush in hand, a reachable face, the use button held for 10 strokes of the
# pin's `BrushItem.onUseTick`) completes it into gravel and drops one emerald.
say "the carried archaeology loot: brushing the emerald gravel"

# The standable cell beside a face: air at the feet and the head, a floor below.
standable() { # x y z
    local x=$1 y=$2 z=$3 below
    [ "$(ctl block "$x" "$y" "$z" | jq -r '.block // ""')" = minecraft:air ] || return 1
    [ "$(ctl block "$x" "$((y + 1))" "$z" | jq -r '.block // ""')" = minecraft:air ] || return 1
    below=$(ctl block "$x" "$((y - 1))" "$z" | jq -r '.block // ""')
    [ "$below" != minecraft:air ]
}

# emerald_total: emeralds in the inventory plus emerald item entities nearby.
emerald_total() {
    local inv ground
    inv=$(ctl inventory | jq -r '.counts["minecraft:emerald"] // 0')
    ground=$(ctl entities 24 2>/dev/null \
        | jq -r '[.entities[]? | select(.kind == "item" and .item.item == "minecraft:emerald") | .item.count] | add // 0')
    echo $((inv + ground))
}

# brush_at X Y Z: aim at a face from a standable neighbour and hold the use
# button; echoes the face once the block is no longer suspicious gravel.
brush_at() {
    local x=$1 y=$2 z=$3 face nx ny nz
    for face in north south east west up down; do
        nx=$x; ny=$y; nz=$z
        case $face in
            north) nz=$((z - 1)) ;;
            south) nz=$((z + 1)) ;;
            east)  nx=$((x + 1)) ;;
            west)  nx=$((x - 1)) ;;
            up)    ny=$((y + 1)) ;;
            down)  ny=$((y - 1)) ;;
        esac
        standable "$nx" "$ny" "$nz" || continue
        ctl tp "$((nx)).5 $ny $((nz)).5" >/dev/null 2>&1 || continue
        ctl wait 5 >/dev/null
        ctl interact "$x" "$y" "$z" "$face" --hold 10 >/dev/null 2>&1 || continue
        ctl wait 10 >/dev/null
        if [ "$(ctl block "$x" "$y" "$z" | jq -r '.block // ""')" != minecraft:suspicious_gravel ]; then
            echo "$face"
            return 0
        fi
    done
    return 1
}

ctl close >/dev/null 2>&1 || true
# Night vision so the frames taken below read in the enclosed room.
ctl command "execute in minecraft:the_end run effect give @s minecraft:night_vision 600 0 true" >/dev/null 2>&1 || true
# Put the room in the air above the temple, so its layout is the template's and
# nothing of the placed temple can be mistaken for it.
ctl command "execute in minecraft:the_end run place template betterjungletemples:challenge_room/challenge_room_emerald_gravel_l 0 160 0" | jq -c '.chat'
ctl wait 20
ctl tp 0.5 170 0.5 >/dev/null
ctl wait 40
gravel=$(ctl find-block minecraft:suspicious_gravel 48)
echo "$gravel" | jq -c '{count}'
[ "$(echo "$gravel" | jq -r '.count')" -ge 8 ] \
    || fail "the placed challenge room has $(echo "$gravel" | jq -r '.count') suspicious gravel, expected its 8"

# One of them carries the carried table in its block entity.
target=$(echo "$gravel" | jq -r '.nearest[0].pos | @tsv')
read -r tx ty tz <<< "$target"
loot=$(ctl command "data get block $tx $ty $tz LootTable" | jq -r '.chat[0] // ""')
echo "  $tx $ty $tz LootTable: $loot"
case "$loot" in
    *"betterjungletemples:archaeology/emerald"*) ;;
    *) fail "the suspicious gravel at $tx $ty $tz carries no betterjungletemples:archaeology/emerald: $loot" ;;
esac

ctl give minecraft:brush 1 >/dev/null
ctl select minecraft:brush >/dev/null
ctl close >/dev/null 2>&1 || true
before=$(emerald_total)
face=$(brush_at "$tx" "$ty" "$tz") || fail "no face of the suspicious gravel at $tx $ty $tz could be brushed from a standable neighbour"
# The camera is still aimed at the block it just brushed: the frame shows the
# completed block (plain gravel) beside the dropped emerald if it is still there.
if [ -n "${SHOT_DIR:-}" ]; then
    mkdir -p "$SHOT_DIR"
    ctl screenshot "$SHOT_DIR/arch-after-$tx-$ty-$tz.png" >/dev/null \
        || echo "  after screenshot failed (recorded; no visual claim)" >&2
fi
ctl wait 60
after=$(emerald_total)
echo "  brushed $tx $ty $tz from $face: emeralds $before -> $after"
[ $((after - before)) -eq 1 ] \
    || fail "brushing the carried suspicious gravel yielded $((after - before)) emeralds, expected exactly 1"

# The differential: a suspicious gravel with no loot table, brushed the same
# way at the same position, must yield nothing.
ctl command "execute in minecraft:the_end run setblock $tx $ty $tz minecraft:suspicious_gravel" | jq -c '.chat'
ctl wait 5
# The same aim now frames the bare suspicious gravel (dusted 0) before the
# control brush, so the two frames are the same block with and without loot.
if [ -n "${SHOT_DIR:-}" ]; then
    ctl screenshot "$SHOT_DIR/arch-control-before-$tx-$ty-$tz.png" >/dev/null \
        || echo "  control screenshot failed (recorded; no visual claim)" >&2
fi
base=$after
face2=$(brush_at "$tx" "$ty" "$tz") || fail "the bare suspicious gravel could not be brushed"
ctl wait 60
control=$(emerald_total)
echo "  bare suspicious gravel brushed from $face2: emeralds $base -> $control"
[ "$control" -eq "$base" ] \
    || fail "a suspicious gravel with no loot table yielded $((control - base)) emeralds: the emerald is not the carried table's"
[ "$(ctl block "$tx" "$ty" "$tz" | jq -r '.block // ""')" = minecraft:gravel ] \
    || fail "the brushed block at $tx $ty $tz did not become gravel"

echo "PASS: the temple places (its blocks, no placeholders, no jigsaw, its loot), the structure set generates it, the vanilla temple is a different one, and its carried archaeology gravel brushes into exactly one emerald"
exit 0
