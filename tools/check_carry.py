#!/usr/bin/env python3
"""Prove the carried Better Jungle Temples data still matches its 1.21.1 jar.

The port is a data carry (no code), so the check is a hash comparison, not a
compile: every `assets/` and `data/` file in `content/` is looked up in the
upstream jar, and one of three things must be true.

  * its bytes are the jar entry's bytes — the carry copied it as it shipped;
  * it is one of the five files `tools/build_content.py` rewrites by hand
    (the placement and the processor lists), with the reason recorded here and
    in `notes.md`;
  * it differs from the jar only because the campaign's `horizon-port-pack`
    carry converted it to 26.3 (loot shape, worldgen element shapes, the tags
    the game reads) — proved by comparing it with the raw carry in
    `work/check/carry/`.

Anything else is a failure: a carried file with no jar counterpart, a jar file
silently dropped without a recorded reason, or a manifest whose version drifted.

    python3 tools/check_carry.py           # counts and verdict
    python3 tools/check_carry.py --list    # also list every converted file
"""
from __future__ import annotations

import argparse
import hashlib
import re
import sys
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
PORT = HERE.parent
CONTENT = PORT / "content"
RAW_CARRY = PORT / "work" / "check" / "carry"
JAR = PORT.parent / "_shared" / "licence-cache" / "YungsBetterJungleTemples-1.21.1-NeoForge-3.1.2.jar"


def want_version() -> str:
    """The builder's manifest is the authority, not a pinned version literal.

    Hardcoding the version made this jar-vs-carry checker fail on every slice
    that bumped the package, which is a false positive about the carry bytes.
    """
    src = (HERE / "build_content.py").read_text(encoding="utf-8")
    match = re.search(r'^version = "([^"]+)"', src, re.M)
    return match.group(1) if match else ""

#: Files this port rewrites itself, after the carry. Each reason is the one
#: recorded in `notes.md` ("What the carry changes").
HAND_REWRITTEN = {
    "data/betterjungletemples/worldgen/structure_set/jungle_temples.json":
        "the Java placement becomes minecraft:random_spread with the mod's "
        "horizon:avoid_biomes / horizon:exclusion_zone rules",
    "data/betterjungletemples/worldgen/processor_list/main.json":
        "the Java processors become horizon:pick / horizon:yung_pillar with "
        "the mod's probabilities and the three undecidable ones dropped",
    "data/betterjungletemples/worldgen/processor_list/main_waterlog.json":
        "the waterlog processor list carries the same Java-to-data mapping",
    "data/betterjungletemples/worldgen/template_pool/floor_2_pit.json":
        "the mod-gated Create/Supplementaries/Alex's Mobs elements are dropped "
        "(the pin does not run yungsapi:mod_loaded conditions)",
    "data/betterjungletemples/worldgen/template_pool/floor_2_room.json":
        "the mod-gated Create/Supplementaries elements are dropped for the "
        "same reason",
}

#: Jar entries deliberately not carried, with the reason.
WITHHELD = {
    "data/yungsapi/tags/worldgen/structure/remove_vines_feature_in.json":
        "a tag in YUNG's API's namespace; a content mod may not claim it, and "
        "no 26.3 consumer reads it (withheld, recorded in notes.md)",
    "data/morevillagers/tags/worldgen/structure/on_jungle_temple_explorer_maps.json":
        "More Villagers' namespace; the carry put it in outside/ and this mod "
        "does not own the tag",
}

#: Files at the content root that are not jar carry (the packer's own inputs).
ROOT_FILES = {"horizon-mod.toml"}


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def reason_for_tool_conversion(rel: str) -> str:
    if rel.startswith("data/betterjungletemples/loot_table/"):
        return "26.3 loot shape (conditions/condition, functions/modifier, typed uniform)"
    if rel.startswith("data/betterjungletemples/tags/"):
        return "26.3 tag entries (the game drops unknown optional entries)"
    if rel.startswith("data/betterjungletemples/worldgen/template_pool/"):
        return ("26.3 pool element shape; mod-gated elements dropped and "
                "versioned/legacy elements mapped by the carry")
    return "converted by horizon-port-pack to the 26.3 shape"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--list", action="store_true", help="list every converted file")
    args = ap.parse_args()

    if not JAR.is_file():
        print(f"FAIL: jar not found: {JAR}", file=sys.stderr)
        return 1
    if not CONTENT.is_dir():
        print(f"FAIL: content not found: {CONTENT}", file=sys.stderr)
        return 1
    if not RAW_CARRY.is_dir():
        print(f"FAIL: raw carry not found: {RAW_CARRY}", file=sys.stderr)
        return 1

    with zipfile.ZipFile(JAR) as archive:
        jar = {info.filename: archive.read(info) for info in archive.infolist() if not info.is_dir()}

    carried = sorted(
        path for path in CONTENT.rglob("*")
        if path.is_file() and path.relative_to(CONTENT).parts[0] in ("assets", "data")
    )
    identical: list[str] = []
    hand: list[str] = []
    converted: list[str] = []
    failures: list[str] = []

    for path in carried:
        rel = path.relative_to(CONTENT).as_posix()
        data = path.read_bytes()
        if rel in jar and sha256(jar[rel]) == sha256(data):
            identical.append(rel)
            continue
        if rel in HAND_REWRITTEN:
            hand.append(rel)
            continue
        raw = RAW_CARRY / rel
        if rel in jar and raw.is_file() and raw.read_bytes() == data:
            converted.append(rel)
            continue
        failures.append(f"{rel}: differs from the jar but is neither a recorded "
                        f"hand rewrite nor the raw carry's conversion")

    carried_set = {path.relative_to(CONTENT).as_posix() for path in carried}
    extras = sorted(
        path.relative_to(CONTENT).as_posix() for path in CONTENT.rglob("*")
        if path.is_file() and path.relative_to(CONTENT).parts[0] not in ("assets", "data")
        and path.relative_to(CONTENT).as_posix() not in ROOT_FILES
    )
    for extra in extras:
        if not extra.endswith(".hmod"):
            failures.append(f"{extra}: a file in the package that is not the manifest, "
                            f"a jar carry, or the built package")

    for rel in sorted(jar):
        if not (rel.startswith("assets/") or rel.startswith("data/")):
            continue
        if rel in carried_set or rel in WITHHELD:
            continue
        failures.append(f"{rel}: in the jar but not carried and not recorded as withheld")

    manifest = (CONTENT / "horizon-mod.toml").read_text(encoding="utf-8")
    version = next((line.split('"')[1] for line in manifest.splitlines()
                    if line.startswith("version = ")), None)
    expected = want_version()
    if not version or version != expected:
        failures.append(f"manifest version {version!r}, expected {expected!r} from build_content.py")

    if args.list:
        for rel in converted:
            print(f"  converted: {rel} — {reason_for_tool_conversion(rel)}")
        for rel in hand:
            print(f"  rewritten: {rel} — {HAND_REWRITTEN[rel]}")

    if failures:
        for failure in failures:
            print(f"FAIL: {failure}", file=sys.stderr)
        return 1

    print(f"carried {len(carried)} files: {len(identical)} byte-identical to the jar, "
          f"{len(converted)} converted by horizon-port-pack to 26.3, "
          f"{len(hand)} rewritten by tools/build_content.py")
    print(f"withheld {len(WITHHELD)} jar entries, each with a recorded reason")
    print(f"manifest: id betterjungletemples, version {version}, api 0.2")
    print("PASS: the carry matches the jar; every difference is a recorded conversion")
    return 0


if __name__ == "__main__":
    sys.exit(main())
