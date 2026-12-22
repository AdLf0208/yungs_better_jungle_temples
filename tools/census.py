#!/usr/bin/env python3
"""Merge `horizon-ctl blocks` replies into one census, and query it.

`ctl blocks` caps a request at 32,768 blocks, so a region is read in tiles and
the replies are merged here (the tool also prints the tiles as a shell loop
needs, one per line).

    tools/census.py merge <replies.jsonl>            # "count<TAB>block" lines
    tools/census.py get <replies.jsonl> <block>      # the count of one block
    tools/census.py tiles <x> <y> <z> <dx> <dy> <dz> # the ctl calls to make
"""

from __future__ import annotations

import json
import sys
from collections import Counter


def merge(path: str) -> Counter:
    counts: Counter = Counter()
    with open(path, encoding="utf-8") as replies:
        for line in replies:
            line = line.strip()
            if not line:
                continue
            try:
                reply = json.loads(line)
            except json.JSONDecodeError:
                continue
            counts.update(reply.get("counts", {}))
    return counts


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print(__doc__, file=sys.stderr)
        return 2
    command = argv[1]
    if command == "merge":
        for name, count in merge(argv[2]).most_common():
            print(f"{count}\t{name}")
        return 0
    if command == "get":
        counts = merge(argv[2])
        print(counts.get(argv[3], 0))
        return 0
    if command == "tiles" and len(argv) == 8:
        x, y, z, dx, dy, dz = (int(v) for v in argv[2:8])
        for ty in range(0, dy, 16):
            for tz in range(0, dz, 16):
                for tx in range(0, dx, 16):
                    print(
                        f"{x + tx} {y + ty} {z + tz} "
                        f"{x + min(tx + 15, dx - 1)} {y + min(ty + 15, dy - 1)} {z + min(tz + 15, dz - 1)}"
                    )
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
