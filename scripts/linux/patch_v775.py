import os as _os
BASE = _os.environ.get("G0245D_BASE", "/home/unixnu")

import re, sys, io

AI = BASE + "/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work/osfmk/arm/arm_init.c"
SL = BASE + "/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work/osfmk/arm64/sleh.c"

a = open(AI, encoding="utf-8", errors="surrogateescape").read()
s = open(SL, encoding="utf-8", errors="surrogateescape").read()
na, ns = a, s

# ---------- A: add g0245d_pin_val2 ----------
anchorA = """	p = g0245d_pin_h(p, v);
	*p = 0;
	g0245d_pin_draw(idx, buf);
}
"""
newA = anchorA + """
/* g0245d v775: two labelled values on one board row.
 *
 * v774 painted four separate rows at 1 + i*2 (7/9/11/13), which sit inside
 * the ring's scroll window: the panic header scrolled straight over them and
 * the photo came back blank.  The rows the ring never touches are 47 and 49
 * (below the bit grid, above the tick row at rows-7), so the record is packed
 * two values per row and lands there instead.
 */
G0245D_NOSSP void
g0245d_pin_val2(unsigned int idx, const char *label1, unsigned long long v1,
    const char *label2, unsigned long long v2)
{
	static char buf[96];
	char *p = buf;
	unsigned int i;

	for (i = 0; label1 != 0 && label1[i] != 0 && i < 6u; i++) {
		*p++ = label1[i];
	}
	p = g0245d_pin_h(p, v1);
	if (label2 != 0) {
		*p++ = ' ';
		for (i = 0; label2[i] != 0 && i < 4u; i++) {
			*p++ = label2[i];
		}
	}
	p = g0245d_pin_h(p, v2);
	*p = 0;
	g0245d_pin_draw(idx, buf);
}
"""
assert a.count(anchorA) == 1, a.count(anchorA)
na = na.replace(anchorA, newA)

# ---------- B: front-load the fault record in the tick row ----------
anchorB = """	g0245d_con_puts(g0245d_tick_tag);
	g0245d_con_putu((unsigned long)++g0245d_tick_n, 10, 0);
	g0245d_con_puts(" raw=");
"""
newB = """	g0245d_con_puts(g0245d_tick_tag);
	g0245d_con_putu((unsigned long)++g0245d_tick_n, 10, 0);
	/* g0245d v775: this row is 67 columns wide and the kernel-fault record
	 * used to be appended after raw/sk/pc/u/sy/pg/wg -- 34 columns of which
	 * the photo kept none.  When a fault has been recorded, it goes first.
	 */
	if (g0245d_kflt_n != 0) {
		g0245d_con_puts(" f=");
		g0245d_con_putu(g0245d_kflt_n, 10, 0);
		g0245d_con_puts(" pc=");
		g0245d_con_putu((unsigned long)(g0245d_kflt_pc & 0xffffffffULL),
		    16, 0);
		g0245d_con_puts(" fa=");
		g0245d_con_putu((unsigned long)(g0245d_kflt_far & 0xffffffffULL),
		    16, 0);
		g0245d_con_puts(" e=");
		g0245d_con_putu((unsigned long)g0245d_kflt_ec, 16, 0);
		g0245d_con_puts(":");
		g0245d_con_putu((unsigned long)g0245d_kflt_esr, 16, 0);
	}
	g0245d_con_puts(" raw=");
"""
assert a.count(anchorB) == 1, a.count(anchorB)
na = na.replace(anchorB, newB)

# ---------- C: drop the tail duplicate (it never fit) ----------
patC = re.compile(r"\tif \(g0245d_kflt_n != 0\) \{\n\t\tg0245d_con_puts\(\" kpc=\"\);.*?\n\t\}\n\tg0245d_con_row = srow;", re.S)
m = patC.search(na)
assert m, "tail block not found"
na = na[:m.start()] + "\tg0245d_con_row = srow;" + na[m.end():]

# ---------- D: sleh.c uses pin_val2 on rows 47/49 ----------
anchorD = """		{
			extern void g0245d_pin_val(unsigned int, const char *,
			    unsigned long long);
			static unsigned int v774_busy;

			if (v774_busy == 0u) {
				v774_busy = 1u;
				g0245d_pin_val(3, "774pc ",
				    (unsigned long long)get_saved_state_pc(state));
				g0245d_pin_val(4, "774fa ",
				    (unsigned long long)fault_addr);
				g0245d_pin_val(5, "774lr ",
				    (unsigned long long)get_saved_state_lr(state));
				g0245d_pin_val(6, "774es ",
				    (unsigned long long)esr);
				v774_busy = 0u;
			}
		}
"""
newD = """		{
			extern void g0245d_pin_val2(unsigned int, const char *,
			    unsigned long long, const char *, unsigned long long);
			static unsigned int v775_busy;

			if (v775_busy == 0u) {
				v775_busy = 1u;
				/* rows 47 and 49: below the bit grid, above the
				 * tick row, outside the ring's scroll window. */
				g0245d_pin_val2(23, "775pc", 
				    (unsigned long long)get_saved_state_pc(state),
				    "fa", (unsigned long long)fault_addr);
				g0245d_pin_val2(24, "775lr",
				    (unsigned long long)get_saved_state_lr(state),
				    "es", (unsigned long long)esr);
				v775_busy = 0u;
			}
		}
"""
assert s.count(anchorD) == 1, s.count(anchorD)
ns = s.replace(anchorD, newD)

open(AI, "w", encoding="utf-8", errors="surrogateescape").write(na)
open(SL, "w", encoding="utf-8", errors="surrogateescape").write(ns)
print("patched arm_init.c:", len(a), "->", len(na))
print("patched sleh.c    :", len(s), "->", len(ns))
