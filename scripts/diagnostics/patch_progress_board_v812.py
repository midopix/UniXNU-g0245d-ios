#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v812: turn the big bars into a live progress board (P / N / PC / LR)."""
import sys
from pathlib import Path

FUNC = r'''/* g0245d v812: live progress board.
 *
 * v811 showed that 96x192 cells read cleanly off a 720p clip, and that the
 * four values it printed came from an abort that copyio recovery swallows
 * (recover table entry 8 covers __bcopyout+0x38), so they say where the last
 * abort was, not where the boot stopped.  These four lines are repainted from
 * g0245d_pin_phase() as well as from the abort handler, so they advance with
 * the boot and freeze at the point it dies:
 *
 *   P<phase index>  label index from g0245d_status(), 255 = unknown
 *   N<abort count>  aborts seen so far
 *   PC<hex>         last abort PC, low 32 bits
 *   LR<hex>         last abort LR, low 32 bits (names the caller)
 */
G0245D_NOSSP static char *
g0245d_big_dec(char *p, unsigned long long v)
{
	char tmp[12];
	unsigned int n = 0;

	do {
		tmp[n++] = (char)('0' + (v % 10ull));
		v /= 10ull;
	} while (v != 0ull && n < sizeof(tmp));
	while (n != 0u) {
		*p++ = tmp[--n];
	}
	return p;
}

G0245D_NOSSP static void
g0245d_big_hexline(unsigned int row, const char *lbl, unsigned long long v)
{
	char buf[12];
	unsigned int i;

	buf[0] = lbl[0];
	buf[1] = lbl[1];
	for (i = 0; i < 8u; i++) {
		buf[2 + i] = "0123456789abcdef"[(v >> (28u - i * 4u)) & 0xfu];
	}
	buf[10] = 0;
	g0245d_big_draw(row, buf);
}

G0245D_NOSSP void
g0245d_big_status(void)
{
	extern unsigned long long g0245d_abt_pc, g0245d_abt_lr;
	extern unsigned int g0245d_abt_n;
	char buf[12];
	char *p;

	p = buf;
	*p++ = 'P';
	p = g0245d_big_dec(p, (unsigned long long)g0245d_phase_idx);
	*p = 0;
	g0245d_big_draw(1, buf);

	p = buf;
	*p++ = 'N';
	p = g0245d_big_dec(p, (unsigned long long)g0245d_abt_n);
	*p = 0;
	g0245d_big_draw(2, buf);

	g0245d_big_hexline(3, "PC", g0245d_abt_pc);
	g0245d_big_hexline(4, "LR", g0245d_abt_lr);
}

'''

DECL = ("G0245D_NOSSP static void g0245d_big_draw(unsigned int, const char *);\n"
        "G0245D_NOSSP void g0245d_big_status(void);\n")


def main() -> int:
    arm = Path(sys.argv[1])
    sleh = Path(sys.argv[2])
    a = arm.read_text()

    if "g0245d_big_status" in a:
        print("arm_init: already patched")
    else:
        anchor = "/* g0245d v730: the phase names"
        i = a.find(anchor)
        if i < 0:
            print("arm_init: anchor for the new function missing")
            return 1
        a = a[:i] + FUNC + a[i:]
        j = a.find("G0245D_NOSSP void\ng0245d_pin_phase(")
        if j < 0:
            print("arm_init: pin_phase not found")
            return 1
        a = a[:j] + DECL + a[j:]
        key = "\tg0245d_pin_draw(0, buf);\n}"
        k = a.find(key)
        if k < 0:
            print("arm_init: pin_phase tail not found")
            return 1
        a = a[:k] + ("\tg0245d_pin_draw(0, buf);\n"
                     "\tif (g0245d_con_ready) {\n"
                     "\t\tg0245d_big_status();\n"
                     "\t}\n}") + a[k + len(key):]
        arm.write_text(a)
        print("arm_init: added g0245d_big_status + phase hook")

    s = sleh.read_text()
    old_start = s.find("\t/* g0245d v810: same four values at 6x, for the camera. */")
    if old_start < 0:
        print("sleh: v810 call block not found")
        return 1
    old_end = s.find("\t\t  v794_busy = 0u;", old_start)
    if old_end < 0:
        print("sleh: v810 block end not found")
        return 1
    s = s[:old_start] + "\t  g0245d_big_status();\n" + s[old_end:]
    if "extern void g0245d_big_status" not in s:
        d = "extern void g0245d_big_status(void);\n"
        j = s.find("extern void g0245d_big_hex")
        if j >= 0:
            s = s[:j] + d + s[j:]
        else:
            s = d + s
    s = s.replace("extern void g0245d_big_hex(unsigned int, const char *, unsigned long long);\n", "")
    sleh.write_text(s)
    print("sleh: abort path now repaints the progress board")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
