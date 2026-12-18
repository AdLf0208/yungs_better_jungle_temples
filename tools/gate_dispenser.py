#!/usr/bin/env python3
"""Static gate: can `empty_dispenser_processor` be expressed as 26.3 data?

The Java processor (upstream commit 9b4ef01, EmptyDispenserProcessor.java +
ArrowData.java) fills an *empty* dispenser's `Items` compound list slot by
slot: for slots 0..8 it draws one nextFloat(); <0.2 -> minecraft:arrow,
<0.3 -> minecraft:tipped_arrow with
{minecraft:potion_contents:{potion:"minecraft:poison"}}, else the slot stays
empty. A compiled `.hmod` can only express this with a data processor/slot
modifier that writes a per-slot list of *compound* NBT from independent
draws. This script states what the pin actually offers and fails when the
delivered package has no such rule -- the red leg for the gap.
"""
from __future__ import annotations

import hashlib
import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]  # .../ports
PORT = ROOT / "betterjungletemples"
PKG = PORT / "content/betterjungletemples.hmod"
PIN = ROOT / "_shared/pins/horizon-1d63e0a/crates/horizon-world/src/worldgen/structure/processor.rs"
LISTS = [
    "data/betterjungletemples/worldgen/processor_list/main.json",
    "data/betterjungletemples/worldgen/processor_list/main_waterlog.json",
]


def main() -> int:
    raw = PKG.read_bytes()
    print(f"package: {PKG.name} {len(raw)} B sha256 {hashlib.sha256(raw).hexdigest()}")
    src = PIN.read_text(errors="replace")

    print("java: EmptyDispenserProcessor + ArrowData (commit 9b4ef01):")
    print("  if Items is empty, for slot 0..8 draw nextFloat();")
    print("  <0.2 -> minecraft:arrow; <0.3 -> minecraft:tipped_arrow")
    print("  {minecraft:potion_contents:{potion:minecraft:poison}}; else empty.")
    print("required schema: a data rule writing a per-slot list of compound NBT")

    kinds = ["minecraft:passthrough", "minecraft:clear", "minecraft:append_loot",
             "minecraft:append_static", "horizon:edit"]
    print("pin block_entity_modifier kinds: " + ", ".join(
        k for k in kinds if f'"{k}"' in src))
    print("  horizon:edit data is static json_to_nbt (no per-slot draw): "
          + str("data: match json_to_nbt(&m[\"data\"])" in src))
    print("  minecraft:append_loot sets LootTable/LootTableSeed only: "
          + str('nbt.insert("LootTableSeed".into(), Tag::Long(random.long()))' in src))
    print("  Pick::PickedList writes Tag::List(Tag::String), not compounds: "
          + str("Tag::String(v.as_str().into())" in src))

    rules_with_items = 0
    with zipfile.ZipFile(PKG) as zf:
        for name in LISTS:
            doc = json.loads(zf.read(name))
            for proc in doc.get("processors", []):
                if proc.get("processor_type") == "minecraft:rule":
                    for rule in proc.get("rules", []):
                        mod = rule.get("block_entity_modifier")
                        if isinstance(mod, dict) and "Items" in json.dumps(mod):
                            rules_with_items += 1
    print(f"package: minecraft:rule rules writing Items = {rules_with_items}")
    if rules_with_items:
        print("PASS: a data rule writes dispenser Items")
        return 0
    print("FAIL: no rule writes per-slot random dispenser Items; the placed "
          "dispensers stay empty")
    return 1


if __name__ == "__main__":
    rc = main()
    print(f"EXIT:{rc}")
    sys.exit(rc)
