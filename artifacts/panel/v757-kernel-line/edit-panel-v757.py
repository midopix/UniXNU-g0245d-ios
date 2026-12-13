#!/usr/bin/env python3
"""v757: put the fault's lr into the matrix and promote the checksum.

The v756 clip decoded to a coherent record -- magic, ver 31, phase, step,
done, esr 0x96000047, far 0x00882000, ex 99 -- and the pc resolved to
__bcopyout + 0x1c in the v756 symbol table.  What it does not say is *who
called* bcopyout, and that is the only thing left to learn.  So the matrix
grows by one field: b[25..28] = low 32 bits of the faulting lr, painted the
same way as pc.

Space: 31 bytes = 248 bits, sixteen columns by sixteen rows (256 cells), the
last eight cells tying to zero.  The grid moves up to y1296 so 16 rows end at
1680, clear of the heartbeat row at 1696.

CRC-8 was measured useless here: 153 different two-bit flips reproduce the
same byte, so a mismatch said nothing.  CRC-16/CCITT over 29 bytes replaces
it, and the shift also lets a single bad cell be localised instead of guessed.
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


def patch_re(path, pattern, new, tag):
    import re
    p = root + "/" + path
    s = open(p).read()
    s2, n = re.subn(pattern, new, s, count=1, flags=re.S)
    if n != 1:
        print("ANCHOR_%s_RE_%d" % (tag, n))
        sys.exit(1)
    open(p, "w").write(s2)
    DONE.append(tag)


A = "osfmk/arm/arm_init.c"
S = "osfmk/arm64/sleh.c"

# --- taller matrix, moved up so 16 rows clear the heartbeat row -------------
patch(A, "#define G0245D_GRID_Y      1312u",
      "#define G0245D_GRID_Y      1296u", "GRID_Y3")
patch(A, "#define G0245D_GRID_ROWS   13u",
      "#define G0245D_GRID_ROWS   16u", "GRID_ROWS")
patch(A, "#define G0245D_GRID_VER    31",
      "#define G0245D_GRID_VER    32", "GRID_VER")

# --- payload grows to 31 bytes; b[31] stays zero for the spare 8 cells ------
patch(A, "\tunsigned char b[26];", "\tunsigned char b[32];", "PAYLOAD_BUF")
patch(A, "static unsigned char g0245d_grid_shadow[26];",
      "static unsigned char g0245d_grid_shadow[32];", "SHADOW")

patch(A, "\t\tunsigned int i;\n\n\t\tb[0] = 0xA5u;",
      "\t\tunsigned int i;\n"
      "\t\textern unsigned long long g0245d_kflt_lr;\n"
      "\n\t\tb[0] = 0xA5u;", "LR_EXTERN")

patch(A, "\t\tb[25] = g0245d_crc8(b, 25);",
      "\t\tfor (i = 0; i < 4; i++) {\n"
      "\t\t\tb[25 + i] = (unsigned char)\n"
      "\t\t\t    ((g0245d_kflt_lr >> (8 * i)) & 0xffu);\n"
      "\t\t}\n"
      "\t\t{\n"
      "\t\t\tunsigned int c16 = g0245d_crc16(b, 29);\n"
      "\n"
      "\t\t\tb[29] = (unsigned char)(c16 & 0xffu);\n"
      "\t\t\tb[30] = (unsigned char)((c16 >> 8) & 0xffu);\n"
      "\t\t\tb[31] = 0u;\n"
      "\t\t}", "LR_CRC16")

patch(A, "for (k = 0; k < 26; k++) {", "for (k = 0; k < 31; k++) {",
      "SHADOW_LOOP", count=2)

# --- the lr itself, recorded where the panic record is written -------------
patch(A, "unsigned long long g0245d_kflt_pc;",
      "unsigned long long g0245d_kflt_pc;\nunsigned long long g0245d_kflt_lr;",
      "LR_GLOBAL")

patch(S, "\t\t\textern unsigned long long g0245d_kflt_pc;\n"
         "\t\t\tg0245d_exec_stage = 99;",
      "\t\t\textern unsigned long long g0245d_kflt_pc;\n"
      "\t\t\textern unsigned long long g0245d_kflt_lr;\n"
      "\t\t\tg0245d_exec_stage = 99;", "SLEH_LR_EXTERN")

patch(S, "\t\t\tg0245d_kflt_pc = (unsigned long long)get_saved_state_pc(state);\n",
      "\t\t\tg0245d_kflt_pc = (unsigned long long)get_saved_state_pc(state);\n"
      "\t\t\tg0245d_kflt_lr = (unsigned long long)get_saved_state_lr(state);\n",
      "SLEH_LR_SET")

print("v757 edits ok: " + ",".join(DONE))
