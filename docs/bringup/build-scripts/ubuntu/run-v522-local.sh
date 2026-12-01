#!/bin/bash
# v522 (v501 line): v521 LR tracing showed the repeated ml_set_interrupts_enabled(TRUE)
# callers are thread_call_thread / lck_rw_lock_exclusive / Call_continuation, i.e. kernel
# worker threads, not bsdinit.  bsdinit is still stuck inside splx(s) at vm_pageout.c:
#   v515 pgout splx  ->  splx(s)  ->  v519 post splx   (never appears)
# v520 bypassed AST_URGENT but v519 post splx still never appears.  The remaining
# suspect is the DAIFClr itself: unmasking IRQ lets a pending GIC interrupt in, and
# sleh never returns (IRQ=0/0 means the hook is not even reached).
# This build removes the DAIFClr write (diagnostic only) so we can see whether
# bsdinit advances past splx when interrupts stay masked.  v521 LR probe is removed
# to keep the 10-line history from being flushed by worker-thread chatter.
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v522
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) skip DAIFClr in ml_set_interrupts_enabled_with_debug (idempotent) ==="
"$PY" - "$XW/osfmk/arm/machine_routines_common.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'v522 clr skipped' in s:
    print('v522 already applied')
else:
    old = ('\t{ extern void boot_progress_stage(const char *);\n'
           '\t  extern int snprintf(char *, unsigned long, const char *, ...);\n'
           '\t  static char v521_lr_buf[64];\n'
           '\t  snprintf(v521_lr_buf, sizeof(v521_lr_buf), "v521 en lr=%p", __builtin_return_address(0));\n'
           '\t  boot_progress_stage(v521_lr_buf); }\n'
           '\t\t__builtin_arm_wsr("DAIFClr", DAIFSC_STANDARD_DISABLE);\n')
    new = ('\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v522 clr skipped"); }\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('DAIFClr anchor count !=1: %d' % n)
    s = s.replace(old, new, 1)
    p.write_text(s)
    print('v522 applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v522 clr skipped" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/arm/machine_routines_common.c" || { echo PATCH_NO_V522; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v522 \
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
for t in 'v522 clr skipped' 'v519 post splx'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V522; exit 1; }
done
echo "V522_BUILD_OK"
cat "$OUT/MD5.txt"
