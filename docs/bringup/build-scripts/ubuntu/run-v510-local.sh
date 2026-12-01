#!/bin/bash
# 本机 Ubuntu 构建 v510（v501 线）：把 fork_create_child() 摊开。
#
# v509 照片（09:26:44）：
#   stage 停在 "v509 cp forkproc"，而 "v509 ub cloneproc"（cloneproc 返回后
#   才打）没出现 -> forkproc() 成功，卡在 cloneproc() 内的 fork_create_child()。
#
# fork_create_child() 里三个关键调用：
#   1) task_create_internal()      -> 建 task/pmap/vm_map（可能是阻塞分配）
#   2) main_thread_create_waiting()-> 建主线程
#   3) thread_yield_internal(1)    -> 主动让核（中断关着可能永远回不来）
#
# 本版插 4 个探针切开：
#   v510 fc enter      = 进入 fork_create_child
#   v510 fc task ok    = task_create_internal 返回
#   v510 fc thread ok  = main_thread_create_waiting 返回
#   v510 fc pre-yield  = 即将 thread_yield_internal(1)
#
# 判读：
#   - 停在 enter 后、task ok 前 = task_create_internal 内（pmap/vm_map 分配）
#   - 停在 task ok 后、thread ok 前 = main_thread_create_waiting 内
#   - 停在 thread ok 后、pre-yield 前 = thread_set_tag 等中间逻辑
#   - 停在 pre-yield 但 "v509 cp thread" 没出 = thread_yield_internal 把核让走不回来
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v510
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch kern_fork.c: fork_create_child probes (idempotent) ==="
"$PY" - "$XW/bsd/kern/kern_fork.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

p = Path(sys.argv[1]); s = p.read_text()
STEPS = [
    ('\tproc_ro = proc_get_ro(child_proc);\n', 'v510 fc enter'),
    ('\t    (TRW_LRETURNWAIT | TRW_LRETURNWAITER),                     /* All created threads will wait in task_wait_to_return */\n\t    child_task);\n', 'v510 fc task ok'),
    ('\t    task_get_return_wait_event(child_task),\n\t    &child_thread);\n', 'v510 fc thread ok'),
    ('\tthread_yield_internal(1);\n', 'v510 fc pre-yield'),
]
for anchor, tag in STEPS:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('kern_fork anchor missing for %s' % tag)
    s = s.replace(anchor, anchor + probe(tag), 1)
p.write_text(s)
print('v510 probes:', sum(1 for _, t in STEPS if t in Path(sys.argv[1]).read_text()))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v510 fc pre-yield" in open(sys.argv[1]).read() else 1)' \
    "$XW/bsd/kern/kern_fork.c" || { echo PATCH_NO_V510; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v510 \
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
for t in 'v510 fc enter' 'v510 fc task ok' 'v510 fc thread ok' 'v510 fc pre-yield'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V510; exit 1; }
echo "V510_BUILD_OK"
cat "$OUT/MD5.txt"
