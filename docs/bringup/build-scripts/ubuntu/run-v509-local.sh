#!/bin/bash
# 本机 Ubuntu 构建 v509（v501 线）：把 bsd_utaskbootstrap / cloneproc 摊开。
#
# v508 照片（09:18:10）：
#   v508 secure-root skipped -> calling VFS_ROOT -> devfs_kernel_mount
#   -> signit -> calling bsd_utaskbootstrap   ← 停在这里
# 也就是 secure-root 跳过生效，VFS_ROOT/devfs/signit 全过，卡在
# bsd_utaskbootstrap() -> cloneproc()（克隆 PID 1 的任务/线程）。
#
# 本版插 6 个探针把这段切开：
#   bsd_init.c: ub cloneproc / ub find / ub zalloc / ub done
#   kern_fork.c: cp forkproc（forkproc 返回）/ cp thread（fork_create_child 返回）
#
# 判读：停在 cp forkproc 之前 = forkproc 内部（分配）；停在 cp thread 之前 =
# fork_create_child（建 task/thread/pmap）。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v509
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch bsd/net/dlil.c: skip the thread-sync wait (idempotent) ==="
"$PY" - "$XW/bsd/kern/bsd_init.c" "$XW/bsd/kern/kern_fork.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag):
    return ('\t{ extern void boot_progress_stage(const char *);\n'
            '\t  boot_progress_stage("%s"); }\n' % tag)

# --- bsd_init.c : bsd_utaskbootstrap ---
p = Path(sys.argv[1]); s = p.read_text()
STEPS = [
    ('\tthread = cloneproc(TASK_NULL, NULL, kernproc, CLONEPROC_FLAGS_MEMSTAT_INTERNAL);\n',
     'v509 ub cloneproc'),
    ('\tinitproc = proc_find(1);\n', 'v509 ub find'),
    ('\tzalloc_first_proc_made();\n', 'v509 ub zalloc'),
    ('\ttask_clear_return_wait(get_threadtask(thread), TCRW_CLEAR_ALL_WAIT);\n',
     'v509 ub done'),
]
for anchor, tag in STEPS:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('bsd_init anchor missing for %s' % tag)
    s = s.replace(anchor, anchor + probe(tag), 1)
p.write_text(s)

# --- kern_fork.c : cloneproc ---
p = Path(sys.argv[2]); s = p.read_text()
STEPS2 = [
    ('\t\t/* Failed to allocate new process */\n\t\tgoto bad;\n\t}\n',
     'v509 cp forkproc', 'after'),
    ('\tchild_task = get_threadtask(child_thread);\n',
     'v509 cp thread', 'after'),
]
for item in STEPS2:
    anchor, tag = item[0], item[1]
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('kern_fork anchor missing for %s' % tag)
    s = s.replace(anchor, anchor + probe(tag), 1)
p.write_text(s)
print('v509 probes: bsd_init=%d kern_fork=%d' % (
    sum(1 for _, t in STEPS if t in Path(sys.argv[1]).read_text()),
    sum(1 for item in STEPS2 if item[1] in Path(sys.argv[2]).read_text())))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v509 cp thread" in open(sys.argv[1]).read() else 1)' \
    "$XW/bsd/kern/kern_fork.c" || { echo PATCH_NO_V509; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v509 \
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
for t in 'v509 ub cloneproc' 'v509 ub find' 'v509 ub zalloc' 'v509 ub done' 'v509 cp forkproc' 'v509 cp thread'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V509; exit 1; }
echo "V509_BUILD_OK"
cat "$OUT/MD5.txt"
