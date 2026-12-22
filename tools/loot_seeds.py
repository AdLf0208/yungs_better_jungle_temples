#!/usr/bin/env python3
"""Replay the pin's loot roll order to choose/verify the e2e seed lists.

`tools/e2e.sh` opens one chest per `LootTableSeed` and asserts the rolled items
against the table's own JSON. This tool answers two questions offline, without
running the game:

  * which seeds reach every declared entry at least once
    (default: a greedy covering list for each table over seeds 1..400);
  * does a given list cover its table, and does every outcome respect the
    declared entries and count ranges:
        loot_seeds.py --check campsite "1 2 3" treasure "1 2"

The roll order is the pin's, read from `horizon-world/src/loot.rs`:
LegacyRandom (java.util.Random), one weighted draw per roll, then a uniform
draw for each `set_count` count. Rolls happen before the chest shuffles its
slots, so the items of a seed do not depend on the chest layout.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TABLES = ROOT / "content/data/betterjungletemples/loot_table/chests"

MULT = 0x5DEECE66D
MASK = (1 << 48) - 1


class LegacyRandom:
    """The pin's `horizon_core::random::LegacyRandom` (java.util.Random)."""

    def __init__(self, seed: int) -> None:
        self.state = (seed ^ MULT) & MASK

    def bits(self, count: int) -> int:
        self.state = (self.state * MULT + 0xB) & MASK
        return self.state >> (48 - count)

    def next_int_bound(self, bound: int) -> int:
        if bound <= 0:
            raise ValueError("bound must be positive")
        if bound & (bound - 1) == 0:
            return (bound * self.bits(31)) >> 31
        while True:
            bits = self.bits(31)
            value = bits % bound
            # i32 wrapping: for a small bound the rejection never triggers.
            if bits - value + (bound - 1) < (1 << 31):
                return value

    def next_int(self, low: int, high: int) -> int:
        return low if low >= high else low + self.next_int_bound(high - low + 1)


def roll_table(random: LegacyRandom, table: dict) -> list[tuple[str, int]]:
    out: list[tuple[str, int]] = []
    for pool in table["pools"]:
        rolls = pool["rolls"]
        count = (random.next_int(int(rolls["min"]), int(rolls["max"]))
                 if isinstance(rolls, dict) else int(rolls))
        entries = pool["entries"]
        weights = [int(e.get("weight", 1)) for e in entries]
        total = sum(weights)
        for _ in range(count):
            if len(entries) == 1:
                entry = entries[0]
            else:
                index = random.next_int_bound(total)
                for candidate, weight in zip(entries, weights):
                    index -= weight
                    if index < 0:
                        entry = candidate
                        break
                else:
                    raise AssertionError("weighted walk fell through")
            amount = 1
            for modifier in entry.get("modifier", []):
                if modifier["type"] == "minecraft:set_count":
                    bounds = modifier["count"]
                    amount = random.next_int(int(bounds["min"]), int(bounds["max"]))
            out.append((entry["name"], amount))
    return out


def load(table: str) -> dict:
    return json.loads((TABLES / f"{table}.json").read_text())


def declared(table: dict) -> dict[str, tuple[int, int]]:
    """id -> (count min, count max), the entry's own count function."""
    found: dict[str, tuple[int, int]] = {}
    for pool in table["pools"]:
        for entry in pool["entries"]:
            low = high = 1
            for modifier in entry.get("modifier", []):
                if modifier["type"] == "minecraft:set_count":
                    low = int(modifier["count"]["min"])
                    high = int(modifier["count"]["max"])
            found[entry["name"]] = (low, high)
    return found


def rolls_max(table: dict, item: str) -> int:
    total = 0
    for pool in table["pools"]:
        if any(e["name"] == item for e in pool["entries"]):
            rolls = pool["rolls"]
            total += int(rolls["max"]) if isinstance(rolls, dict) else int(rolls)
    return total


def outcome(table: dict, seed: int) -> list[tuple[str, int]]:
    return roll_table(LegacyRandom(seed), table)


def cover(table: dict, seeds: range = range(1, 401)) -> list[int]:
    want = set(declared(table))
    per_seed = {s: set(i for i, _ in outcome(table, s)) for s in seeds}
    uncovered = set(want)
    chosen: list[int] = []
    while uncovered:
        best = max(per_seed, key=lambda s: len(per_seed[s] & uncovered), default=None)
        if best is None or not per_seed[best] & uncovered:
            break
        chosen.append(best)
        uncovered -= per_seed[best]
        del per_seed[best]
    return sorted(chosen)


def check(table_name: str, seeds: list[int]) -> list[str]:
    table = load(table_name)
    declared_entries = declared(table)
    bad: list[str] = []
    seen: set[str] = set()
    for seed in seeds:
        for item, count in outcome(table, seed):
            if item not in declared_entries:
                bad.append(f"{table_name} seed {seed}: {item} is not declared")
            elif not declared_entries[item][0] <= count <= declared_entries[item][1]:
                bad.append(f"{table_name} seed {seed}: {item} x{count} outside {declared_entries[item]}")
            seen.add(item)
    missing = sorted(set(declared_entries) - seen)
    if missing:
        bad.append(f"{table_name}: seeds {seeds} never roll {missing}")
    return bad


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", nargs="+", metavar="TABLE SEEDS",
                        help='e.g. --check campsite "1 2 3" treasure "1 2"')
    args = parser.parse_args()
    if not args.check:
        for name in ("campsite", "treasure"):
            seeds = cover(load(name))
            print(f"{name}: {len(seeds)} seeds cover the declared pool: {' '.join(map(str, seeds))}")
        return 0
    if len(args.check) % 2:
        parser.error("--check takes TABLE SEEDS pairs")
    problems: list[str] = []
    for i in range(0, len(args.check), 2):
        name = args.check[i]
        seeds = [int(s) for s in args.check[i + 1].split()]
        problems += check(name, seeds)
        print(f"{name}: {len(seeds)} seeds, {len(problems)} problem(s) so far")
    for problem in problems:
        print(f"PROBLEM {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
