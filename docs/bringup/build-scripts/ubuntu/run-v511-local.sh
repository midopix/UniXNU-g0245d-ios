#!/bin/bash
# 本机 Ubuntu 构建 v511（v501 线）：跳过 fork_create_child 的 thread_yield_internal。
#
# v510 照片（09:34:46）：
#   stage 停在 "v510 fc pre-yield"，task_create_internal / main_thread_create_waiting
#   全部成功。pre-yield 探针在 yield 之后却显示了，但 "v509 cp thread"（cloneproc
#   收到 fork_create_child 返回值后）和 "v509 ub cloneproc" 都没出。
#   => thread_yield_internal(1) 让核后，因为没有定时器中断（面板 IRQ=0/0，
#      GICR_ISENABLER0=0x80000002，PPI27 未 enable），单核再也没调度回来。
#
# 本版：
#   1) 把 bad: 处的 thread_yield_internal(1) 换成空操作（boot 单线程阶段不需要让核；
#      子线程本来就在 task_wait_to_return 等 task_clear_return_wait 唤醒）
#   2) 在 cloneproc 返回路径加密集探针，确认是否走到 v509 cp thread / ub cloneproc
#   3) 在 bsd_utaskbootstrap 里 task_clear_return_wait 前后插探针，看唤醒子线程是否卡
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v511
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch: skip yield + dense probes (idempotent) ==="
"$PY" - "$XW/bsd/kern/kern_fork.c" "$XW/bsd/kern/bsd_init.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

# --- kern_fork.c: 跳过 yield，插入返回路径探针 ---
p = Path(sys.argv[1]); s = p.read_text()
if 'v511 yield skipped' not in s:
    anchor = '\tthread_yield_internal(1);\n'
    if anchor not in s:
        raise SystemExit('kern_fork yield anchor missing')
    repl = ('\t/* v511: skip thread_yield_internal(1) - no timer IRQ on this core */\n'
            + probe('v511 yield skipped'))
    s = s.replace(anchor, repl, 1)
# cloneproc 返回路径探针（在 fork_create_child 返回后、NULL 检查后）
for anchor, tag in [
    ('\tchild_task = get_threadtask(child_thread);\n', 'v511 cp got thread'),
    ('\tpinsertchild(parent_proc, child_proc, in_exec);\n', 'v511 cp pinsertchild'),
]:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('kern_fork anchor missing for %s' % tag)
    s = s.replace(anchor, anchor + probe(tag), 1)
p.write_text(s)

# --- bsd_init.c: task_clear_return_wait 前后探针 ---
p = Path(sys.argv[2]); s = p.read_text()
for anchor, tag, where in [
    ('\tipc_task_enable(get_threadtask(thread));\n', 'v511 ub pre ipctask', 'after'),
    ('\ttask_clear_return_wait(get_threadtask(thread), TCRW_CLEAR_ALL_WAIT);\n', 'v511 ub pre waitclear', 'after'),
]:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('bsd_init anchor missing for %s' % tag)
    s = s.replace(anchor, anchor + probe(tag), 1)
p.write_text(s)
print('v511 patched')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v511 yield skipped" in open(sys.argv[1]).read() else 1)' \
    "$XW/bsd/kern/kern_fork.c" || { echo PATCH_NO_V511; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v511 \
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
for t in 'v511 yield skipped' 'v511 cp got thread' 'v511 cp pinsertchild' 'v511 ub pre ipctask' 'v511 ub pre waitclear'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V511; exit 1; }
echo "V511_BUILD_OK"
cat "$OUT/MD5.txt"
