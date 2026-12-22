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
# And it enters a world-generated temple: `/locate` gives the position of the
# one the structure set generated, the player walks there with `ctl goto` in
# short stages (ordinary movement: the server's chunk tickets follow it, which
# a teleport never does), the streamed chunks are censused (its markers
# present, no template placeholder) and a chest the game placed is opened and
# checked against its own carried table.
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
# The world-generated temple entry. Every teleport measured at this pin
# empties the client's chunk map and nothing re-requests it: a raw `ctl tp` is
# a client position write (the server's chunk tickets never move), and even
# the vanilla `/tp` command's chunk-loading path leaves it at 0 chunks (runs
# 50967505044, 50969466554, 50971871815, 50973486122, 50974413823,
# 50977794083, 50980551721). Ordinary movement does move the tickets, so the
# phase walks to the temple with `ctl goto` in stages. WORLDGEN_ENTRY=0 skips
# the phase.
WORLDGEN_ENTRY=${WORLDGEN_ENTRY:-1}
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

census_with() { # <ctl function> <out file> [x y z dx dy dz] (default: BOX)
    local run=$1 out=$2
    shift 2
    local box=("$@")
    [ ${#box[@]} -eq 6 ] || box=("${BOX[@]}")
    : > "$out"
    while read -r x1 y1 z1 x2 y2 z2; do
        "$run" blocks "$x1" "$y1" "$z1" "$x2" "$y2" "$z2" >> "$out" 2>/dev/null || true
    done < <("$PORT/tools/census.py" tiles "${box[@]}")
    local total
    total=$("$PORT/tools/census.py" merge "$out" | awk '{s+=$1} END {print s+0}')
    [ "$total" -gt 1000 ] || fail "the box reads $total non-air blocks: the arena is not loaded"
    echo "  box: $total non-air blocks"
}
census() { census_with ctl "$CENSUS" "$@"; }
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

DEV_ARGS=()
if [ "$CONTROL_FAIL" = 1 ]; then
    MODE=absent
fi
[ "$MODE" = absent ] || DEV_ARGS=(--dev-mod "$CONTENT")

# The carried chest loot tables' own proof (chest by table name, declared
# entries, no-LootTable control, SELFTEST inversion): tools/loot.sh.
# shellcheck source=tools/loot.sh
. "$PORT/tools/loot.sh"
# The /locate parse and temple box of the world-generated phase: tools/worldgen.sh.
# shellcheck source=tools/worldgen.sh
. "$PORT/tools/worldgen.sh"
# The census comparison and refusal read of the two-client leg: tools/multiplayer.sh.
# shellcheck source=tools/multiplayer.sh
. "$PORT/tools/multiplayer.sh"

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

# --------------------------------------- world-generated temple: enter it
# Every temple below is placed by this harness. This phase enters the one the
# structure set actually generated in the world: `/locate` gives its position,
# the player walks there, the streamed chunks are censused, and a chest is
# opened where the game, not the harness, put it. `infested_cobblestone` is a
# marker no vanilla jungle pyramid has; the placeholders are the templates' own
# palette, so zero of them proves the processor lists ran in generation too.
# It runs BEFORE the End leg on purpose: once the player leaves the Overworld,
# the client never streams chunks again on the return jump (measured at this
# pin: run 50971871815 read 0 chunks at the spawn after coming back).
worldgen_phase() {
say "a world-generated temple: enter it where the structure set put it"
ctl close >/dev/null 2>&1 || true
gen=$(ctl command "execute in minecraft:overworld run locate structure betterjungletemples:jungle_temple")
echo "$gen" | jq -c '.chat'
echo "$gen" | grep -q "betterjungletemples:jungle_temple is at" \
    || fail "locate structure found no world-generated betterjungletemples:jungle_temple to enter"
gw=$(echo "$gen" | jq -r '.chat[0] // ""' | locate_xz)
[ -n "$gw" ] || fail "could not parse the located position from: $(echo "$gen" | jq -r '.chat[0]')"
read -r gx gz <<< "$gw"
stream_settle() { # waits on the client's own readout; echoes "<chunks> <queued> <terrain>"
    # `ctl status` is the reply with the chunk fields (`chunks`, `streaming`,
    # `terrain_loading`); `ctl state` is the agent state and has none of them.
    local st queued=-1 chunks=0 terrain=true
    for _ in $(seq 1 120); do
        st=$(ctl status)
        queued=$(echo "$st" | jq -r '.streaming.queued // 0')
        chunks=$(echo "$st" | jq -r '.chunks // 0')
        terrain=$(echo "$st" | jq -r '.terrain_loading // false')
        [ "$queued" -eq 0 ] && [ "$chunks" -ge 25 ] && [ "$terrain" = false ] && break
        ctl wait 20 >/dev/null
    done
    echo "$chunks $queued $terrain"
}
# The temple is far from spawn. A teleport never streams the destination at
# this pin: `ctl tp` is a raw client position write (control.rs "tp"), so the
# server's chunk tickets never move (guest.rs ticket_chunk: "Teleporting does
# not move them"), and the vanilla `/tp` command's chunk-loading path does not
# help either (measured in runs 50967505044..50980551721: 0 chunks after every
# jump, even back at the already-streamed spawn). `ctl goto` walks with the
# player's own movement, which does move them - so approach on foot in short
# stages, each inside the loaded view, re-aiming from the current surface y.
stands_near() { # x z [r] -> true within r (default 48) blocks in x and z
    local px pz dx dz
    read -r px pz <<< "$(ctl state | jq -r '"\(.player.position[0]|floor) \(.player.position[2]|floor)"')"
    dx=$(( px > $1 ? px - $1 : $1 - px ))
    dz=$(( pz > $2 ? pz - $2 : $2 - pz ))
    [ "$dx" -le "${3:-48}" ] && [ "$dz" -le "${3:-48}" ]
}
walk_to() { # gx gz: staged ctl goto; fails if it cannot arrive in stages
    local gx=$1 gz=$2 step=${WALK_STAGE:-64} px py pz tx tz ty reply tries round=0
    while :; do
        round=$((round + 1))
        [ "$round" -le 200 ] || fail "walking to $gx,$gz did not arrive in 200 stages"
        read -r px py pz < <(ctl state | jq -r '.player.position | @tsv')
        stands_near "$gx" "$gz" 8 && break
        read -r tx tz <<< "$(next_stage "$px" "$pz" "$gx" "$gz" "$step")"
        tries=0
        while :; do
            tries=$((tries + 1))
            ty=$(ctl state | jq -r '.player.position[1] | round')
            say "goto $tx $ty $tz --near 8 --timeout 600 (stage $round.$tries, $step-block step)"
            reply=$(ctl goto "$tx" "$ty" "$tz" --near 8 --timeout 600)
            echo "  $(echo "$reply" | jq -c '{arrived, position, distance, horizontal_distance, warning, error}')"
            dump_state "after the stage"
            [ "$(echo "$reply" | jq -r '.arrived // false')" = true ] && break
            if [ "$tries" -ge 3 ]; then
                step=$((step / 2))
                [ "$step" -ge 8 ] || fail "goto $tx,$tz did not arrive after three tries: $(echo "$reply" | jq -r '.error // "no error field"')"
                echo "  halving the stage to $step blocks"
                break
            fi
        done
    done
    echo "  walked to $gx,$gz: player $(ctl state | jq -r '.player.position | @tsv')"
}
# One line of what the client and the server each hold: the client's own
# chunk map (what the census reads), the server's loaded columns, and the
# client's pending streaming work. `ctl status`, not `ctl state`: only the
# status reply carries the chunk fields.
dump_state() { # label
    local st
    st=$(ctl status)
    echo "  $1: player $(echo "$st" | jq -r '.player.position | @tsv') client_chunks $(echo "$st" | jq -r '.chunks') server_chunks $(echo "$st" | jq -r '.server.chunks // -1') pending $(echo "$st" | jq -r '.pending_chunks') queued $(echo "$st" | jq -r '.streaming.queued // -1') terrain $(echo "$st" | jq -r '.terrain_loading')"
}
dump_state "at the spawn"
walk_to "$gx" "$gz"
[ "$(ctl state | jq -r '.dimension')" = "minecraft:overworld" ] \
    || fail "walking to the generated temple left the Overworld"
read -r chunks queued terrain <<< "$(stream_settle)"
ctl wait 60 >/dev/null
read -r px py pz < <(ctl state | jq -r '.player.position | @tsv')
echo "  located $gx,$gz"
echo "  player $px $py $pz; chunks $chunks (queued $queued, terrain_loading $terrain)"
if [ "$chunks" -lt 25 ]; then
    say "the game's log after the walk (why the client holds $chunks chunks)"
    ctl logs --lines 80 2>/dev/null | tail -40
    fail "only $chunks chunks loaded around the generated temple"
fi
[ "$queued" -eq 0 ] || fail "chunk streaming around the generated temple did not settle (queued $queued)"

read -r bx by bz bdx bdy bdz < <(worldgen_box "$gx" "$gz" "$py")
say "census of the generated temple box ($bx,$by,$bz ${bdx}x${bdy}x${bdz})"
census "$bx" "$by" "$bz" "$bdx" "$bdy" "$bdz"
say "the generated temple holds its own markers (a vanilla pyramid has none of these)"
at_least minecraft:mossy_cobblestone 1
at_least minecraft:infested_cobblestone 1
at_least minecraft:mossy_stone_bricks 1
say "its processor lists ran during generation: no template placeholder survives"
for placeholder in minecraft:polished_granite minecraft:polished_granite_stairs \
                   minecraft:smooth_red_sandstone minecraft:red_sandstone \
                   minecraft:red_sandstone_stairs minecraft:orange_stained_glass \
                   minecraft:green_stained_glass minecraft:pink_concrete \
                   minecraft:blue_concrete minecraft:jigsaw; do
    is_zero "$placeholder"
done

if [ -n "${SHOT_DIR:-}" ]; then
    mkdir -p "$SHOT_DIR"
    ctl screenshot "$SHOT_DIR/worldgen-temple-$gx-$gz.png" >/dev/null \
        || echo "  worldgen screenshot failed (recorded; no visual claim)" >&2
fi

say "a chest of the generated temple rolls a carried table, entry by entry"
# find-block's radius is clamped to 64 at this pin (agent/mod.rs: clamp(1, 64)),
# while the temple can reach 128 from its start (max_distance_from_center), so
# one scan cannot see it all: collect chest positions from the arrival point
# and from four walked vantages, then open the first carried-table one.
CHESTS=$SCRATCH/wg-chests.txt
CHECKED=$SCRATCH/wg-chests-checked.txt
: > "$CHESTS"
: > "$CHECKED"
scan_chests() { # add the chests and trapped chests in reach of where the player is
    local kind
    for kind in minecraft:chest minecraft:trapped_chest; do
        ctl find-block "$kind" 64 | jq -r '.nearest[]? | .pos | @tsv' >> "$CHESTS"
    done
    sort -u -n -k1,1 -k2,2 -k3,3 "$CHESTS" -o "$CHESTS"
    echo "  $(wc -l < "$CHESTS") chest position(s) collected"
}
try_chests() { # open the first carried-table chest not tried yet; 0 = rolled
    local cx cy cz table_reply table json declared slots
    while read -r cx cy cz; do
        [ -n "${cx:-}" ] || continue
        grep -qx "$cx $cy $cz" "$CHECKED" && continue
        echo "$cx $cy $cz" >> "$CHECKED"
        table_reply=$(ctl command "data get block $cx $cy $cz LootTable" | jq -r '.chat[0] // ""')
        case "$table_reply" in
            *"betterjungletemples:chests/"*) ;;
            *) echo "  chest $cx $cy $cz carries $table_reply, not a carried table"; continue ;;
        esac
        table=$(echo "$table_reply" | sed -nE 's#.*betterjungletemples:chests/([a-z_]+).*#\1#p')
        json=$SCRATCH/wg-loot-$table.json
        declared=$SCRATCH/wg-loot-$table-declared.txt
        loot_json "$table" > "$json"
        [ -s "$json" ] || fail "the package carries no loot_table/chests/$table.json"
        loot_declared "$json" > "$declared"
        echo "  chest $cx $cy $cz table betterjungletemples:chests/$table"
        slots=$(open_chest "$cx" "$cy" "$cz")
        echo "$slots" | jq -c '{filled: ([.slots[] | select(. != null)] | length), items: [.slots[] | select(. != null) | "\(.item)x\(.count)"]}'
        [ "$(echo "$slots" | jq -r '[.slots[] | select(. != null)] | length')" -ge 1 ] || continue
        loot_check_chest "$table" "$declared" "$slots" "generated"
        if [ -n "${SHOT_DIR:-}" ]; then
            ctl screenshot "$SHOT_DIR/worldgen-chest-$cx-$cy-$cz.png" >/dev/null \
                || echo "  chest screenshot failed (recorded; no visual claim)" >&2
        fi
        return 0
    done < "$CHESTS"
    return 1
}
scan_chests
rolled=0
if try_chests; then rolled=1; fi
for offset in "48 0" "-48 0" "0 48" "0 -48"; do
    [ "$rolled" = 1 ] && break
    read -r ox oz <<< "$offset"
    vx=$((gx + ox)); vz=$((gz + oz))
    vy=$(ctl state | jq -r '.player.position[1] | round')
    say "goto $vx $vy $vz --near 8 --timeout 600 (a vantage to widen the chest search)"
    ctl goto "$vx" "$vy" "$vz" --near 8 --timeout 600 >/dev/null 2>&1 \
        || echo "  the vantage $vx,$vz was not reached; searching from where the player is"
    scan_chests
    if try_chests; then rolled=1; fi
done
[ "$rolled" = 1 ] || fail "no chest of the generated temple rolled a carried betterjungletemples table"
ctl close >/dev/null 2>&1 || true
}
if [ "$MODE" = place ] && [ "$WORLDGEN_ENTRY" = 1 ] && [ "$SELFTEST" = 0 ]; then
    worldgen_phase
fi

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

# ------------------------------------------------- two clients: LAN host + guest
# The delivered content on two clients: the host owns the world and the guest
# joins it over LAN. The guest must census the temple the host placed, at the
# same coordinates, block for block, and open one of its chests to the same
# carried table and the same items. A joining guest whose mod list differs from
# the server's is refused (horizon-protocol mod_list), so a second guest
# launched without --dev-mod is the control: it must be refused, naming the id.
multiplayer_phase() {
    say "two clients: the host's world over LAN, the same content on the guest"
    local port reply joined=0 chunks=0 queued=-1 terrain=true reason=""
    local gcx gcy gcz table declared host_slots guest_slots guest_screen cell nx ny nz
    GSOCK=${GSOCK:-$SCRATCH/guest.sock}
    G2SOCK=$SCRATCH/guest-nocontent.sock
    gctl() { "$CTL" --socket "$GSOCK" "$@"; }
    g2ctl() { "$CTL" --socket "$G2SOCK" "$@"; }
    # A guest is its own game process with its own home and game dir: none of
    # the host's scratch state is shared with it.
    guest_launch() { # <socket> <dir> <name> <render> [content]
        local sock=$1 dir=$2 name=$3 render=$4 content=${5:-}
        local args=(launch --game "$GAME" "$render" --no-pause --name "$name"
                    --resources "$RES" --game-dir "$dir/game")
        [ -n "$content" ] && args+=(--dev-mod "$content")
        mkdir -p "$dir/game" "$dir/data" "$dir/config" "$dir/launcher" "$dir/home"
        rm -f "$sock"
        HORIZON_HOME=$dir/home HORIZON_LAUNCHER_HOME=$dir/launcher \
        XDG_DATA_HOME=$dir/data XDG_CONFIG_HOME=$dir/config HORIZON_NO_AUDIO=1 \
            "$CTL" --socket "$sock" "${args[@]}"
    }
    # A guest at the title screen has no world yet, so `wait-ready` (which waits
    # for a loaded world) would never pass: wait for the control socket to
    # answer, then connect, as the other two-client harnesses do.
    wait_guest_ready() { # <ctl function> <seconds>
        local fn=$1 limit=$2
        for _ in $(seq 1 "$((limit / 2))"); do
            "$fn" status >/dev/null 2>&1 && return 0
            sleep 2
        done
        return 1
    }
    guest_joined() { gctl status 2>/dev/null | jq -e '.server.joined == true and .server.loaded == true' >/dev/null 2>&1; }

    reply=$(ctl lan open 0 commands)
    echo "  lan open: $(echo "$reply" | jq -c .)"
    port=$(echo "$reply" | jq -r '.port // empty')
    [ -n "$port" ] || fail "the host did not open its world to LAN: $reply"

    say "the guest, with the delivered content, joins"
    reply=$(guest_launch "$GSOCK" "$SCRATCH/guest" Guest "$RENDER" "$CONTENT") || fail "the guest client did not launch"
    echo "  launch: $reply"
    if ! wait_guest_ready gctl 180; then
        echo "  guest log: $(echo "$reply" | jq -r '.log // empty')"
        tail -30 "$(echo "$reply" | jq -r '.log // empty')" 2>/dev/null || true
        fail "the guest client did not answer"
    fi
    gctl wait-for screen title --timeout 120 >/dev/null 2>&1 || true
    reply=$(gctl connect "127.0.0.1:$port" Guest 2>&1 || true)
    echo "  connect: $(echo "$reply" | tr '\n' ' ')"
    for _ in $(seq 1 90); do
        if guest_joined; then joined=1; break; fi
        sleep 2
    done
    [ "$joined" = 1 ] || fail "the guest with the content did not join the LAN world: $(gctl status 2>/dev/null | head -c 300)"

    say "the host moves the guest to the temple; the guest streams the same chunks"
    ctl command "execute in minecraft:the_end run tp Guest 0.5 80 0.5" >/dev/null
    ctl wait 40 >/dev/null
    for _ in $(seq 1 120); do
        reply=$(gctl status)
        chunks=$(echo "$reply" | jq -r '.chunks // 0')
        queued=$(echo "$reply" | jq -r '.streaming.queued // 0')
        terrain=$(echo "$reply" | jq -r '.terrain_loading // false')
        [ "$queued" -eq 0 ] && [ "$chunks" -ge 25 ] && [ "$terrain" = false ] && break
        gctl wait 20 >/dev/null
    done
    echo "  guest: $(gctl state | jq -c '{dimension, pos: .player.position}') chunks $chunks (queued $queued, terrain_loading $terrain)"
    [ "$chunks" -ge 25 ] || fail "the guest client holds only $chunks chunks around the temple"
    [ "$queued" -eq 0 ] || fail "the guest's chunk streaming did not settle (queued $queued)"

    say "the guest censuses the same box: the same world, block for block"
    # Freeze random ticks first: a grass/dirt flip between the two reads is a
    # world tick, not a content difference (measured in run 51008394381:
    # dirt 34 -> 35 while grass_block 48 -> 47). The rule id is snake_case at
    # this pin, and a query is asserted because `command` answers ok anyway.
    ctl command "gamerule random_tick_speed 0" >/dev/null
    ctl wait 5 >/dev/null
    reply=$(ctl command "gamerule random_tick_speed" | jq -r '.chat[0] // ""')
    echo "  $reply"
    echo "$reply" | grep -q "set to 0" || fail "random_tick_speed is not 0: $reply"
    census_with ctl "$SCRATCH/mp-host-census.jsonl"
    census_with gctl "$SCRATCH/mp-guest-census.jsonl"
    "$PORT/tools/census.py" merge "$SCRATCH/mp-host-census.jsonl" > "$SCRATCH/mp-host-merged.txt"
    "$PORT/tools/census.py" merge "$SCRATCH/mp-guest-census.jsonl" > "$SCRATCH/mp-guest-merged.txt"
    echo "  host non-air $(awk '{s+=$1} END {print s+0}' "$SCRATCH/mp-host-merged.txt"); guest non-air $(awk '{s+=$1} END {print s+0}' "$SCRATCH/mp-guest-merged.txt")"
    if ! census_diff "$SCRATCH/mp-host-merged.txt" "$SCRATCH/mp-guest-merged.txt" > "$SCRATCH/mp-census.diff"; then
        head -40 "$SCRATCH/mp-census.diff"
        fail "the guest's census differs from the host's"
    fi
    # The comparison can fail: one count changed must be rejected.
    awk -F'\t' 'BEGIN { OFS = "\t" } NR == 1 { $1 = $1 + 1 } { print }' \
        "$SCRATCH/mp-guest-merged.txt" > "$SCRATCH/mp-guest-merged-tampered.txt"
    if census_diff "$SCRATCH/mp-host-merged.txt" "$SCRATCH/mp-guest-merged-tampered.txt" >/dev/null; then
        fail "the census comparison accepted a tampered census: it cannot fail"
    fi
    echo "  the comparison rejects a census with one count changed (it can fail)"

    if [ -n "${SHOT_DIR:-}" ]; then
        mkdir -p "$SHOT_DIR"
        gctl screenshot "$SHOT_DIR/mp-guest-temple.png" >/dev/null \
            || echo "  guest temple screenshot failed (recorded; no visual claim)" >&2
    fi

    say "a chest of the temple: both clients open it, the guest reads the same table and items"
    # The temple chests are ~100 blocks below the challenge room the archaeology
    # phase left the host at: `find-block` is clamped to 64, so stand in the temple.
    ctl tp 0.5 80 0.5 >/dev/null 2>&1 || true
    ctl wait 5 >/dev/null
    gcx=""; gcy=""; gcz=""; table=""
    # find-block's radius is clamped to 64 while the temple reaches 128 from its
    # centre, so collect the chests from five vantages inside the temple.
    CHESTS=$SCRATCH/mp-chests.txt
    : > "$CHESTS"
    for off in "0 0" "32 0" "-32 0" "0 32" "0 -32"; do
        read -r nx nz <<< "$off"
        ctl tp "$((nx + 0)).5 80 $((nz + 0)).5" >/dev/null 2>&1 || true
        ctl wait 5 >/dev/null
        ctl find-block minecraft:chest 64 | jq -r '.nearest[]?.pos | @tsv' >> "$CHESTS"
    done
    sort -u -n -k1,1 -k2,2 -k3,3 "$CHESTS" -o "$CHESTS"
    echo "  $(wc -l < "$CHESTS") chest position(s) collected"
    while read -r nx ny nz; do
        [ -n "${nx:-}" ] || continue
        reply=$(ctl command "data get block $nx $ny $nz LootTable" | jq -r '.chat[0] // ""')
        case "$reply" in
            *betterjungletemples:chests/*)
                gcx=$nx; gcy=$ny; gcz=$nz
                table=$(echo "$reply" | sed -nE 's#.*betterjungletemples:chests/([a-z_]+).*#\1#p')
                break ;;
        esac
    done < "$CHESTS"
    [ -n "$gcx" ] || fail "no chest of the placed temple carries a betterjungletemples table"
    echo "  chest $gcx $gcy $gcz table betterjungletemples:chests/$table"
    # The guest reads the table by name itself, BEFORE anything opens the
    # chest: opening rolls the table and clears it from the block entity, so a
    # later `data get ... LootTable` answers "Found no elements matching"
    # (measured in run 51023009832). A guest's command output is asynchronous
    # (the host's integrated server answers at once): poll its chat window.
    gctl command "data get block $gcx $gcy $gcz LootTable" >/dev/null 2>&1 || true
    reply=""
    for _ in $(seq 1 60); do
        reply=$(gctl messages 12 2>/dev/null | jq -r '.chat[]' 2>/dev/null | grep -m1 'betterjungletemples:chests/' || true)
        [ -n "$reply" ] && break
        sleep 1
    done
    echo "  guest reads: $reply"
    case "$reply" in
        *"betterjungletemples:chests/$table"*) ;;
        *)
            echo "  guest chat: $(gctl messages 12 2>/dev/null | jq -c '.chat' 2>/dev/null | head -c 400)"
            fail "the guest reads no betterjungletemples:chests/$table at $gcx $gcy $gcz: $reply" ;;
    esac
    host_slots=$(open_chest "$gcx" "$gcy" "$gcz")
    ctl close >/dev/null 2>&1 || true
    echo "  host: $(echo "$host_slots" | jq -c '{filled: ([.slots[] | select(. != null)] | length), items: [.slots[] | select(. != null) | "\(.item)x\(.count)"]}')"

    guest_slots='{"slots":[]}'
    # The same blind cells `open_chest` tries for the host, plus the four at the
    # chest's own level: a "standable" filter is wrong here (beside a chest the
    # floor below a y+1 cell is air), and the click is what decides.
    for cell in "$gcx $((gcy + 1)) $((gcz + 1))" "$gcx $((gcy + 1)) $((gcz - 1))" \
                "$((gcx + 1)) $((gcy + 1)) $gcz" "$((gcx - 1)) $((gcy + 1)) $gcz" \
                "$gcx $gcy $((gcz + 1))" "$gcx $gcy $((gcz - 1))" \
                "$((gcx + 1)) $gcy $gcz" "$((gcx - 1)) $gcy $gcz"; do
        read -r nx ny nz <<< "$cell"
        ctl command "execute in minecraft:the_end run tp Guest $nx.5 $ny $nz.5" >/dev/null
        ctl wait 15 >/dev/null
        echo "  guest at $cell: $(gctl state | jq -c '{dimension, pos: .player.position}')"
        gctl close >/dev/null 2>&1 || true
        gctl interact "$gcx" "$gcy" "$gcz" >/dev/null 2>&1 || true
        gctl wait 5 >/dev/null
        guest_screen=$(gctl ui 2>/dev/null | jq -r '.screen // ""' 2>/dev/null || true)
        echo "  interact from $cell -> screen ${guest_screen:-none}"
        if [ "$guest_screen" = container ]; then
            guest_slots=$(gctl container "$gcx" "$gcy" "$gcz")
            break
        fi
    done
    echo "  guest: $(echo "$guest_slots" | jq -c '{filled: ([.slots[] | select(. != null)] | length), items: [.slots[] | select(. != null) | "\(.item)x\(.count)"]}')"
    [ "$(echo "$guest_slots" | jq '[.slots[] | select(. != null)] | length')" -ge 1 ] \
        || fail "the guest did not open the temple chest $gcx $gcy $gcz"
    [ "$(echo "$guest_slots" | loot_slots)" = "$(echo "$host_slots" | loot_slots)" ] \
        || fail "the guest's chest items differ from the host's: guest [$(echo "$guest_slots" | loot_slots | tr '\n' ' ')] host [$(echo "$host_slots" | loot_slots | tr '\n' ' ')]"
    declared=$SCRATCH/mp-loot-$table-declared.txt
    loot_json "$table" > "$SCRATCH/mp-loot-$table.json"
    loot_declared "$SCRATCH/mp-loot-$table.json" > "$declared"
    loot_check_chest "$table" "$declared" "$guest_slots" guest
    if [ -n "${SHOT_DIR:-}" ]; then
        gctl screenshot "$SHOT_DIR/mp-guest-chest-$gcx-$gcy-$gcz.png" >/dev/null \
            || echo "  guest chest screenshot failed (recorded; no visual claim)" >&2
    fi
    gctl close >/dev/null 2>&1 || true

    say "control: a guest without the content is refused at join, naming the id"
    reply=$(guest_launch "$G2SOCK" "$SCRATCH/guest-nocontent" Guest2 --headless) || fail "the no-content guest client did not launch"
    echo "  launch: $reply"
    if ! wait_guest_ready g2ctl 180; then
        echo "  guest log: $(echo "$reply" | jq -r '.log // empty')"
        tail -30 "$(echo "$reply" | jq -r '.log // empty')" 2>/dev/null || true
        fail "the no-content guest client did not answer"
    fi
    g2ctl wait-for screen title --timeout 120 >/dev/null 2>&1 || true
    g2ctl connect "127.0.0.1:$port" Guest2 >/dev/null 2>&1 || true
    for _ in $(seq 1 60); do
        reason=$(g2ctl state 2>/dev/null | jq -r '.menu.disconnected // ""' 2>/dev/null || true)
        [ -n "$reason" ] && break
        sleep 2
    done
    echo "  no-content guest's disconnect: $(echo "$reason" | tr '\n' ' ')"
    [ -n "$reason" ] || fail "the guest without the content saw no disconnect reason"
    printf '%s\n' "$reason" | refused_by_mod_list betterjungletemples \
        || fail "the guest without the content was not refused by the mod list naming betterjungletemples: $reason"
    [ "$(g2ctl status 2>/dev/null | jq -r '.server.joined // false')" != true ] \
        || fail "the guest without the content joined the LAN world"
    g2ctl quit >/dev/null 2>&1 || true
    gctl quit >/dev/null 2>&1 || true
    ctl lan close >/dev/null 2>&1 || true
    echo "  the modded guest joined; the unmodded one was refused by the mod list"
}
if [ "$SELFTEST" = 0 ]; then
    multiplayer_phase
fi

echo "PASS: the temple places (its blocks, no placeholders, no jigsaw, its loot), the structure set generates it and its generated temple is entered and read, the vanilla temple is a different one, its carried archaeology gravel brushes into exactly one emerald, and a LAN guest censuses the same temple and opens the same chest table"
exit 0
