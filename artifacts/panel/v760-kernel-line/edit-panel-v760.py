#!/usr/bin/env python3
"""v760: a real gap between the words and the matrix.

The v759 frame started at y612 while the last text row ran to y640 -- the two
bands were touching, so a photograph could not tell where one ended.  The
matrix moves down: cells 88x48 (still 82x42 of white per cell), block from
y800 to y1808, frame at 792.  Text keeps the top, rows 1..19, ending at y640.
That leaves a 152 px band of pure black between them, and nothing is allowed
to paint in it.

Cells shrink from 60 to 48 px so 21 rows still fit under y1920.
"""
import sys

root = sys.argv[1]
DONE = []


def patch(path, old, new, tag, count=1):
    p = root + "/" + path
    s = open(p).read()
    if s.count(old) != count:
        print("ANCHOR_%s_COUNT_%d" % (tag, s.count(old)))
        sys.exit(1)
    open(p, "w").write(s.replace(old, new, count))
    DONE.append(tag)


A = "osfmk/arm/arm_init.c"

patch(A, "#define G0245D_GRID_Y      620u",
      "#define G0245D_GRID_Y      800u", "GRID_Y6")
patch(A, "#define G0245D_GRID_CH     60u",
      "#define G0245D_GRID_CH     48u", "GRID_CH6")
patch(A, "#define G0245D_GRID_VER    33",
      "#define G0245D_GRID_VER    34", "GRID_VER6")

# --- the one-time ring wipe must stop cutting into the matrix --------------
# It clears console rows 0..pin_top (y0..960) three rows per tick for ten
# ticks; the matrix now starts at y800, so the wipe would punch a hole in its
# first rows.  Nothing writes to the ring any more (quiet_scroll drops it), so
# the wipe has no job left: start it past the end.
patch(A, "\t\tstatic unsigned int wiped;",
      "\t\tstatic unsigned int wiped = 96u;", "NO_WIPE")

print("v760 edits ok: " + ",".join(DONE))
