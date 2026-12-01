#!/bin/bash
# v528 (v501 line): v527's panel read, oldest->newest:
#   bsd_init: calling mountroot_post_hook, bsd_init: done, v512 post kdebug,
#   v524 ast loop, v512 post serialkbd, v512 post vmpagelocal, v512 post threadbind,
#   v512 post freedelayed, v514 call pageout, v523 post splx daif=200
# So bsd_init() returned and vm_pageout reached splx with DAIF=0x200 (IRQ unmasked).
# "v527 clearwait"/"v527 ubt done" are correct but sit just OUTSIDE the 10-line ring,
# pushed out by the six startup.c probes that follow.
# v528 silences every post-bsd_init startup probe plus the old proven ub probes and the
# bsd_init_kprintf replay, so the ring contains only the init-thread handshake:
#   v528 ubt enter -> v527 clearwait -> v527 ubt done -> v526 twr enter -> twr wait/boot
#   -> v525 astuser -> v525 bsdast -> v513 bsdinit enter ...
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v528
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) quiet startup tail + old ub probes, add v528 ubt enter (idempotent) ==="
"$PY" - "$XW/osfmk/kern/startup.c" "$XW/bsd/kern/bsd_init.c" "$XW/osfmk/vm/vm_pageout.c" <<'PYEOF'
import re, sys
from pathlib import Path

def probe(tag, indent='\t'):
    return (indent + '{ extern void boot_progress_stage(const char *);\n'
            + indent + '  boot_progress_stage("%s"); }\n' % tag)

# 1) startup.c: silence every boot_progress_stage block from here on
ps = Path(sys.argv[1]); s = ps.read_text()
if 'v528 quiet startup' in s:
    print('startup.c already applied')
else:
    pat = re.compile(r'\{\s*extern void boot_progress_stage\(const char \*\);\s*'
                     r'boot_progress_stage\("v51[24] [^"]*"\);\s*\}')
    n = len(pat.findall(s))
    if n < 6:
        raise SystemExit('startup probe count too low: %d' % n)
    s = pat.sub('/* v528 quiet startup */', s)
    ps.write_text(s)
    print('startup.c applied: %d probes silenced' % n)

# 2) bsd_init.c: drop old ub probes + macro replay, add ubt enter
pb = Path(sys.argv[2]); s = pb.read_text()
if 'v528 ubt enter' in s:
    print('bsd_init.c already applied')
else:
    # remove previously proven ub probes
    pat = re.compile(r'\{\s*extern void boot_progress_stage\(const char \*\);\s*'
                     r'boot_progress_stage\("v(?:509|511) ub [^"]*"\);\s*\}')
    n = len(pat.findall(s))
    s = pat.sub('/* v528 quiet ub */', s)
    # stop the bsd_init_kprintf macro from replaying into the ring
    old_macro = '\tboot_progress_stage("bsd_init: " x);'
    if old_macro in s:
        s = s.replace(old_macro, '\t/* v528 quiet bsdinit replay */', 1)
    # entry marker
    old = 'bsd_utaskbootstrap(void)\n{\n'
    new = 'bsd_utaskbootstrap(void)\n{\n' + probe('v528 ubt enter')
    m = s.count(old)
    if m != 1:
        raise SystemExit('ubt enter anchor !=1: %d' % m)
    s = s.replace(old, new, 1)
    pb.write_text(s)
    print('bsd_init.c applied: %d ub probes silenced' % n)
# 3) vm_pageout.c: the snprintf-based v523 post-splx probe survived the v527 sweep
#    (its text is passed as a variable).  v527 already proved splx completes with
#    DAIF=0x200, so silence it to free a ring slot.
pw = Path(sys.argv[3]); s = pw.read_text()
if 'v528 quiet splx' in s:
    print('vm_pageout.c already applied')
else:
    old = ('\t{ extern void boot_progress_stage(const char *);\n'
           '\t  extern int snprintf(char *, unsigned long, const char *, ...);\n'
           '\t  static char v523_splx_buf[64];\n'
           '\t  snprintf(v523_splx_buf, sizeof(v523_splx_buf), "v523 post splx daif=%llx",\n'
           '\t           (unsigned long long)__builtin_arm_rsr64("DAIF"));\n'
           '\t  boot_progress_stage(v523_splx_buf); }\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('post-splx snprintf anchor !=1: %d' % n)
    s = s.replace(old, '\t/* v528 quiet splx */\n', 1)
    pw.write_text(s)
    print('vm_pageout.c applied: post-splx probe silenced')
PYEOF
for f in "$XW/osfmk/kern/startup.c" "$XW/bsd/kern/bsd_init.c" "$XW/osfmk/vm/vm_pageout.c"; do
  "$PY" -c 'import sys; sys.exit(0 if "v528" in open(sys.argv[1]).read() else 1)' "$f" || {
    echo "PATCH_NO_V528 $f"; exit 1; }
done

echo "=== 1) build ==="
G0245D_VER=v528 \
G0245D_OUT="$OUT" \
G0245D_UX=/home/myth/g0245d-clean/UniXNU-runtime \
G0245D_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios \
G0245D_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common \
bash "$PKG/build_v501_env.sh"
RC=$?
echo "build rc=$RC"
[ "$RC" -eq 0 ] || exit 1

echo "=== 2) gate ==="
K=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho
for t in 'v528 ubt enter' 'v527 clearwait' 'v527 ubt done' 'v526 twr enter' 'v525 astuser' 'v525 bsdast'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V528; exit 1; }
done
for t in 'v512 post kdebug' 'v509 ub cloneproc' 'v523 post splx daif'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  quiet [$N] $t (expect 0)"
  [ "$N" -eq 0 ] || { echo GATE_NOT_QUIET_V528; exit 1; }
done
echo "V528_BUILD_OK"
cat "$OUT/MD5.txt"
