#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v813: split the panel -- small text in the lower half, big text in the upper.

The v811/v812 bars were painted across the whole 1920 px, right on top of the
pinned 16x32 board rows (console rows 43..59 land at y 1376..1888), so the two
layers overprinted each other and neither read cleanly.

Now:
  * the console is capped at 30 rows  -> y 0..960, lower half only;
  * the pinned board rows are renumbered so 1+idx*2 stays inside those 30 rows;
  * the four 216 px bars sit at y 960/1208/1456/1704 -> upper half, no overlap.
"""
import sys
from pathlib import Path

ROWS_CAP = """	g0245d_con_rows = g0245d_con_h / G0245D_CON_CH;
	/* g0245d v813: the upper half of the panel belongs to the big record.
	 * Keep the console (ring, ruler, probe, pin rows) inside y 0..960. */
	if (g0245d_con_rows > 30u) {
		g0245d_con_rows = 30u;
	}
"""


def main() -> int:
    arm = Path(sys.argv[1])
    sleh = Path(sys.argv[2])
    lock = Path(sys.argv[3])

    a = arm.read_text()
    if "g0245d v813" not in a:
        old = "\tg0245d_con_rows = g0245d_con_h / G0245D_CON_CH;\n"
        if old not in a:
            print("arm_init: rows assignment not found")
            return 1
        a = a.replace(old, ROWS_CAP, 1)
    oldy = "static const unsigned int g0245d_big_y[5] = { 0u, 96u, 624u, 1152u, 1680u };"
    newy = ("/* g0245d v813: upper half only -- bar i spans y0-12 .. y0-12+216,\n"
            " * so 972/1220/1468/1716 give 960..1176, 1208..1424, 1456..1672,\n"
            " * 1704..1920: four bars, no gap at the top, nothing below 960. */\n"
            "static const unsigned int g0245d_big_y[5] = { 0u, 972u, 1220u, 1468u, 1716u };")
    if oldy in a:
        a = a.replace(oldy, newy, 1)
        print("arm_init: bars moved to the upper half")
    elif newy.splitlines()[-1] not in a:
        print("arm_init: big_y table not found")
        return 1
    arm.write_text(a)

    s = sleh.read_text()
    pairs = [("g0245d_pin_val2(21,", "g0245d_pin_val2(1,"),
             ("g0245d_pin_val2(22,", "g0245d_pin_val2(2,"),
             ("g0245d_pin_val2(25,", "g0245d_pin_val2(3,"),
             ("g0245d_pin_val2(26,", "g0245d_pin_val2(4,")]
    for old, new in pairs:
        if old in s:
            s = s.replace(old, new)
    sleh.write_text(s)
    print("sleh: pin rows renumbered to 1/2/3/4 (console rows 3/5/7/9)")

    l = lock.read_text()
    for old, new in (("g0245d_pin_val(27,", "g0245d_pin_val(5,"),
                     ("g0245d_pin_val(28,", "g0245d_pin_val(6,"),
                     ("g0245d_pin_val2(29,", "g0245d_pin_val2(7,")):
        if old in l:
            l = l.replace(old, new)
    lock.write_text(l)
    print("lock_rw: 808L/808C/S-P moved to 5/6/7 (console rows 11/13/15)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
