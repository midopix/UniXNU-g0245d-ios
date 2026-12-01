#!/bin/bash
# 本机 Ubuntu 构建 v515（v501 线）：定位 vm_pageout() 主函数内部卡点。
#
# v514 照片（10:06:39）：stage 停在 "v514 pgout entry"，v514 pgout pre scan 没出。
# 但 pre/post scan 探针插在 vm_pageout_continue()（3886 行）里，不是 vm_pageout()
# 主函数（5059 行）直接路径——插错函数了。
#
# vm_pageout() 主函数 entry 之后的关键调用：
#   splx(s) @5140 -> kernel_thread_start_priority(iothread) @5250
#   -> kernel_thread_start_priority(pressure) @5263 -> vm_object_reaper_init @5274
#   -> vm_compressor_init @5278 -> vm_pageout_continue @5309 [NOTREACHED]
# 本版在这些点插探针，精确定位。kernel_thread_start 创建线程可能触发无中断调度等待。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v515
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch vm_pageout() main body probes (idempotent) ==="
"$PY" - "$XW/osfmk/vm/vm_pageout.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

p = Path(sys.argv[1]); s = p.read_text()
STEPS = [
    ('\tsplx(s);\n', 'v515 pgout splx'),
    ('\tresult = kernel_thread_start_priority((thread_continue_t)vm_pageout_iothread_external,', 'v515 pgout pre iothread'),
    ('\tresult = kernel_thread_start_priority((thread_continue_t)vm_pressure_thread, NULL,', 'v515 pgout pre pressure'),
    ('\tvm_object_reaper_init();\n', 'v515 pgout pre reaper'),
    ('\t\tvm_compressor_init();\n', 'v515 pgout pre compressor'),
    ('\tvm_pageout_continue();\n', 'v515 pgout pre continue'),
]
for anchor, tag in STEPS:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('anchor missing for %s' % tag)
    s = s.replace(anchor, probe(tag) + anchor, 1)
p.write_text(s)
print('v515 probes:', sum(1 for _, t in STEPS if t in Path(sys.argv[1]).read_text()))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v515 pgout pre continue" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/vm/vm_pageout.c" || { echo PATCH_NO_V515; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v515 \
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
fail=0
for t in 'v515 pgout splx' 'v515 pgout pre iothread' 'v515 pgout pre pressure' 'v515 pgout pre reaper' 'v515 pgout pre compressor' 'v515 pgout pre continue'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V515; exit 1; }
echo "V515_BUILD_OK"
cat "$OUT/MD5.txt"
