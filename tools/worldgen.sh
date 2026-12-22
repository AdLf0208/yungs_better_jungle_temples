# tools/worldgen.sh - helpers for entering the world-generated temple.
#
# Sourced by tools/e2e.sh. Every function is pure (reads its arguments or
# stdin, touches no game), so tools/worldgen_test.sh checks them offline.

# Parse a `/locate structure` chat line into "x z":
#   "The nearest betterjungletemples:jungle_temple is at [32, ~, -240] (232 blocks away)"
#   -> "32 -240"
# Anything else (an unknown id, "could not find") -> nothing.
locate_xz() {
    sed -nE 's/.*is at \[(-?[0-9]+), ~, (-?[0-9]+)\].*/\1 \2/p'
}

# The census box of a located temple: 64 x 96 x 64, centred on the structure
# chunk. The start sits 25-30 blocks under the surface (the mod's start height
# is -30..-25 below the surface projection), so the box begins 80 below the
# player's feet and reaches 16 above them. The player's y is a float (`ctl
# state` reports 67.0), so the arithmetic is awk's, printed as integers.
worldgen_box() { # <x> <z> <player-y> -> "x y z dx dy dz"
    awk -v x="$1" -v z="$2" -v y="$3" 'BEGIN { printf "%d %d %d 64 96 64\n", x - 32, y - 80, z - 32 }'
}

# The next walking waypoint from (px,pz) toward (gx,gz): at most <step>
# blocks along the straight line, or the goal itself when it is nearer.
# `ctl goto` walks a path through the loaded terrain, so short stages keep
# every target inside the client's loaded view while ordinary movement keeps
# the server's chunk tickets following the player (a teleport never does).
# Output "x z" as integers.
next_stage() { # <px> <pz> <gx> <gz> <step> -> "x z"
    awk -v px="$1" -v pz="$2" -v gx="$3" -v gz="$4" -v step="$5" 'BEGIN {
        dx = gx - px; dz = gz - pz
        d = sqrt(dx * dx + dz * dz)
        if (d <= step || d == 0) { printf "%d %d\n", gx, gz; exit }
        x = px + dx * step / d; z = pz + dz * step / d
        printf "%d %d\n", int(x + (x >= 0 ? 0.5 : -0.5)), int(z + (z >= 0 ? 0.5 : -0.5))
    }'
}
