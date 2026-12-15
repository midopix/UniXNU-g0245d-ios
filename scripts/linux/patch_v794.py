#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""v794: diagnose the two aborts seen in the v793 recording, and stop the
kext-summary buffer from being write-protected (the only known trigger of
the L0 permission fault in bzero).

Changes (all additive except the one protection constant):
  A. osfmk/arm/arm_init.c      -- v794 counters next to g0245d_abt_n
  B. osfmk/arm64/sleh.c        -- classify every kernel abort at entry,
                                  kprintf the first 8, paint rows 43/45,
                                  and mark the "Unclassified" branch on row 41
  C. libkern/c++/OSKext.cpp    -- trace updateLoadedKextSummaries buffer +
                                  its vm_map_protect result, and keep the
                                  summary buffer writable (VM_PROT_DEFAULT)
                                  instead of write-protecting it to READ.
"""
import sys, os, shutil, time

import os as _os
X = _os.environ.get("G0245D_XNU_WORK")
if not X:
    raise SystemExit("set G0245D_XNU_WORK to the patched xnu-work tree")
ARM = X + "/osfmk/arm/arm_init.c"
SLEH = X + "/osfmk/arm64/sleh.c"
OSK = X + "/libkern/c++/OSKext.cpp"

def rd(p):
    with open(p, "r", encoding="utf-8", errors="surrogateescape") as f:
        return f.read()

def wr(p, s):
    with open(p, "w", encoding="utf-8", errors="surrogateescape", newline="\n") as f:
        f.write(s)

def backup(p):
    b = "/tmp/v794bak_" + os.path.basename(p) + "." + time.strftime("%H%M%S")
    shutil.copy2(p, b)
    print("backup", p, "->", b)

# ---------------------------------------------------------------- A
s = rd(ARM)
if "g0245d_db_n" not in s:
    old = "unsigned int g0245d_abt_n;\n"
    new = ("unsigned int g0245d_abt_n;\n"
           "\n"
           "/* g0245d v794: abort classification, filled in by handle_kernel_abort()\n"
           " * before vm_fault() is considered.  db_fc is DFSC (esr & 0x3f), the\n"
           " * db_vf/db_tf/db_af flags are the is_*_fault() verdicts, db_x23 is\n"
           " * the faulting thread's x23 (the far=0 namecache walk uses it) and\n"
           " * db_else counts entries into the \"Unclassified kernel abort\" branch.\n"
           " */\n"
           "unsigned int g0245d_db_n;\n"
           "unsigned int g0245d_db_fc;\n"
           "unsigned int g0245d_db_vf;\n"
           "unsigned int g0245d_db_tf;\n"
           "unsigned int g0245d_db_af;\n"
           "unsigned int g0245d_db_x23;\n"
           "unsigned int g0245d_db_else;\n")
    assert old in s, "arm_init.c: g0245d_abt_n anchor missing"
    backup(ARM)
    s = s.replace(old, new, 1)
    wr(ARM, s)
    print("A ok: arm_init.c counters")
else:
    print("A skip: already patched")

# ---------------------------------------------------------------- B
s = rd(SLEH)
if "g0245d v794 abt" not in s:
    old = ("\t  } }\n"
           "\tthread_t thread = current_thread();\n")
    new = (old.replace("\tthread_t thread = current_thread();\n", "") +
           "\t/* g0245d v794: classify the abort before anything else runs and leave\n"
           "\t * the verdict on the board.  is_vm_fault() lists permission faults\n"
           "\t * L1..L3 only, so an L0 permission fault (DFSC 0xf, the\n"
           "\t * `esr=0x9600004f' seen in v793) drops into the \"Unclassified\"\n"
           "\t * branch and panics without ever calling vm_fault().  Rows 43/45\n"
           "\t * are free -- 47/49 carry the 782/790 counters. */\n"
           "\t{ extern unsigned int g0245d_db_n, g0245d_db_fc, g0245d_db_vf,\n"
           "\t      g0245d_db_tf, g0245d_db_af, g0245d_db_x23;\n"
           "\t  extern void g0245d_pin_val2(unsigned int, const char *,\n"
           "\t      unsigned long long, const char *, unsigned long long);\n"
           "\t  static unsigned int v794_busy;\n"
           "\t  unsigned long long v794_x23 = 0;\n"
           "\t  unsigned long long v794_lr = 0;\n"
           "\n"
           "\t  if (is_saved_state32(state)) {\n"
           "\t\t  v794_lr = (unsigned long long)const_saved_state32(state)->lr;\n"
           "\t  } else {\n"
           "\t\t  v794_x23 = (unsigned long long)const_saved_state64(state)->x[23];\n"
           "\t\t  v794_lr = (unsigned long long)const_saved_state64(state)->lr;\n"
           "\t  }\n"
           "\t  g0245d_db_n++;\n"
           "\t  g0245d_db_fc = (unsigned int)(esr & 0x3fu);\n"
           "\t  g0245d_db_vf = is_vm_fault(fault_code) ? 1u : 0u;\n"
           "\t  g0245d_db_tf = is_translation_fault(fault_code) ? 1u : 0u;\n"
           "\t  g0245d_db_af = is_alignment_fault(fault_code) ? 1u : 0u;\n"
           "\t  g0245d_db_x23 = (unsigned int)(v794_x23 & 0xffffffffULL);\n"
           "\t  if (g0245d_db_n <= 8u) {\n"
           "\t\t  kprintf(\"g24 v794 abt%u pc=%x far=%x fc=%x vf=%u tf=%u af=%u x23=%x lr=%x\\n\",\n"
           "\t\t      g0245d_db_n,\n"
           "\t\t      (unsigned int)((unsigned long long)get_saved_state_pc(state) & 0xffffffffULL),\n"
           "\t\t      (unsigned int)fault_addr, g0245d_db_fc, g0245d_db_vf,\n"
           "\t\t      g0245d_db_tf, g0245d_db_af, g0245d_db_x23,\n"
           "\t\t      (unsigned int)(v794_lr & 0xffffffffULL));\n"
           "\t  }\n"
           "\t  if (v794_busy == 0u) {\n"
           "\t\t  v794_busy = 1u;\n"
           "\t\t  g0245d_pin_val2(21, \"794fc\",\n"
           "\t\t      (unsigned long long)g0245d_db_fc,\n"
           "\t\t      \"vf\", (unsigned long long)g0245d_db_vf);\n"
           "\t\t  g0245d_pin_val2(22, \"794n\",\n"
           "\t\t      (unsigned long long)g0245d_db_n,\n"
           "\t\t      \"x23\", v794_x23);\n"
           "\t\t  v794_busy = 0u;\n"
           "\t  } }\n"
           "\tthread_t thread = current_thread();\n")
    assert s.count(old) == 1, "sleh.c: abort-entry anchor not unique"
    backup(SLEH)
    s = s.replace(old, new, 1)

    old2 = ("\t} else {\n"
            "\t\t{ extern unsigned int g0245d_pz; g0245d_pz = 4; }\n"
            "\t\tkprintf(\"Unclassified kernel abort (fault_code=0x%x)\\n\", fault_code);\n"
            "\t}\n")
    new2 = ("\t} else {\n"
            "\t\t{ extern unsigned int g0245d_pz; g0245d_pz = 4; }\n"
            "\t\t/* g0245d v794: this is the branch an L0 permission fault takes;\n"
            "\t\t * row 41 makes it visible even when the console is gone. */\n"
            "\t\t{ extern unsigned int g0245d_db_else, g0245d_db_x23;\n"
            "\t\t  extern void g0245d_pin_val2(unsigned int, const char *,\n"
            "\t\t      unsigned long long, const char *, unsigned long long);\n"
            "\t\t  g0245d_db_else++;\n"
            "\t\t  g0245d_pin_val2(20, \"794el\",\n"
            "\t\t      (unsigned long long)g0245d_db_else,\n"
            "\t\t      \"x23\", (unsigned long long)g0245d_db_x23); }\n"
            "\t\tkprintf(\"Unclassified kernel abort (fault_code=0x%x)\\n\", fault_code);\n"
            "\t}\n")
    assert s.count(old2) == 1, "sleh.c: unclassified-branch anchor not unique"
    s = s.replace(old2, new2, 1)
    wr(SLEH, s)
    print("B ok: sleh.c abort diagnostics")
else:
    print("B skip: already patched")

# ---------------------------------------------------------------- C
s = rd(OSK)
if "v794 kextsum" not in s:
    old = ("\t\tresult = vm_map_protect(kernel_map,\n"
           "\t\t    start,\n"
           "\t\t    end,\n"
           "\t\t    VM_PROT_DEFAULT,\n"
           "\t\t    FALSE);\n"
           "\t\tif (result != KERN_SUCCESS) {\n"
           "\t\t\tgoto finish;\n"
           "\t\t}\n"
           "\t}\n")
    new = ("\t\tresult = vm_map_protect(kernel_map,\n"
           "\t\t    start,\n"
           "\t\t    end,\n"
           "\t\t    VM_PROT_DEFAULT,\n"
           "\t\t    FALSE);\n"
           "\t\t{ extern \"C\" void kprintf(const char *fmt, ...);\n"
           "\t\t  static unsigned int v794_ks;\n"
           "\t\t  if (v794_ks < 8u) {\n"
           "\t\t\t  v794_ks++;\n"
           "\t\t\t  kprintf(\"g24 v794 kextsum%u buf=%x sz=%x ret=%d\\n\", v794_ks,\n"
           "\t\t\t      (unsigned int)(vm_map_offset_t)summaryHeader,\n"
           "\t\t\t      (unsigned int)summarySize, (int)result);\n"
           "\t\t  } }\n"
           "\t\tif (result != KERN_SUCCESS) {\n"
           "\t\t\tgoto finish;\n"
           "\t\t}\n"
           "\t}\n")
    assert s.count(old) == 1, "OSKext.cpp: reuse-protect anchor not unique"
    backup(OSK)
    s = s.replace(old, new, 1)

    old2 = "\tbzero(summaryHeader, summarySize);\n"
    new2 = ("\t{ extern \"C\" void kprintf(const char *fmt, ...);\n"
            "\t  static unsigned int v794_kb;\n"
            "\t  if (v794_kb < 8u) {\n"
            "\t\t  v794_kb++;\n"
            "\t\t  kprintf(\"g24 v794 bzero%u hdr=%x sz=%x\\n\", v794_kb,\n"
            "\t\t      (unsigned int)(vm_map_offset_t)summaryHeader,\n"
            "\t\t      (unsigned int)summarySize);\n"
            "\t  } }\n"
            "\tbzero(summaryHeader, summarySize);\n")
    assert s.count(old2) == 1, "OSKext.cpp: bzero anchor not unique"
    s = s.replace(old2, new2, 1)

    old3 = ("\t/* Write protect the buffer and move it into place.\n"
            "\t */\n"
            "\n"
            "\tstart = (vm_map_offset_t) summaryHeader;\n"
            "\tend = start + summarySize;\n"
            "\n"
            "\tresult = vm_map_protect(kernel_map, start, end, VM_PROT_READ, FALSE);\n")
    new3 = ("\t/* g0245d v794: do NOT write protect the summary buffer.\n"
            "\t * v793 panicked with a level-0 permission fault (esr 0x9600004f) in\n"
            "\t * bzero() right after the re-protect to VM_PROT_DEFAULT above, i.e.\n"
            "\t * this pmap takes the READ downgrade but does not hand the write bit\n"
            "\t * back on the next pass.  Leaving the buffer writable removes the only\n"
            "\t * known trigger; it is kernel-private memory that nothing else maps.\n"
            "\t */\n"
            "\n"
            "\tstart = (vm_map_offset_t) summaryHeader;\n"
            "\tend = start + summarySize;\n"
            "\n"
            "\tresult = vm_map_protect(kernel_map, start, end, VM_PROT_DEFAULT, FALSE);\n")
    assert s.count(old3) == 1, "OSKext.cpp: write-protect anchor not unique"
    s = s.replace(old3, new3, 1)
    wr(OSK, s)
    print("C ok: OSKext.cpp traces + buffer stays writable")
else:
    print("C skip: already patched")

print("v794 patch complete")
