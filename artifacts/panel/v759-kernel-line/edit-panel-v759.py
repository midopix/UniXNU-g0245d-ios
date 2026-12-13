#!/usr/bin/env python3
"""v759: fill the panel, and make the matrix readable at arm's length.

The v758 clip only decoded 13 of 141 frames: 66x32 cells sitting in the lower
third are simply too small for a hand-held shot, and once the phone drifts the
rails (painted once, at first paint) are gone for good.

So: twelve columns by twenty-one rows, 88x60 cells, from y620 to y1880 --
bigger than a fingertip on the glass, and the bottom two thirds of the panel
is no longer empty.  A four-pixel white frame around the whole block is
repainted every pass, so geometry can be recovered from any single frame even
after a console re-init wipes the one-shot rails.  Text rows spread out over
the top (rows 1,3,..,19) to use the rest.

Twelve cells per tick instead of thirty-two: one cell is now 4.4k pixels, so a
tick paints ~53k device writes, comfortably inside the 0.3 s refresh period.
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

# --- geometry: 12 x 21 big cells, centred in the lower two thirds ----------
patch(A, "#define G0245D_GRID_Y      940u",
      "#define G0245D_GRID_Y      620u", "GRID_Y5")
patch(A, "#define G0245D_GRID_CW     66u",
      "#define G0245D_GRID_CW     88u", "GRID_CW5")
patch(A, "#define G0245D_GRID_CH     32u",
      "#define G0245D_GRID_CH     60u", "GRID_CH5")
patch(A, "#define G0245D_GRID_COLS   16u",
      "#define G0245D_GRID_COLS   12u", "GRID_COLS5")
patch(A, "#define G0245D_GRID_ROWS   16u",
      "#define G0245D_GRID_ROWS   21u", "GRID_ROWS5")
patch(A, "#define G0245D_GRID_VER    32",
      "#define G0245D_GRID_VER    33", "GRID_VER5")

# --- text rows spread over the top ----------------------------------------
patch(A, "\trow = 1u + idx * 3u;", "\trow = 1u + idx * 2u;", "BOARD_SPREAD")

# --- twelve cells per tick ------------------------------------------------
patch(A, "unsigned int chunk = g0245d_grid_at + 32u;",
      "unsigned int chunk = g0245d_grid_at + 12u;", "CHUNK5")

# --- the frame: four strips, repainted every pass -------------------------
patch(A,
      "\t{\n"
      "\t\tunsigned int chunk = g0245d_grid_at + 12u;",
      "\t{\n"
      "\t\t/* g0245d v759: the frame is the geometry anchor.  It is\n"
      "\t\t * cheap (four strips, ~14k writes) and it survives a\n"
      "\t\t * console re-init, unlike the one-shot rails. */\n"
      "\t\tg0245d_grid_rect(G0245D_GRID_X - 8, G0245D_GRID_Y - 8,\n"
      "\t\t    pitch + 16, 4, 1);\n"
      "\t\tg0245d_grid_rect(G0245D_GRID_X - 8, G0245D_GRID_Y + gheight + 4,\n"
      "\t\t    pitch + 16, 4, 1);\n"
      "\t\tg0245d_grid_rect(G0245D_GRID_X - 8, G0245D_GRID_Y - 8,\n"
      "\t\t    4, gheight + 16, 1);\n"
      "\t\tg0245d_grid_rect(G0245D_GRID_X + pitch + 4, G0245D_GRID_Y - 8,\n"
      "\t\t    4, gheight + 16, 1);\n"
      "\t}\n"
      "\t{\n"
      "\t\tunsigned int chunk = g0245d_grid_at + 12u;", "FRAME")

print("v759 edits ok: " + ",".join(DONE))
