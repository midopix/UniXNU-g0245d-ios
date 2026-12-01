#!/bin/bash
# v524 (v501 line): v523 proved bsdinit walked FAR past splx -- "v515 pgout pre continue"
# (vm_pageout.c:5347) and the v514 pgout loop probes all appeared, plus IOKit NVRAM
# console logs.  The v519 "stuck in splx" conclusion is void: the post-splx probe was
# simply scrolled out of the 10-line history by the high-frequency "v520 ast loop" probe.
# v524 rate-limits the ast-loop probe to the first 3 hits so the history can reveal the
# real current stage.  All bypasses (AST, bindcall, etc.) stay unchanged.
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v524
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) rate-limit ast-loop probe (idempotent) ==="
"$PY" - "$XW/osfmk/arm/machine_routines_common.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'v524 ast loop' in s:
    print('v524 already applied')
else:
    old = ('\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v520 ast loop"); }\n')
    new = ('\t{ extern void boot_progress_stage(const char *);\n'
           '\t  static unsigned v524_ast_n;\n'
           '\t  if (v524_ast_n++ < 3) boot_progress_stage("v524 ast loop"); }\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('ast-loop anchor count !=1: %d' % n)
    s = s.replace(old, new, 1)
    p.write_text(s)
    print('v524 applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v524 ast loop" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/arm/machine_routines_common.c" || { echo PATCH_NO_V524; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v524 \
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
for t in 'v524 ast loop' 'v523 post splx daif'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V524; exit 1; }
done
echo "V524_BUILD_OK"
cat "$OUT/MD5.txt"
