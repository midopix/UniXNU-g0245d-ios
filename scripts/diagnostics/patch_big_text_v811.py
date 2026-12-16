#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v811: make the fault record fill the panel.

v810 used 48x96 cells, 4 lines in the bottom fifth.  Shot from a normal
distance that is still small, and white-on-black strokes are the worst case for
a phone camera's autofocus and auto-exposure.  v811 therefore:

  * 96x192 cells (scale 12) -- "PC " + 8 hex digits is 11 chars = 1056 px wide,
    which is the panel width minus a 24 px margin;
  * the four lines spread over the whole 1920 px height at y = 96/624/1152/1680;
  * inverse video: a solid white bar with black glyphs, which the camera can
    focus on and expose even at arm's length.
"""
import sys
from pathlib import Path

NEW = r'''/* g0245d v811: fill the panel.
 *
 * v810 painted 48x96 cells into the bottom fifth.  A phone at arm's length
 * still could not resolve them, and white strokes on black are the worst case
 * for autofocus and auto-exposure.  Scale 12 gives 96x192 cells; "PC " plus
 * eight hex digits is eleven characters, i.e. 1056 px, which is the panel
 * width minus a 24 px margin.  The four lines are spread over the full 1920 px
 * height and drawn as black glyphs on a solid white bar.
 */
#define G0245D_BIG_S    12u
#define G0245D_BIG_CW   (8u * G0245D_BIG_S)
#define G0245D_BIG_CH   (16u * G0245D_BIG_S)
#define G0245D_BIG_COLS 11u

/* row 1..4 -> y; row 0 is unused so the call sites keep their numbering. */
static const unsigned int g0245d_big_y[5] = { 0u, 96u, 624u, 1152u, 1680u };

G0245D_NOSSP static void
g0245d_big_draw(unsigned int row, const char *s)
{
	const unsigned char *glyph;
	unsigned int  n = 0;
	unsigned int  i;
	unsigned int  gy;
	unsigned int  gx;
	unsigned int  sy;
	unsigned int  sx;
	unsigned int  x0;
	unsigned int  y0;

	if (s == 0 || g0245d_con_base == 0 || row == 0u || row > 4u) {
		return;
	}
	while (s[n] != 0 && n < G0245D_BIG_COLS) {
		n++;
	}
	y0 = g0245d_big_y[row];

	/* White bar, full panel width, plus 12 px padding above and below. */
	for (i = 0; i < G0245D_BIG_CH + 24u; i++) {
		for (x0 = 0; x0 < G0245D_BIG_COLS * G0245D_BIG_CW + 24u; x0++) {
			g0245d_con_px(x0, y0 - 12u + i, 1);
		}
	}

	for (i = 0; i < n; i++) {
		glyph = iso_font + ((unsigned char)s[i]) * 16;
		x0 = 12u + i * G0245D_BIG_CW;
		for (gy = 0; gy < 16u; gy++) {
			for (gx = 0; gx < 8u; gx++) {
				if ((glyph[gy] & (1u << gx)) == 0) {
					continue;
				}
				for (sy = 0; sy < G0245D_BIG_S; sy++) {
					for (sx = 0; sx < G0245D_BIG_S; sx++) {
						g0245d_con_px(x0 + gx * G0245D_BIG_S + sx,
						    y0 + gy * G0245D_BIG_S + sy, 0);
					}
				}
			}
		}
	}
	g0245d_con_sync();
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


def main() -> int:
    arm = Path(sys.argv[1])
    a = arm.read_text()
    start = a.find("/* g0245d v810: six-times-scale record.")
    end = a.find("/* g0245d v730: the phase names")
    if start < 0 or end < 0 or end < start:
        print("arm_init: boundaries not found (start=%d end=%d)" % (start, end))
        return 1
    a = a[:start] + NEW + a[end:]
    arm.write_text(a)
    print("arm_init: big-text block replaced (scale 12, inverse, 4 bars)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
