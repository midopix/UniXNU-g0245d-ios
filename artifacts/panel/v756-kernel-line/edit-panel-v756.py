#!/usr/bin/env python3
"""v745: never print a zero, and name the phase where it can be read.

v743's rows came back with every label correct and every digit suspect:
"oc8 rs0 sg8 of0" -- the camera cannot tell this font's 0 from its 8, so a
clean "everything is zero" state is indistinguishable from a horror show.
Rather than fight the font, stop emitting the ambiguous glyph: zero prints
as '-'.  Any digit that appears on the panel is then genuinely non-zero,
and the whole 0/8 question disappears.

Fields that are legitimately zero most of the time (ocs, resp, status, off,
ec, n, pc, esr, far) now read as '-' and mean exactly that.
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

FN = r'''
/* g0245d v744: zero prints as '-'.
 *
 * The panel font's 0 and 8 are the same shape to a camera at this range, so
 * a row of zeros could not be told apart from a row of eights.  Emitting
 * '-' for zero means every digit on the panel is a real, non-zero digit.
 */
static char *
g0245d_pin_d0(char *p, unsigned long long v)
{
	if (v == 0) {
		*p++ = '-';
		return p;
	}
	return g0245d_pin_d(p, v);
}

/* g0245d v743: five labelled decimal rows, one decision each.
 *
 * The byte vector asked the camera to read 26 unlabelled numbers and then
 * to be trusted; a CRC-8 cannot repair a misread digit, only reject a
 * correct-looking payload.  These five rows are short, self-describing and
 * independent, so one bad digit costs one field.
 */

/* g0245d v750: long digit runs lose their tail on camera, not their head --
 * esr came back 2516582471 then 2516582469 for the same 0x96000046, and a
 * seven-digit pco could not be trusted at all.  Grouping in threes keeps
 * every run short enough that the eye, and the OCR, sees a boundary between
 * groups instead of a wall of digits.
 */
static char *
g0245d_pin_d3(char *p, unsigned long long v)
{
	char t[24];
	unsigned int n = 0, i, lead;

	if (v == 0) {
		*p++ = '-';
		return p;
	}
	do {
		t[n++] = (char)('0' + (unsigned int)(v % 10));
		v /= 10;
	} while (v != 0 && n < 23);
	lead = n % 3;
	if (lead == 0) {
		lead = 3;
	}
	for (i = n; i != 0; i--) {
		*p++ = t[i - 1];
		if (--lead == 0 && i != 1) {
			*p++ = ' ';
			lead = 3;
		}
	}
	return p;
}


/* g0245d v751: CRC-8 cannot referee this payload.  Brute-forcing one wrong
 * digit in each long field produced 79 different "corrections" that all hash
 * to the number on screen, so the checksum could reject a correct read but
 * never identify the wrong field.  CRC-16/CCITT over the same bytes drops
 * that collision rate by 256x.
 */
static unsigned int
g0245d_crc16(const unsigned char *p, unsigned int n)
{
	unsigned int c = 0xffffu;
	unsigned int i, k;

	for (i = 0; i < n; i++) {
		c ^= (unsigned int)p[i] << 8;
		for (k = 0; k < 8; k++) {
			c = (c & 0x8000u) ? ((c << 1) ^ 0x1021u) : (c << 1);
			c &= 0xffffu;
		}
	}
	return c;
}

void
g0245d_hex_dump(void)
{
	char line[80];
	char *p;
	unsigned int i, fld;
	unsigned char b[28];
	extern unsigned int g0245d_kflt_ec, g0245d_kflt_n, g0245d_kflt_esr;
	extern unsigned long long g0245d_kflt_far, g0245d_kflt_pc;
	extern unsigned int g0245d_exec_stage;
	extern volatile unsigned int ufs8996_step, ufs8996_gpt_done,
	    ufs8996_gpt_ocs, ufs8996_gpt_resp, ufs8996_gpt_status,
	    ufs8996_gpt_off;

	if (!g0245d_con_ready) {
		return;
	}
	b[0] = 0xA5u;
	b[1] = 0x5Au;
	b[2] = 30u;
	b[3] = g0245d_phase_idx;
	b[4] = (unsigned char)ufs8996_step;
	b[5] = (unsigned char)ufs8996_gpt_done;
	b[6] = (unsigned char)ufs8996_gpt_ocs;
	b[7] = (unsigned char)ufs8996_gpt_resp;
	b[8] = (unsigned char)ufs8996_gpt_status;
	b[9] = (unsigned char)(ufs8996_gpt_off & 0xffu);
	b[10] = (unsigned char)g0245d_kflt_ec;
	b[11] = (unsigned char)g0245d_kflt_n;
	for (i = 0; i < 4; i++) {
		b[12 + i] = (unsigned char)((g0245d_kflt_esr >> (8 * i)) & 0xffu);
		b[16 + i] = (unsigned char)((g0245d_kflt_far >> (8 * i)) & 0xffu);
		b[20 + i] = (unsigned char)((g0245d_kflt_pc >> (8 * i)) & 0xffu);
	}
	b[24] = (unsigned char)g0245d_exec_stage;
	{
		unsigned int crc16v = g0245d_crc16(b, 25);

		b[25] = (unsigned char)(crc16v & 0xffu);
		b[26] = (unsigned char)((crc16v >> 8) & 0xffu);
	}

	for (fld = 0; fld < 7; fld++) {
		p = line;
		*p++ = (char)('A' + fld);
		*p++ = ' ';
		switch (fld) {
		case 0:
			p = g0245d_pin_s(p, "ph");
			p = g0245d_pin_d0(p, g0245d_phase_idx);
			p = g0245d_pin_s(p, " st");
			p = g0245d_pin_d0(p, (unsigned char)ufs8996_step);
			p = g0245d_pin_s(p, " dn");
			p = g0245d_pin_d0(p, (unsigned char)ufs8996_gpt_done);
			break;
		case 1:
			p = g0245d_pin_s(p, "oc");
			p = g0245d_pin_d0(p, (unsigned char)ufs8996_gpt_ocs);
			p = g0245d_pin_s(p, " rs");
			p = g0245d_pin_d0(p, (unsigned char)ufs8996_gpt_resp);
			p = g0245d_pin_s(p, " sg");
			p = g0245d_pin_d0(p, (unsigned char)ufs8996_gpt_status);
			p = g0245d_pin_s(p, " of");
			p = g0245d_pin_d0(p, (unsigned char)(ufs8996_gpt_off & 0xffu));
			break;
		case 2:
			p = g0245d_pin_s(p, "ec");
			p = g0245d_pin_d0(p, (unsigned char)g0245d_kflt_ec);
			p = g0245d_pin_s(p, " n");
			p = g0245d_pin_d0(p, (unsigned char)g0245d_kflt_n);
			p = g0245d_pin_s(p, " cr");
			p = g0245d_pin_d0(p, (unsigned int)b[25] |
			    ((unsigned int)b[26] << 8));
			break;
		case 3:
			/* g0245d v749: a full kernel address never survives the
			 * camera -- v748's pc came back as 1844674405119328584,
			 * nineteen of twenty digits, and no two readings agreed
			 * on the tail.  Print the offset from __TEXT instead:
			 * base 0xFFFFFFF007004000, size 0x2bc000, so seven
			 * digits and a direct lookup in the symbol table. */
			p = g0245d_pin_s(p, "pco");
			if (g0245d_kflt_pc >= 0xFFFFFFF007004000ULL) {
				p = g0245d_pin_d3(p, (unsigned int)
				    (g0245d_kflt_pc - 0xFFFFFFF007004000ULL));
			} else {
				p = g0245d_pin_d3(p, g0245d_kflt_pc);
			}
			p = g0245d_pin_s(p, " esr");
			p = g0245d_pin_d3(p, g0245d_kflt_esr);
			break;
		case 4:
			p = g0245d_pin_s(p, "far");
			p = g0245d_pin_d3(p, (unsigned int)g0245d_kflt_far);
			break;
		case 5:
			/* g0245d v745: the phase label is already drawn on board
			 * row 0, but that row sits high in the frame where the
			 * camera cannot resolve the tail -- photos came back
			 * reading "v743 Eacde" instead of the label.  Repeat it
			 * here, on a fixed row in the sharp part of the frame. */
			for (i = 0; i < sizeof(g0245d_phase_lbl) - 1 &&
			    g0245d_phase_lbl[i] != 0; i++) {
				*p++ = g0245d_phase_lbl[i];
			}
			break;
		default:
			/* g0245d v747: g0245d_step() has been assigning
			 * g0245d_exec_stage since v3xx and 184 call sites use
			 * it, but nothing ever showed the number.  The boot
			 * path after matching is L87..L94, so this one row
			 * says exactly which line of startup.c was reached. */
			p = g0245d_pin_s(p, "ex");
			p = g0245d_pin_d0(p, g0245d_exec_stage);
			break;
		}
		*p = 0;
		g0245d_pin_draw(g0245d_pin_n - 16 + fld, line);
	}
	g0245d_con_sync();
}
'''

patch(
    A,
    "void g0245d_grid_draw(void);\n",
    "void g0245d_grid_draw(void);\nvoid g0245d_hex_dump(void);\n"
    "/* defined with the grid below; the hex dump sits above them */\n"
    "static unsigned char g0245d_crc8(const unsigned char *p, unsigned int n);\n"
    "static void g0245d_grid_rect(unsigned int x0, unsigned int y0,\n"
    "    unsigned int w, unsigned int h, unsigned int on);\n",
    "PROTO",
)

patch(
    A,
    "\tg0245d_pin_md();\n\tg0245d_grid_draw();\n}\n",
    "\tg0245d_pin_md();\n\tg0245d_grid_draw();\n\tg0245d_hex_dump();\n}\n",
    "REFRESH_HEX",
)

patch(
    A,
    "\t/* g0245d v731: every phase label refreshes the bit grid.",
    "\tg0245d_hex_dump();\n"
    "\t/* g0245d v731: every phase label refreshes the bit grid.",
    "STATUS_HEX",
)

patch(
    A,
    "\t*p = 0;\n\tg0245d_pin_draw(9, buf);\n}\n",
    "\t*p = 0;\n\tg0245d_pin_draw(9, buf);\n}\n" + FN,
    "HEXFN",
)

patch(
    A,
    '\tp = g0245d_pin_s(p, "v731 ");\n',
    '\tp = g0245d_pin_s(p, "v751 ");\n',
    "TAG",
)



# --- v746: put a label on both sides of the IOKit matching call -------------
# PE_lockdown_iokit() is one call to StartIOKitMatching(), and that is where
# the boot stops.  Two labels turn "inside or past it?" from a guess into a
# read: F prints whichever one ran last.
B = "iokit/Kernel/IOStartIOKit.cpp"

patch(
    B,
    '\tg0245d_trace("v245 matching call enter");\n'
    "\tbool ok = gRootNub->startIOServiceMatching();\n"
    '\tg0245d_trace("v245 matching call done");\n',
    '\tg0245d_trace("v245 matching call enter");\n'
    "\t{ extern void g0245d_status(const char *);\n"
    '\t  g0245d_status("v746 match enter"); }\n'
    "\tbool ok = gRootNub->startIOServiceMatching();\n"
    "\t{ extern void g0245d_status(const char *);\n"
    '\t  g0245d_status(ok ? "v746 match done" : "v746 match FAILED"); }\n'
    '\tg0245d_trace("v245 matching call done");\n',
    "MATCH_STATUS",
)

# The phase table only knew the v233..v635 labels, so every bootstrap_log()
# string indexed as 255 and a photo could not say where the boot was without
# OCR'ing free text.  Append the ones this path actually emits.
patch(
    A,
    '\t"v635 dyld",\n};\n',
    '\t"v635 dyld",\n'
    '\t"PE_init_iokit",\n'
    '\t"PE_lockdown_iokit",\n'
    '\t"machine_lockdown",\n'
    '\t"OSKextRemoveKextBootstrap",\n'
    '\t"v746 match enter",\n'
    '\t"v746 match done",\n'
    '\t"v746 match FAILED",\n'
    "};\n",
    "PHASE_NAMES",
)




# --- v748: pet the APSS watchdog from the panel timer ----------------------
# The driver arms the APSS watchdog at 10 s bark / 12 s bite and defines
# ufs8996_wdt_pet(), but nothing in the tree ever calls it.  Two frames of one
# video showed phase 23 and then phase 17, both passing CRC: the SoC was being
# reset mid-boot, so every photo caught a different moment of a restarting
# boot.  Petting from this timer lets a stalled boot stay stalled long enough
# to be read.
patch(
    A,
    "void\ng0245d_pin_refresh(void)\n{\n\textern unsigned int g0245d_kflt_n;\n\n"
    "\tif (!g0245d_con_ready) {\n\t\treturn;\n\t}\n",
    "void\ng0245d_pin_refresh(void)\n{\n\textern unsigned int g0245d_kflt_n;\n\n"
    "\tif (!g0245d_con_ready) {\n\t\treturn;\n\t}\n"
    "\t{ extern void ufs8996_wdt_pet(void); ufs8996_wdt_pet(); }\n",
    "WDT_PET",
)

# --- v752: give the block matrix the bottom of the panel to itself ----------
# The 16x13 grid has been in the kernel since v730 but never appeared in a
# single photo: pin_refresh() drew the grid and then painted seven text rows
# straight over it, and those rows landed at indices 14..20, i.e. y1408..1632,
# inside the grid band at y1296..1712.  Swap the order so the grid is painted
# last, keep only the two shortest text fields for a human glance, and lift
# them to rows 36/37 where nothing overlaps.
patch(
    A,
    "\tg0245d_pin_md();\n\tg0245d_grid_draw();\n\tg0245d_hex_dump();\n}\n",
    "\tg0245d_pin_md();\n\tg0245d_hex_dump();\n\tg0245d_grid_draw();\n}\n",
    "GRID_LAST",
)

patch(
    A,
    "\tfor (fld = 0; fld < 7; fld++) {\n",
    "\tfor (fld = 0; fld < 7; fld++) {\n"
    "\t\tif (fld != 0 && fld != 2) {\n"
    "\t\t\tcontinue;\n"
    "\t\t}\n",
    "TWO_ROWS",
)

patch(
    A,
    "\t\tg0245d_pin_draw(g0245d_pin_n - 16 + fld, line);",
    "\t\tg0245d_pin_draw((fld == 0) ? 6u : 7u, line);",
    "ROW_POS",
)

patch(
    A,
    "\t\textern unsigned long long g0245d_kflt_far, g0245d_kflt_pc;\n",
    "\t\textern unsigned long long g0245d_kflt_far, g0245d_kflt_pc;\n"
    "\t\textern unsigned int g0245d_exec_stage;\n",
    "GRID_EXTERN",
)

patch(
    A,
    "\t\tb[24] = 0;\n\t\tb[25] = g0245d_crc8(b, 25);",
    "\t\tb[24] = (unsigned char)g0245d_exec_stage;\n"
    "\t\tb[25] = g0245d_crc8(b, 25);",
    "GRID_STAGE",
)

patch(
    A,
    "#define G0245D_GRID_VER    30",
    "#define G0245D_GRID_VER    31",
    "GRID_VER",
)

patch(
    A,
    '\tp = g0245d_pin_s(p, "v751 ");\n',
    '\tp = g0245d_pin_s(p, "v752 ");\n',
    "TAG752",
)

# --- v753: blocks only, no glyphs at all ------------------------------------
# The user's call: the matrix is the only readout that survives a camera, so
# drop the text entirely and let 208 blocks carry the whole record.
#
# Two white squares are painted after the grid as a probe.  pin_refresh()
# provably tail-calls g0245d_grid_draw (b _g0245d_grid_draw in the v752
# image), yet no frame has ever shown a block, so one of two things is true:
# the grid returns early, or the matrix band itself is not writable.  The
# squares sit above the band in a region that text has always used, so a
# photo now separates those two cases instead of guessing.
patch(
    A,
    "#define G0245D_GRID_Y      (40u * 32u + 16u)",
    "#define G0245D_GRID_Y      1240u",
    "GRID_Y",
)

patch(
    A,
    "#define G0245D_GRID_CH     32u",
    "#define G0245D_GRID_CH     24u",
    "GRID_CH",
)

patch(
    A,
    "void\ng0245d_grid_draw(void)\n{\n\tunsigned char b[26];",
    "static void\ng0245d_pin_probe(void)\n{\n"
    "\tg0245d_grid_rect(40, 1080, 120, 120, 1);\n"
    "\tg0245d_grid_rect(920, 1080, 120, 120, 1);\n}\n\n"
    "void\ng0245d_grid_draw(void)\n{\n\tunsigned char b[26];",
    "PROBE_FN",
)

patch(
    A,
    "\tg0245d_hex_dump();\n\tg0245d_grid_draw();\n}\n",
    "\tg0245d_hex_dump();\n\tg0245d_grid_draw();\n\tg0245d_pin_probe();\n}\n",
    "PROBE_CALL",
)

patch(
    A,
    "\tfor (fld = 0; fld < 7; fld++) {\n",
    "\tfor (fld = 0; fld < 0; fld++) {\n",
    "NO_TEXT",
)

patch(
    A,
    '\tp = g0245d_pin_s(p, "v752 ");\n',
    '\tp = g0245d_pin_s(p, "v753 ");\n',
    "TAG753",
)

# --- v754: paint the matrix in slices, and stop once it is complete ---------
# The panel mapping is uncached and strongly ordered, so every pixel is a
# device write.  The old paint filled a black margin, a white backing and then
# 208 cells: about 600k writes, roughly a third of a second on this SoC -- and
# the timer fires every 6e6 counter ticks, also about a third of a second.  So
# each tick started a paint that the next tick interrupted at the same point,
# and four frames out of five showed the white backing with no cells at all.
#
# Sixteen cells per tick, resuming where the last tick stopped, and nothing at
# all once the payload stops changing.  A stopped boot then leaves a complete
# bitmap on the panel instead of a permanent half-paint.
import re


def patch_re(path, pat, new, tag):
    p = root + "/" + path
    s = open(p).read()
    m = re.search(pat, s, re.S)
    if m is None:
        print("REGEX_%s_MISS" % tag)
        sys.exit(1)
    open(p, "w").write(s[:m.start()] + new + s[m.end():])
    DONE.append(tag)


patch_re(
    A,
    r"void\ng0245d_grid_draw\(void\)\n\{\n",
    "static unsigned char g0245d_grid_shadow[26];\n"
    "static unsigned int g0245d_grid_seen;\n"
    "static unsigned int g0245d_grid_at;\n\n"
    "void\ng0245d_grid_draw(void)\n{\n",
    "GRID_STATE",
)

NEW_PAINT = "\n".join([
    "\t{",
    "\t\tunsigned int k, same = 0;",
    "",
    "\t\tif (g0245d_grid_seen != 0) {",
    "\t\t\tsame = 1;",
    "\t\t\tfor (k = 0; k < 26; k++) {",
    "\t\t\t\tif (b[k] != g0245d_grid_shadow[k]) {",
    "\t\t\t\t\tsame = 0;",
    "\t\t\t\t\tbreak;",
    "\t\t\t\t}",
    "\t\t\t}",
    "\t\t}",
    "\t\tif (same != 0) {",
    "\t\t\treturn;",
    "\t\t}",
    "\t\tfor (k = 0; k < 26; k++) {",
    "\t\t\tg0245d_grid_shadow[k] = b[k];",
    "\t\t}",
    "\t\tg0245d_grid_seen = 1;",
    "\t\tg0245d_grid_at = 0;",
    "\t\t/* two four-pixel rails, top and left: the host locks the lattice",
    "\t\t * on them instead of guessing where a hand-held photo put it */",
    "\t\tg0245d_grid_rect(G0245D_GRID_X - 4, G0245D_GRID_Y - 4,",
    "\t\t    pitch + 4, 4, 1);",
    "\t\tg0245d_grid_rect(G0245D_GRID_X - 4, G0245D_GRID_Y,",
    "\t\t    4, gheight, 1);",
    "\t}",
    "\t{",
    "\t\tunsigned int chunk = g0245d_grid_at + 16u;",
    "",
    "\t\tif (chunk > G0245D_GRID_ROWS * G0245D_GRID_COLS) {",
    "\t\t\tchunk = G0245D_GRID_ROWS * G0245D_GRID_COLS;",
    "\t\t}",
    "\t\tfor (; g0245d_grid_at < chunk; g0245d_grid_at++) {",
    "\t\t\tbit = g0245d_grid_at;",
    "\t\t\trow = bit / G0245D_GRID_COLS;",
    "\t\t\tcol = bit % G0245D_GRID_COLS;",
    "\t\t\tx = G0245D_GRID_X + col * G0245D_GRID_CW;",
    "\t\t\ty = G0245D_GRID_Y + row * G0245D_GRID_CH;",
    "\t\t\tg0245d_grid_rect(x + 3, y + 3,",
    "\t\t\t    G0245D_GRID_CW - 6, G0245D_GRID_CH - 6,",
    "\t\t\t    (b[bit >> 3] & (unsigned char)(0x80u >> (bit & 7u))) ? 1u : 0u);",
    "\t\t}",
    "\t}",
    "\tg0245d_con_sync();",
    "",
])

patch_re(
    A,
    r"/\* black margin, white frame, then the cells \*/.*?g0245d_con_sync\(\);\n",
    NEW_PAINT,
    "GRID_SLICE",
)

# the 120x120 probe squares cost 29k device writes per tick and have already
# answered their question; the rails do the geometry work now.
patch_re(A, r"\tg0245d_pin_probe\(\);\n", "", "NO_PROBE")
patch_re(A, r"static void\ng0245d_pin_probe", "void\ng0245d_pin_probe", "PROBE_EXT")

patch(A, '"v753 "', '"v754 "', "TAG754")

# --- v755: no scrolling text at all, and the matrix keeps to its own band ---
# The user's judgement: blocks and glyphs keep taking each other's space, so
# stop sharing the panel.  Everything the kernel prints through the scrolling
# ring (rows 0..29, y0..960) is now dropped, and that whole band is wiped once
# three rows per tick.  What stays is the fixed board: rows 30..39 for labels,
# the tick line at row 53, and the matrix alone in the empty band between.
#
# The matrix moves down to y1312..1624, which is clear of the last label row
# (y1280) and of the tick line (y1696).
patch(
    A,
    "static unsigned int  g0245d_con_seq;\n",
    "static unsigned int  g0245d_con_seq;\n"
    "/* g0245d v755: the scrolling ring is off.  Glyphs and the matrix kept\n"
    " * overwriting each other, so the ring now prints nothing and its band is\n"
    " * blanked; the pinned board and the matrix are the whole interface. */\n"
    "unsigned int g0245d_quiet_scroll = 1;\n",
    "QUIET_VAR",
)

patch(
    A,
    "\tif (!g0245d_con_ready) {\n\t\treturn;\n\t}\n\tif (c == '\\r') {\n",
    "\tif (!g0245d_con_ready) {\n\t\treturn;\n\t}\n"
    "\tif (g0245d_quiet_scroll != 0 && g0245d_con_row < g0245d_pin_top) {\n"
    "\t\treturn;\n\t}\n"
    "\tif (c == '\\r') {\n",
    "QUIET_GATE",
)

patch(
    A,
    "void\ng0245d_pin_refresh(void)\n{\n\textern unsigned int g0245d_kflt_n;\n",
    "void\ng0245d_pin_refresh(void)\n{\n\textern unsigned int g0245d_kflt_n;\n"
    "\t{\n\t\tstatic unsigned int wiped;\n\t\tunsigned int k;\n\n"
    "\t\tif (g0245d_con_ready && wiped < g0245d_pin_top) {\n"
    "\t\t\tfor (k = 0; k < 3u; k++) {\n"
    "\t\t\t\tif (wiped < g0245d_pin_top) {\n"
    "\t\t\t\t\tg0245d_con_fill_row(wiped++);\n"
    "\t\t\t\t}\n\t\t\t}\n"
    "\t\t\tg0245d_con_sync();\n\t\t}\n\t}\n",
    "WIPE_RING",
)

patch(A, "#define G0245D_GRID_Y      1240u", "#define G0245D_GRID_Y      1312u", "GRID_Y2")
patch(A, '"v754 "', '"v755 "', "TAG755")

# --- v756: keep walking the matrix instead of restarting at cell zero -------
# The v754 video showed the top row of cells and nothing else: sixteen cells
# were painted, the payload changed (exec_stage moves), the cursor was reset
# to zero, and the same first sixteen cells were painted again, forever.  The
# decoder locked geometry from that row -- 16 of the first 24 header bits
# matched -- which is how the bug was caught rather than guessed.
#
# Now the cursor never rewinds mid-pass: thirty-two cells per tick, wrapping
# to zero only after cell 207.  A payload that moves just repaints what it
# touches; the frame stays whole.
patch_re(
    A,
    r"\t\{\n\t\tunsigned int k, same = 0;.*?\n\t\tg0245d_grid_rect\(G0245D_GRID_X - 4, G0245D_GRID_Y,\n\t\t    4, gheight, 1\);\n\t\}\n",
    "\t{\n"
    "\t\tunsigned int k, same = 0;\n\n"
    "\t\tif (g0245d_grid_seen != 0) {\n"
    "\t\t\tsame = 1;\n"
    "\t\t\tfor (k = 0; k < 26; k++) {\n"
    "\t\t\t\tif (b[k] != g0245d_grid_shadow[k]) {\n"
    "\t\t\t\t\tsame = 0;\n"
    "\t\t\t\t\tbreak;\n"
    "\t\t\t\t}\n"
    "\t\t\t}\n"
    "\t\t}\n"
    "\t\tif (same == 0) {\n"
    "\t\t\tfor (k = 0; k < 26; k++) {\n"
    "\t\t\t\tg0245d_grid_shadow[k] = b[k];\n"
    "\t\t\t}\n"
    "\t\t}\n"
    "\t\tif (g0245d_grid_seen == 0) {\n"
    "\t\t\tg0245d_grid_seen = 1;\n"
    "\t\t\tg0245d_grid_rect(G0245D_GRID_X - 4, G0245D_GRID_Y - 4,\n"
    "\t\t\t    pitch + 4, 4, 1);\n"
    "\t\t\tg0245d_grid_rect(G0245D_GRID_X - 4, G0245D_GRID_Y,\n"
    "\t\t\t    4, gheight, 1);\n"
    "\t\t}\n"
    "\t}\n",
    "CURSOR",
)

patch(A, "unsigned int chunk = g0245d_grid_at + 16u;",
      "unsigned int chunk = g0245d_grid_at + 32u;", "CHUNK")

patch_re(
    A,
    r"(\t\t\t    \(b\[bit >> 3\] & \(unsigned char\)\(0x80u >> \(bit & 7u\)\)\) \? 1u : 0u\);\n\t\t\}\n)(\t\}\n\tg0245d_con_sync\(\);)",
    "\t\t\t    (b[bit >> 3] & (unsigned char)(0x80u >> (bit & 7u))) ? 1u : 0u);\n"
    "\t\t}\n"
    "\t\tif (g0245d_grid_at >= G0245D_GRID_ROWS * G0245D_GRID_COLS) {\n"
    "\t\t\tg0245d_grid_at = 0;\n"
    "\t\t}\n"
    "\t}\n"
    "\tg0245d_con_sync();",
    "WRAP",
)

patch(A, '"v755 "', '"v756 "', "TAG756")


print("v756 edits ok: " + ",".join(DONE))
