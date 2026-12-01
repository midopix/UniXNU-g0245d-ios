#!/bin/bash
# v523 (v501 line): v522 proved that globally removing DAIFClr makes the boot die much
# earlier (monitor=0, procs=0, stage history completely empty).  So DAIFClr must stay.
# Key discovery: v522 panel showed GRP1=1 at that early point (ICC_IGRPEN1_EL1 written
# by pe_fiq.c:214), while v521 showed GRP1=0 later -> Group1 gets CLEARED by something
# during boot.
# Another key insight: v520/v521 history was completely flooded by worker-thread
# "v520 pre ast"/"v521 en lr" probes (10-line ring), so bsdinit's "v519 post splx"
# may have occurred but was scrolled out.  v523 keeps DAIFClr, rate-limits the noisy
# probe to the first 2 hits, and reads DAIF right after splx to see the actual state.
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v523
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) restore DAIFClr + rate-limit noisy pre-ast probe + DAIF-after-splx (idempotent) ==="
"$PY" - "$XW/osfmk/arm/machine_routines_common.c" "$XW/osfmk/vm/vm_pageout.c" <<'PYEOF'
import sys
from pathlib import Path

mp = Path(sys.argv[1]); s = mp.read_text()
mp2 = Path(sys.argv[2]); v = mp2.read_text()
if 'v523 post splx daif' in v:
    print('v523 already applied')
else:
    # 1) restore DAIFClr (revert v522)
    old_clr = ('\t{ extern void boot_progress_stage(const char *);\n'
               '\t  boot_progress_stage("v522 clr skipped"); }\n')
    new_clr = '\t\t__builtin_arm_wsr("DAIFClr", DAIFSC_STANDARD_DISABLE);\n'
    n = s.count(old_clr)
    if n != 1:
        raise SystemExit('DAIFClr restore anchor count !=1: %d' % n)
    s = s.replace(old_clr, new_clr, 1)
    # 2) rate-limit the high-frequency pre-ast probe so the 10-line history is not flooded
    old_pre = ('\t{ extern void boot_progress_stage(const char *);\n'
               '\t  boot_progress_stage("v520 pre ast"); }\n')
    new_pre = ('\t{ extern void boot_progress_stage(const char *);\n'
               '\t  static unsigned v523_pre_n;\n'
               '\t  if (v523_pre_n++ < 2) boot_progress_stage("v523 pre ast"); }\n')
    n = s.count(old_pre)
    if n != 1:
        raise SystemExit('pre-ast anchor count !=1: %d' % n)
    s = s.replace(old_pre, new_pre, 1)
    mp.write_text(s)
    # 3) read DAIF immediately after splx in vm_pageout
    old_post = ('\t{ extern void boot_progress_stage(const char *);\n'
                '\t  boot_progress_stage("v519 post splx"); }\n')
    new_post = ('\t{ extern void boot_progress_stage(const char *);\n'
                '\t  extern int snprintf(char *, unsigned long, const char *, ...);\n'
                '\t  static char v523_splx_buf[64];\n'
                '\t  snprintf(v523_splx_buf, sizeof(v523_splx_buf), "v523 post splx daif=%llx",\n'
                '\t           (unsigned long long)__builtin_arm_rsr64("DAIF"));\n'
                '\t  boot_progress_stage(v523_splx_buf); }\n')
    n = v.count(old_post)
    if n != 1:
        raise SystemExit('post-splx anchor count !=1: %d' % n)
    v = v.replace(old_post, new_post, 1)
    mp2.write_text(v)
    print('v523 applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v523 post splx daif" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/vm/vm_pageout.c" || { echo PATCH_NO_V523; exit 1; }
"$PY" -c 'import sys; sys.exit(0 if "DAIFClr" in open(sys.argv[1]).read() and "v523 pre ast" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/arm/machine_routines_common.c" || { echo PATCH_NO_V523_CLRT; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v523 \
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
for t in 'v523 pre ast' 'v523 post splx daif'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V523; exit 1; }
done
echo "V523_BUILD_OK"
cat "$OUT/MD5.txt"
