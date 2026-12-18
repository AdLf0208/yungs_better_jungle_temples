#!/usr/bin/env python3
"""Build `content/` (the content `.hmod`'s tree) for betterjungletemples.

The base is the pinned `horizon-port-pack check` carry of the upstream jar
(`work/check/carry/`), so every mechanical 1.21.1 -> 26.3 rewrite the campaign's
tool already does (block/fluid state shape, loot shape, Gson comments) is the
tool's, not this script's. To regenerate the carry, build the tool from the
pin's own export in a slot (28 s) and run `horizon-port-pack check <jar>
work/check` — see the error message below; the binary is not kept in the port.

This script applies only the changes the carry cannot decide on its own, each
recorded in `notes.md`:

1. **The structure set's placement.** The mod's `placement` type is Java
   (`world/placement/BetterJungleTemplePlacement.java`). The game has the
   exact equivalent the carry writes for other YUNG mods: a vanilla
   `minecraft:random_spread` carrying the mod's own rules as `horizon:` keys
   (`horizon:avoid_biomes` is documented as *YUNG's Better Desert and Jungle
   Temples' placement*; `horizon:exclusion_zone` with `their_zones: false` is
   YUNG's `EnhancedExclusionZone`).
2. **The processor lists.** Five of the eight Java processor types have an
   exact data equivalent at the pin; this script translates them and drops
   the three that need a block-entity/entity write (counted in the report).
   - `betterjungletemples:block_replace_processor` -> `horizon:pick`
     (one `nextFloat`, cumulative entries, else the default — YUNG's
     `BlockStateRandomizer.get`, which `horizon:pick` reproduces), with
     `keep_properties` where the mod copied stair/slab/wall properties or
     `waterlogged`.
   - `betterjungletemples:pillar_processor` -> `horizon:yung_pillar`
     (the same three fields; the game's type *is* YUNG's pillar processor).
   - `betterjungletemples:torch_processor` -> two `horizon:pick`s (torch and
     wall torch become air below 0.9).
   - `betterjungletemples:blast_furnace_processor` -> `horizon:pick`
     (dispenser 0.4 default, dropper 0.4, observer 0.2, facing kept).
   - `betterjungletemples:cave_vine_decoration_processor` -> `horizon:pick`
     (the mod's own randomizer; the cave vine outcome lists all 104 states —
     26 ages × (3 unberried + 1 berried) — so `horizon:pick`'s `nextInt(104)`
     reproduces both the uniform age and the 25% berries exactly).
   - dropped: `empty_dispenser_processor` and `fireball_dispenser_processor`
     (both write a dispenser's `Items` with per-slot randomness) and
     `item_frame_processor` (it only sets `TileX/Y/Z` on a template item
     frame's NBT to silence a log line; the entities place anyway).
3. **The five mod-gated pool elements.** Five pool elements carry YUNG's
   `condition` (`yungsapi:mod_loaded` for `create`, `supplementaries` or
   `alexsmobs`, inside `yungsapi:all_of`). The game does not evaluate that
   condition (the carry reports it under `rules_lost`), so an unconditional
   element would place a template full of another mod's blocks — which read as
   air — in a world that has none of them. The mod itself never places them
   without those mods, so the elements are dropped (the templates stay in the
   package, unused, for a future pack that ports Create).
4. **The `yungsapi` tag.** `data/yungsapi/tags/worldgen/structure/
   remove_vines_feature_in.json` is a tag in YUNG's API's namespace. A content
   mod may only ship files in its own namespace (or one its manifest claims),
   and claiming `yungsapi` would make every YUNG content port mutually
   exclusive (`docs/mods.md`: two mods may not own one namespace). Nothing in
   the pin reads the tag (no `remove_vines` consumer), so it is withheld and
   recorded. The `morevillagers` compat tag stays outside, as the carry put it.

Deterministic: files are written in sorted order and nothing carries a
timestamp, so two runs produce the same tree (the `.hmod` hash then depends on
the packer, which sorts entries too).
"""

from __future__ import annotations

import json
import shutil
import sys
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
JAR = PORT.parent / "_shared" / "licence-cache" / "YungsBetterJungleTemples-1.21.1-NeoForge-3.1.2.jar"
CARRY = PORT / "work" / "check" / "carry"
CONTENT = PORT / "content"
REPORT = PORT / "work" / "build-report.json"

MANIFEST = """\
# Port-owned content mod for YUNG's Better Jungle Temples 3.1.2 (NeoForge,
# Minecraft 1.21.1): its worldgen, carried as 26.3 data. The structure, its
# templates, pools, processor lists, loot tables, tags and language files are
# the upstream mod's own work under the LGPL-3.0 (see ../LICENSE and
# ../LICENSE-NOTICE.md); the port ships them under the same licence.
id = "betterjungletemples"
name = "YUNG's Better Jungle Temples"
version = "0.2.2"
description = "A complete redesign of the jungle temple: one YUNG's jigsaw structure with 127 templates, 18 pools, its loot tables and biome tag"
authors = ["YUNGNICKYOUNG", "Tera"]
api = "0.2"
side = "both"
capabilities = ["registries"]
"""

# The mod's own placement, as the game reads it. Values are the mod's
# (`jungle_temples.json`): salt, spacing and separation as written; the
# enhanced exclusion zone over `minecraft:jungle_temples` within 4 chunks,
# tested by that set's placement zone alone (YUNG's EnhancedExclusionZone);
# and the ocean/river refusal of BetterJungleTemplePlacement.isPlacementChunk
# (48 blocks, step 2, the chunk's middle block at y 120).
PLACEMENT = {
    "structures": [
        {"structure": "betterjungletemples:jungle_temple", "weight": 1},
    ],
    "placement": {
        "type": "minecraft:random_spread",
        "salt": 996971851,
        "spacing": 24,
        "separation": 8,
        "spread_type": "linear",
        "horizon:exclusion_zone": {
            "other_sets": ["minecraft:jungle_temples"],
            "chunk_count": 4,
            "their_zones": False,
        },
        "horizon:avoid_biomes": {
            "biomes": ["#minecraft:is_river", "#minecraft:is_ocean"],
            "radius": 48,
            "step": 2,
            "y": 120,
        },
    },
}

# Java processor types with a data equivalent at the pin.
TRANSLATED = (
    "betterjungletemples:block_replace_processor",
    "betterjungletemples:pillar_processor",
    "betterjungletemples:torch_processor",
    "betterjungletemples:blast_furnace_processor",
    "betterjungletemples:cave_vine_decoration_processor",
)
# Java processor types that need a block-entity or entity write: dropped, and
# named in notes.md.
DROPPED = {
    "betterjungletemples:empty_dispenser_processor": "fills a dispenser's Items with random arrows",
    "betterjungletemples:fireball_dispenser_processor": "writes a dispenser's Items with random fire charges",
    "betterjungletemples:item_frame_processor": "spawns an item frame entity",
}
WITHHELD = ("data/yungsapi/",)

# Pool elements the mod gates on another mod being loaded (`yungsapi:mod_loaded`
# inside `yungsapi:all_of`). The game does not evaluate that condition (the carry
# reports it under `rules_lost`), so an unconditional element would place a
# template full of Create/Supplementaries/Alex's Mobs blocks in a world that has
# none of them — those palette entries read as air. Dropping the element is the
# mod's own behaviour without those mods.
CONDITIONED_MODS = {"betterjungletemples", "minecraft", "yungsapi"}


def named_mods(condition) -> set[str]:
    """The mods a YUNG structure condition names (`mod_loaded`, `all_of`, `any_of`)."""
    if not isinstance(condition, dict):
        return set()
    mods = set()
    if condition.get("type") == "yungsapi:mod_loaded":
        mods.add(str(condition.get("modid", "")))
    for child in condition.get("conditions", []):
        mods |= named_mods(child)
    return mods


def state(json_state: dict) -> dict:
    """1.21.1's `{"Name", "Properties"}` as 26.3's `{"id", "properties"}`."""
    unknown = set(json_state) - {"Name", "Properties"}
    if unknown:
        raise SystemExit(f"block state has fields this build does not map: {unknown} in {json_state}")
    out = {"id": json_state["Name"]}
    properties = json_state.get("Properties")
    if properties:
        out["properties"] = dict(sorted(properties.items()))
    return out


def randomizer_outcome(randomizer: dict) -> tuple[list[dict], dict]:
    """A YUNG `BlockStateRandomizer` as `horizon:pick`'s picks and default.

    `BlockStateRandomizer.get` takes one `nextFloat()` and returns the entry
    whose cumulative range holds it, else the default; `horizon:pick` tests
    the same value against the same cumulative `below` bounds.
    """
    picks, below = [], 0.0
    for entry in randomizer.get("entries", []):
        extra = set(entry) - {"blockState", "probability"}
        if extra:
            raise SystemExit(f"randomizer entry has fields this build does not map: {extra}")
        below += float(entry["probability"])
        picks.append({"below": round(below, 6), "state": state(entry["blockState"])})
    return picks, {"state": state(randomizer["defaultBlockState"])}


FACINGS = ("north", "east", "south", "west")
HALVES = ("bottom", "top")
# The output blocks the four flagged processors can pick, and the property a
# stair or slab has that the flag re-rolls. A slab's vertical property is
# `type`, not `half`, so `randomize_half` does not apply to slabs.
STAIRS = {
    "minecraft:stone_brick_stairs",
    "minecraft:mossy_stone_brick_stairs",
    "minecraft:cobblestone_stairs",
    "minecraft:mossy_cobblestone_stairs",
}
SLABS = {
    "minecraft:stone_brick_slab",
    "minecraft:mossy_stone_brick_slab",
}


def rerolled_states(block_state: dict, randomize_facing: bool, randomize_half: bool) -> list[dict]:
    """All valid variants of one outcome state when a Java flag re-rolls a property.

    The Java `block_replace_processor` draws its output from a `BlockStateRandomizer`
    and then re-rolls `facing` (`randomize_facing`) or `half` (`randomize_half`).
    A `horizon:pick` outcome's `states` array draws `nextInt(len)` after the
    pick's single `nextFloat` (`worldgen/structure/processor.rs`: `Pick::apply`),
    so listing every variant there reproduces the flag exactly. A property not
    re-rolled is omitted, leaving the block's default.
    """
    name = block_state["id"]
    properties = dict(block_state.get("properties", {}))
    if name in STAIRS:
        facings = FACINGS if randomize_facing else (properties.get("facing", "north"),)
        halves = HALVES if randomize_half else (properties.get("half", "bottom"),)
        return [
            {"id": name, "properties": {"facing": facing, "half": half}}
            for facing in facings
            for half in halves
        ]
    if name in SLABS and randomize_facing:
        return [
            {"id": name, "properties": {"facing": facing, **{
                k: v for k, v in properties.items() if k != "facing"
            }}}
            for facing in FACINGS
        ]
    return [block_state]


def apply_flags(outcome: dict, randomize_facing: bool, randomize_half: bool) -> dict:
    """Replace an outcome's single `state` with its `states` variants when flagged."""
    if not (randomize_facing or randomize_half):
        return outcome
    variants = rerolled_states(outcome["state"], randomize_facing, randomize_half)
    if len(variants) == 1:
        return outcome
    out = dict(outcome)
    del out["state"]
    out["states"] = variants
    return out


def translate(processor: dict, report: dict) -> list[dict]:
    kind = processor["processor_type"]
    if kind == "betterjungletemples:block_replace_processor":
        fields = set(processor) - {
            "processor_type",
            "target_block",
            "output",
            "copy_input_properties",
            "preserve_waterlog",
            "randomize_facing",
            "randomize_half",
        }
        if fields:
            raise SystemExit(f"block_replace_processor has fields this build does not map: {fields}")
        picks, default = randomizer_outcome(processor["output"])
        randomize_facing = bool(processor.get("randomize_facing"))
        randomize_half = bool(processor.get("randomize_half"))
        out = {
            "processor_type": "horizon:pick",
            "block": processor["target_block"]["Name"],
            "picks": [apply_flags(p, randomize_facing, randomize_half) for p in picks],
            "default": apply_flags(default, randomize_facing, randomize_half),
        }
        # `keep_properties` copies every shared property from the placeholder
        # *after* the pick (`with_properties_of` in processor.rs), so it must be
        # OFF where a flag re-rolls a property: otherwise it overwrites the
        # re-rolled facing/half. The two `randomize_half` processors set
        # `copy_input_properties` (`+ preserve_waterlog` in main_waterlog), but
        # their placeholder facing/waterlogged are intentionally not copied.
        if (processor.get("copy_input_properties") or processor.get("preserve_waterlog")) \
                and not (randomize_facing or randomize_half):
            out["keep_properties"] = True
        for flag, enabled in (("randomize_facing", randomize_facing), ("randomize_half", randomize_half)):
            if enabled:
                report["processors"]["rerolled_flags"][flag] = (
                    report["processors"]["rerolled_flags"].get(flag, 0) + 1
                )
        return [out]
    if kind == "betterjungletemples:pillar_processor":
        fields = set(processor) - {"processor_type", "target_block", "target_block_output", "pillar_states"}
        if fields:
            raise SystemExit(f"pillar_processor has fields the game's type does not read: {fields}")
        return [
            {
                "processor_type": "horizon:yung_pillar",
                "target_block": state(processor["target_block"]),
                "target_block_output": {
                    "entries": [
                        {
                            "blockState": state(e["blockState"]),
                            "probability": e["probability"],
                        }
                        for e in processor["target_block_output"].get("entries", [])
                    ],
                    "defaultBlockState": state(processor["target_block_output"]["defaultBlockState"]),
                },
                "pillar_states": {
                    "entries": [
                        {
                            "blockState": state(e["blockState"]),
                            "probability": e["probability"],
                        }
                        for e in processor["pillar_states"].get("entries", [])
                    ],
                    "defaultBlockState": state(processor["pillar_states"]["defaultBlockState"]),
                },
            }
        ]
    if kind == "betterjungletemples:torch_processor":
        # A torch or wall torch becomes air with 90 % probability; without a
        # default `horizon:pick` keeps the block.
        return [
            {
                "processor_type": "horizon:pick",
                "block": block,
                "picks": [{"below": 0.9, "state": {"id": "minecraft:air"}}],
            }
            for block in ("minecraft:torch", "minecraft:wall_torch")
        ]
    if kind == "betterjungletemples:blast_furnace_processor":
        # BlastFurnaceProcessor.SELECTOR: dispenser (default), dropper 0.4,
        # observer 0.2, with the input's facing kept.
        return [
            {
                "processor_type": "horizon:pick",
                "block": "minecraft:blast_furnace",
                "picks": [
                    {"below": 0.4, "state": {"id": "minecraft:dropper"}},
                    {"below": 0.8, "state": {"id": "minecraft:observer"}},
                ],
                "default": {"state": {"id": "minecraft:dispenser"}},
                "keep_properties": True,
            }
        ]
    if kind == "betterjungletemples:cave_vine_decoration_processor":
        # CaveVineDecorationProcessor's own randomizer. The mod draws a random
        # age (0..25) and berries with 25% chance after choosing cave vines.
        # `horizon:pick` draws one `nextInt(len)` from an outcome's `states`,
        # so list one state per (age, berries) pair: 26 ages × (3 unberried +
        # 1 berried) = 104 states. That gives P(age=a)=1/26 and P(berries)=25%
        # — the mod's exact joint distribution — from one per-position draw.
        picks, default = randomizer_outcome(
            {
                "entries": [
                    {"blockState": {"Name": "minecraft:cobblestone_slab", "Properties": {"type": "top"}}, "probability": 0.05},
                    {"blockState": {"Name": "minecraft:mossy_cobblestone_slab", "Properties": {"type": "top"}}, "probability": 0.05},
                    {"blockState": {"Name": "minecraft:cave_vines"}, "probability": 0.02},
                    {"blockState": {"Name": "minecraft:hanging_roots"}, "probability": 0.02},
                ],
                "defaultBlockState": {"Name": "minecraft:air"},
            }
        )
        for outcome in picks:
            if outcome["state"].get("id") != "minecraft:cave_vines":
                continue
            del outcome["state"]
            outcome["states"] = [
                {
                    "id": "minecraft:cave_vines",
                    "properties": {"age": str(age), "berries": berry},
                }
                for age in range(26)
                for berry in ("false", "false", "false", "true")
            ]
        return [
            {
                "processor_type": "horizon:pick",
                "block": "minecraft:green_stained_glass",
                "picks": picks,
                "default": default,
            }
        ]
    raise SystemExit(f"no translation for {kind}")


def jar_json(jar, name: str) -> dict:
    raw = jar.read(name).decode("utf-8-sig")
    # Gson's lenient reader skips comments and BOMs; three YUNG pools carry
    # them. The carried copy already has plain JSON, but the processor lists
    # are rebuilt from the jar, so strip them here (outside strings only).
    out, i, in_string, escaped = [], 0, False, False
    while i < len(raw):
        c = raw[i]
        if in_string:
            out.append(c)
            if escaped:
                escaped = False
            elif c == "\\":
                escaped = True
            elif c == '"':
                in_string = False
            i += 1
            continue
        if c == '"':
            in_string = True
            out.append(c)
            i += 1
            continue
        if raw.startswith("//", i):
            while i < len(raw) and raw[i] != "\n":
                i += 1
            continue
        if raw.startswith("/*", i):
            end = raw.find("*/", i + 2)
            i = len(raw) if end < 0 else end + 2
            continue
        out.append(c)
        i += 1
    return json.loads("".join(out))


def write_json(path: Path, value) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, sort_keys=False) + "\n")


def main() -> int:
    import zipfile

    if not CARRY.is_dir():
        raise SystemExit(
            f"missing carry: {CARRY}\n"
            "Rebuild it with the pin's own tool, in a slot:\n"
            "  BUILD_LOCAL=1 ports/tools/build-slot.sh run --job <id>-tool --port ports/betterjungletemples --step build -- \\\n"
            "      bash -c 'cd $HORIZON_STAGE_ROOT/original/<stage> && CARGO_TARGET_DIR=$HORIZON_TARGET_DIR \\\n"
            "               cargo build --locked --offline -p horizon-port-pack'\n"
            "  <that target>/debug/horizon-port-pack check \\\n"
            f"      {JAR} {CARRY.parent}\n"
            "(the binary is not kept in the port: 35 MB of build output)"
        )
    if not JAR.is_file():
        raise SystemExit(f"missing jar: {JAR}")
    jar = zipfile.ZipFile(JAR)

    if CONTENT.exists():
        # The built package lives here too, and it is a deliverable: keep it.
        packages = {p.name: p.read_bytes() for p in CONTENT.glob("*.hmod")}
        shutil.rmtree(CONTENT)
    else:
        packages = {}
    report = {"copied": 0, "withheld": [], "rewritten": [], "gated_pool_elements": [], "processors": {"kept": {}, "translated": {}, "dropped": {}, "rerolled_flags": {}}}

    for source in sorted(CARRY.rglob("*")):
        if not source.is_file():
            continue
        relative = source.relative_to(CARRY).as_posix()
        if any(relative.startswith(prefix) for prefix in WITHHELD):
            report["withheld"].append(relative)
            continue
        if relative == "data/betterjungletemples/worldgen/structure_set/jungle_temples.json":
            write_json(CONTENT / relative, PLACEMENT)
            report["rewritten"].append(relative)
            continue
        if relative.startswith("data/betterjungletemples/worldgen/processor_list/"):
            name = f"data/betterjungletemples/worldgen/processor_list/{source.name}"
            original = jar_json(jar, name)
            processors = []
            for processor in original["processors"]:
                kind = processor["processor_type"]
                if kind in DROPPED:
                    report["processors"]["dropped"][kind] = report["processors"]["dropped"].get(kind, 0) + 1
                    continue
                if kind in TRANSLATED:
                    processors.extend(translate(processor, report))
                    report["processors"]["translated"][kind] = report["processors"]["translated"].get(kind, 0) + 1
                    continue
                raise SystemExit(f"{name}: {kind} has no rule in this build")
            write_json(CONTENT / relative, {"processors": processors})
            report["rewritten"].append(relative)
            report["processors"]["kept"][source.name] = len(processors)
            continue
        if relative.startswith("data/betterjungletemples/worldgen/template_pool/"):
            original = json.loads(source.read_text())
            kept, gated = [], []
            for element in original.get("elements", []):
                condition = element.get("element", {}).get("condition")
                if condition is None:
                    kept.append(element)
                    continue
                mods = named_mods(condition)
                if mods and mods <= CONDITIONED_MODS:
                    kept.append(element)
                    continue
                gated.append(
                    {
                        "pool": original.get("name", relative),
                        "location": element["element"].get("location"),
                        "mods": sorted(mods),
                        "condition": condition.get("type"),
                    }
                )
            if gated:
                original["elements"] = kept
                write_json(CONTENT / relative, original)
                report["gated_pool_elements"].extend(gated)
                report["rewritten"].append(relative)
            else:
                destination = CONTENT / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, destination)
                report["copied"] += 1
            continue
        destination = CONTENT / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, destination)
        report["copied"] += 1

    (CONTENT / "horizon-mod.toml").write_text(MANIFEST)
    for name, bytes_ in packages.items():
        (CONTENT / name).write_bytes(bytes_)
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text(json.dumps(report, indent=2) + "\n")

    print(f"content: {report['copied']} copied, {len(report['rewritten'])} rewritten, {len(report['withheld'])} withheld")
    for kind, count in sorted(report["processors"]["translated"].items()):
        print(f"  translated {count:2d} x {kind}")
    for kind, count in sorted(report["processors"]["dropped"].items()):
        print(f"  dropped    {count:2d} x {kind}  ({DROPPED[kind]})")
    for flag, count in sorted(report["processors"]["rerolled_flags"].items()):
        print(f"  re-rolled  {count:2d} x {flag}")
    for gated in report["gated_pool_elements"]:
        print(f"  gated off  {gated['location']}  ({gated['condition']}: {', '.join(gated['mods'])})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
