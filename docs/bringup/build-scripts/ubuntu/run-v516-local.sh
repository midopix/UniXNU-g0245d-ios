#!/bin/bash
# 本机 Ubuntu 构建 v516（v501 线）：定位 vm_pageout() entry->splx 间卡点。
# v515 照片（10:11:25）：停在 v514 pgout entry，无 v515 探针
#   -> v515/v514 同卡点，在 entry 到 splx(s) 之间（sched prio / thread groups）
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
OUT=/home/myth/g0245d-auto/auto/v516

emit() { printf '\t{ extern void boot_progress_stage(const char *);\n\t  boot_progress_stage("%s"); }\n' "$1"; }

if grep -q "v516 post splsched" "$XW/osfmk/vm/vm_pageout.c"; then
  echo "v516 probes already present (idempotent)"
else
"$PY" - "$XW/osfmk/vm/vm_pageout.c" <<'PYEOF'
import sys
from pathlib import Path
p=Path(sys.argv[1]); s=p.read_text()
def emit(tag):
    return '\t{ extern void boot_progress_stage(const char *);\n\t  boot_progress_stage("%s"); }\n' % tag
STEPS=[
 ('\ts = splsched();\n', 'v516 post splsched'),
 ('\t\tsched_set_kernel_thread_priority(self, BASEPRI_VM);\n', 'v516 post prio'),
 ('\tthread_lock(self);\n\tself->options |= TH_OPT_VMPRIV;\n', 'v516 pre threadlock'),
 ('\tif (!self->reserved_stack) {\n', 'v516 pre stack'),
 ('\tif (vm_pageout_state.vm_restricted_to_single_processor == TRUE &&\n\t    vps_dynamic_priority_enabled == FALSE) {\n', 'v516 pre vmbind'),
 ('\tPE_parse_boot_argn("vmpgo_protect_realtime",\n', 'v516 pre protectarg'),
]
for a,t in STEPS:
    n=s.count(a)
    assert n==1, (t,n)
    s=s.replace(a, emit(t)+a, 1)
p.write_text(s)
print('v516 probes:', sum(1 for _,t in STEPS if t in s))
PYEOF
fi

"$PY" -c 'import sys; sys.exit(0 if "v516 pre protectarg" in open(sys.argv[1]).read() else 1)' "$XW/osfmk/vm/vm_pageout.c"

echo "=== 1) build ==="
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
G0245D_VER=v516 \
G0245D_OUT="$OUT" \
G0245D_UX=/home/myth/g0245d-clean/UniXNU-runtime \
G0245D_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios \
G0245D_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common \
bash "$PKG/build_v501_env.sh"

echo "=== 2) gate ==="
K=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho
fail=0
for t in 'v516 post splsched' 'v516 pre threadlock' 'v516 pre stack' 'v516 pre vmbind' 'v516 pre protectarg'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V516; exit 1; }
echo "V516_BUILD_OK"
md5sum "$OUT/boot.img"
