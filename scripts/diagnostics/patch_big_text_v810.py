#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v810: draw the fault record at 6x so a hand-held 720p video can read it.

The console runs at scale 2 (16x32 px).  Downscaled into a 720p clip that is a
7x13 px character, which is why every photo so far came back half-guessed.
Other ports do not fight the font: at kernel entry they photograph a handful of
short lines.  So paint four lines -- PC/LR/FA/ES, 8 hex digits each -- at 6x
(48x96 px cells, 576x384 px block) and keep the v809 board rows as the backup.
"""
import sys
from pathlib import Path

BIG = r'''
/* g0245d v810: six-times-scale record.
 *
 * Everything below the ring is 16x32 px.  A phone camera downscales a portrait
 * panel into a 720p frame, so one glyph lands on 7x13 px and every photo so far
 * had to be voted across frames.  These four lines are what the camera actually
 * needs to see: 48x96 px cells, four of them, top-left aligned near the bottom
 * of the panel where the console already draws.  Row r sits at y = (r+1)*96.
 */
G0245D_NOSSP static void
g0245d_big_draw(unsigned int row, const char *s)
{
	static const char *hexd = "0123456789abcdef";
	unsigned int col = 0;
	unsigned int gy;
	unsigned int gx;
	unsigned int sy;
	unsigned int sx;
	const unsigned char *glyph;
	unsigned int x0;
	unsigned int y0;

	if (s == 0 || g0245d_con_base == 0) {
		return;
	}
	y0 = (row + 1u) * 96u;
	for (; *s != 0 && col < 20u; s++, col++) {
		glyph = iso_font + ((unsigned char)*s) * 16;
		x0 = col * 48u;
		for (gy = 0; gy < 16u; gy++) {
			for (gx = 0; gx < 8u; gx++) {
				if ((glyph[gy] & (1u << gx)) == 0) {
					continue;
				}
				for (sy = 0; sy < 6u; sy++) {
					for (sx = 0; sx < 6u; sx++) {
						g0245d_con_px(x0 + gx * 6u + sx,
						    y0 + gy * 6u + sy, 1);
					}
				}
			}
		}
	}
	g0245d_con_sync();
	(void)hexd;
}

/* Label plus the low 32 bits, e.g. "PC 079e8918". */
G0245D_NOSSP void
g0245d_big_hex(unsigned int row, const char *label, unsigned long long v)
{
	static char buf[24];
	char *p = buf;
	unsigned int i;

	for (i = 0; label != 0 && label[i] != 0 && i < 2u; i++) {
		*p++ = label[i];
	}
	*p++ = ' ';
	for (i = 0; i < 8u; i++) {
		*p++ = "0123456789abcdef"[(v >> (28u - i * 4u)) & 0xfu];
	}
	*p = 0;
	g0245d_big_draw(row, buf);
}
'''

CALLS = '''	/* g0245d v810: same four values at 6x, for the camera. */
	g0245d_big_hex(1, "PC", (unsigned long long)
	    get_saved_state_pc(state));
	g0245d_big_hex(2, "LR", (unsigned long long)v794_lr);
	g0245d_big_hex(3, "FA", (unsigned long long)fault_addr);
	g0245d_big_hex(4, "ES", (unsigned long long)esr);
'''


def main() -> int:
    arm = Path(sys.argv[1])
    sleh = Path(sys.argv[2])

    a = arm.read_text()
    if "g0245d_big_hex" in a:
        print("arm_init: already patched")
    else:
        key = "/* g0245d v730: the phase names"
        i = a.find(key)
        if i < 0:
            print("arm_init: anchor missing")
            return 1
        a = a[:i] + BIG.strip("\n") + "\n\n" + a[i:]
        arm.write_text(a)
        print("arm_init: added g0245d_big_draw/g0245d_big_hex")

    s = sleh.read_text()
    if "g0245d_big_hex(1," in s:
        print("sleh: already patched")
        return 0
    if "extern void g0245d_big_hex" not in s:
        # declare next to the other board exports at the top of the file
        anchor = "void g0245d_pin_val2("
        j = s.find(anchor)
        decl = "extern void g0245d_big_hex(unsigned int, const char *, unsigned long long);\n"
        if j > 0:
            # back up to the start of the line holding the prototype
            k = s.rfind("\n", 0, j) + 1
            s = s[:k] + decl + s[k:]
            print("sleh: declared g0245d_big_hex")
        else:
            s = decl + s
            print("sleh: declared g0245d_big_hex at top")
    key = 'g0245d_pin_val2(26, "q es"'
    i = s.find(key)
    if i < 0:
        print("sleh: q es row not found")
        return 1
    j = s.find("\n", i) + 1
    s = s[:j] + CALLS + s[j:]
    sleh.write_text(s)
    print("sleh: added the four 6x lines")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
