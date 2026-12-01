#!/bin/bash
# v527 (v501 line): v526 added "v526 twr enter/wait/boot" inside task_wait_to_return but the
# panel still shows only the pageout ring.  That is not conclusive: the pageout thread emits
# 10 probes at ~6s and they exactly fill the 10-line ring, so an earlier init-thread probe
# would have been pushed out.
# v527 therefore REMOVES every vm_pageout boot_progress_stage block (all 18 of them: the
# pageout path is already proven by v524's clean in-order closure) and adds two markers on
# the init-thread handshake:
#   v527 clearwait  - bsd_utaskbootstrap() has just called task_clear_return_wait()
#   v527 ubt done   - bsd_utaskbootstrap() returned
# With the ring no longer flooded, v526 twr enter/wait/boot become visible and we can tell
# whether the init thread is scheduled at all.
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v527
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) drop pageout probes + add init handshake markers (idempotent) ==="
"$PY" - "$XW/osfmk/vm/vm_pageout.c" "$XW/bsd/kern/bsd_init.c" <<'PYEOF'
import re, sys
from pathlib import Path

def probe(tag, indent='\t'):
    return (indent + '{ extern void boot_progress_stage(const char *);\n'
            + indent + '  boot_progress_stage("%s"); }\n' % tag)

# 1) remove all pageout probe blocks
pv = Path(sys.argv[1]); s = pv.read_text()
if 'v527 quiet pageout' in s:
    print('vm_pageout.c already applied')
else:
    pat = re.compile(r'\{\s*extern void boot_progress_stage\(const char \*\);\s*'
                     r'boot_progress_stage\("v5\d\d [^"]*"\);\s*\}')
    n = len(pat.findall(s))
    if n < 15:
        raise SystemExit('pageout probe count too low: %d' % n)
    s = pat.sub('/* v527 quiet pageout */', s)
    # the v525 rate-limited variants use a static counter; catch those too
    pat2 = re.compile(r'\{\s*extern void boot_progress_stage\(const char \*\);\s*'
                      r'static unsigned v525_n_\w+;\s*'
                      r'if \(v525_n_\w+\+\+ < 1\) boot_progress_stage\("v525 pgloop \w+"\);\s*\}')
    n2 = len(pat2.findall(s))
    s = pat2.sub('/* v527 quiet pageout */', s)
    pv.write_text(s)
    print('vm_pageout.c applied: %d plain + %d pgloop probes removed' % (n, n2))

# 2) init handshake markers in bsd_utaskbootstrap
pb = Path(sys.argv[2]); s = pb.read_text()
if 'v527 clearwait' in s:
    print('bsd_init.c already applied')
else:
    old = '\ttask_clear_return_wait(get_threadtask(thread), TCRW_CLEAR_ALL_WAIT);\n'
    new = (old + probe('v527 clearwait'))
    n = s.count(old)
    if n != 1:
        raise SystemExit('clearwait anchor !=1: %d' % n)
    s = s.replace(old, new, 1)
    old2 = ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("v509 ub done"); }\n}')
    new2 = ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("v509 ub done"); }\n'
            + probe('v527 ubt done') + '}')
    n = s.count(old2)
    if n != 1:
        raise SystemExit('ubt done anchor !=1: %d' % n)
    s = s.replace(old2, new2, 1)
    pb.write_text(s)
    print('bsd_init.c applied')
PYEOF
for f in "$XW/osfmk/vm/vm_pageout.c" "$XW/bsd/kern/bsd_init.c"; do
  "$PY" -c 'import sys; sys.exit(0 if "v527" in open(sys.argv[1]).read() else 1)' "$f" || {
    echo "PATCH_NO_V527 $f"; exit 1; }
done

echo "=== 1) build ==="
G0245D_VER=v527 \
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
for t in 'v527 clearwait' 'v527 ubt done' 'v526 twr enter' 'v525 astuser'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V527; exit 1; }
done
NQ=$(strings "$K" | grep -cF 'v514 pgout' || true)
echo "  pageout probes left: $NQ (expect 0)"
[ "$NQ" -eq 0 ] || { echo GATE_PAGEOUT_NOT_QUIET; exit 1; }
echo "V527_BUILD_OK"
cat "$OUT/MD5.txt"
