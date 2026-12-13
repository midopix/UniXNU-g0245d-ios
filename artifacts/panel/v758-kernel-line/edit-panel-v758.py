#!/usr/bin/env python3
"""v758: use the whole panel instead of the bottom half.

The upper 960 px has been black since v755 silenced the ring, so half the
screen was doing nothing.  The board moves up to rows 1,4,7..28 (y32..928)
and the matrix sits under it at y940, with wider cells (66x32) that are
easier to sample than 65x24.

Two details matter.  pin_draw writes through con_putc, and con_putc drops
every row above pin_top while quiet_scroll is set -- which is exactly where
the board is going, so pin_draw lifts the gate around its own draw and puts
it back.  And the ring stays silenced, so nothing else can paint there.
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

# --- the board goes to the top, three rows apart, and lifts the mute -------
patch(A,
      "\trow = g0245d_pin_top + idx;\n"
      "\tif (row >= g0245d_con_rows) {\n"
      "\t\treturn;\n"
      "\t}\n"
      "\tsave_row = g0245d_con_row;\n"
      "\tsave_col = g0245d_con_col;\n"
      "\tg0245d_con_fill_row(row);",
      "\trow = 1u + idx * 3u;\n"
      "\tif (row >= g0245d_con_rows) {\n"
      "\t\treturn;\n"
      "\t}\n"
      "\tsave_row = g0245d_con_row;\n"
      "\tsave_col = g0245d_con_col;\n"
      "\t{\n"
      "\t\t/* g0245d v758: the board now lives above pin_top, where\n"
      "\t\t * the ring mute would drop every glyph.  Lift it for the\n"
      "\t\t * duration of this draw only. */\n"
      "\t\tunsigned int save_q = g0245d_quiet_scroll;\n"
      "\t\tg0245d_quiet_scroll = 0;\n"
      "\t\tg0245d_con_fill_row(row);", "BOARD_ROW")

patch(A,
      "\tg0245d_con_row = save_row;\n"
      "\tg0245d_con_col = save_col;\n"
      "\tg0245d_con_sync();\n"
      "}\n"
      "\n"
      "/* g0245d v730: the phase names",
      "\t\tg0245d_con_row = save_row;\n"
      "\t\tg0245d_con_col = save_col;\n"
      "\t\tg0245d_quiet_scroll = save_q;\n"
      "\t}\n"
      "\tg0245d_con_sync();\n"
      "}\n"
      "\n"
      "/* g0245d v730: the phase names", "BOARD_UNMUTE")

# --- bigger cells, matrix right under the text ----------------------------
patch(A, "#define G0245D_GRID_Y      1296u",
      "#define G0245D_GRID_Y      940u", "GRID_Y4")
patch(A, "#define G0245D_GRID_CW     65u",
      "#define G0245D_GRID_CW     66u", "GRID_CW")
patch(A, "#define G0245D_GRID_CH     24u",
      "#define G0245D_GRID_CH     32u", "GRID_CH")

print("v758 edits ok: " + ",".join(DONE))
