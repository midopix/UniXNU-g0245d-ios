#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v814: make the board answer "is it still alive, and how far did it get".

The v812 clip read cleanly as P23 (phase index 23 = "v746 match done") and N4
(four aborts), and P never moved -- but the phase table only names 25 labels,
and the stages after kext matching print labels that are not in that table, so
the index saturates at 23/255 and cannot tell "still running" from "dead".

So the four bars become:
    P<phase index>   as before
    S<labels printed>   monotonic count of g0245d_pin_phase() calls
    N<aborts>
    PC<last abort pc>
S increasing means the boot is still walking stages; S frozen means it died at
the stage named by P.
"""
import sys
from pathlib import Path

NEW_FUNC = r'''G0245D_NOSSP void
g0245d_big_status(void)
{
	extern unsigned long long g0245d_abt_pc;
	extern unsigned int g0245d_abt_n;
	extern unsigned char g0245d_phase_idx;
	extern unsigned int g0245d_phase_seq;
	char buf[12];
	char *p;

	p = buf;
	*p++ = 'P';
	p = g0245d_big_dec(p, (unsigned long long)g0245d_phase_idx);
	*p = 0;
	g0245d_big_draw(1, buf);

	p = buf;
	*p++ = 'S';
	p = g0245d_big_dec(p, (unsigned long long)g0245d_phase_seq);
	*p = 0;
	g0245d_big_draw(2, buf);

	p = buf;
	*p++ = 'N';
	p = g0245d_big_dec(p, (unsigned long long)g0245d_abt_n);
	*p = 0;
	g0245d_big_draw(3, buf);

	g0245d_big_hexline(4, "PC", g0245d_abt_pc);
}

'''


def main() -> int:
    arm = Path(sys.argv[1])
    a = arm.read_text()

    if "g0245d_phase_seq" not in a:
        a = a.replace("unsigned char g0245d_phase_idx = 255u;",
                      "unsigned char g0245d_phase_idx = 255u;\n"
                      "/* g0245d v814: how many phase labels have been printed.  A monotonic\n"
                      " * count separates \"still walking\" from \"stopped\", which the index\n"
                      " * alone cannot do once the boot reaches labels missing from the table. */\n"
                      "unsigned int g0245d_phase_seq;", 1)
    key = "\tg0245d_phase_idx = g0245d_phase_index(label);"
    if key in a and "g0245d_phase_seq++" not in a:
        a = a.replace(key, key + "\n\tg0245d_phase_seq++;", 1)

    start = a.find("G0245D_NOSSP void\ng0245d_big_status(void)\n{")
    end = a.find("/* g0245d v730: the phase names", start)
    if start < 0 or end < 0 or end <= start:
        print("big_status block not found (start=%d end=%d)" % (start, end))
        return 1
    a = a[:start] + NEW_FUNC + a[end:]
    arm.write_text(a)
    print("arm_init: board now shows P / S / N / PC")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
