#!/bin/bash
# 本机 Ubuntu 构建 v518（v501 线）：跳过 thread_vm_bind_group_add() 的 thread_block 让核。
# v517 照片（10:37:58）：stage 停 v517 pre bindcall，post bindcall 没出
#   -> thread_vm_bind_group_add() 内部 thread_bind(master_processor)+thread_block 永久让核（单核无定时器中断）。
# boot 阶段不需要把 pageout daemon 绑 master processor，直接跳过；thread_group_vm_add 无让核，保留。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v518
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) skip thread_vm_bind_group_add (idempotent) ==="
"$PY" - "$XW/osfmk/vm/vm_pageout.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

p = Path(sys.argv[1]); s = p.read_text()
# v517 插入后的 bind 块：pre bindcall / call / post bindcall
anchor = ('\tif (vm_pageout_state.vm_restricted_to_single_processor == TRUE &&\n'
          '\t    vps_dynamic_priority_enabled == FALSE) {\n'
          + probe('v517 pre bindcall')
          + '\t\tthread_vm_bind_group_add();\n'
          '\t}\n'
          + probe('v517 post bindcall'))
repl = ('\tif (vm_pageout_state.vm_restricted_to_single_processor == TRUE &&\n'
        '\t    vps_dynamic_priority_enabled == FALSE) {\n'
        + probe('v518 bindcall skipped')
        + '\t}\n')
if 'v518 bindcall skipped' in s:
    print('v518 already applied')
else:
    n = s.count(anchor)
    if n != 1:
        raise SystemExit('bind anchor count !=1: %d' % n)
    s = s.replace(anchor, repl, 1)
    p.write_text(s)
    print('v518 applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v518 bindcall skipped" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/vm/vm_pageout.c" || { echo PATCH_NO_V518; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v518 \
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
N=$(strings "$K" | grep -cF 'v518 bindcall skipped' || true)
echo "  gate [$N] v518 bindcall skipped"
[ "$N" -gt 0 ] || { echo GATE_FAILED_V518; exit 1; }
echo "V518_BUILD_OK"
cat "$OUT/MD5.txt"
