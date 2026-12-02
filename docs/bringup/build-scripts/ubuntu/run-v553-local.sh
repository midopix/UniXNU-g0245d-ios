#!/bin/bash
# v553 (kernel line): bisect the block between cloneproc() and the return-wait wakeup.
#
# v551 panel (10:45 photo) - the observability fix worked and it showed the big news:
#   stage: pid=1 init v511 cp pinsertchild        <- init (pid 1) IS RUNNING
#   ring:  load_init_program enter / v509 cp forkproc / v510 fc enter / ... / v511 cp pinsertchild
# So v550's forced dispatch + pri96 did let init run: it reached bsdinit_task ->
# load_init_program -> execve -> cloneproc, i.e. the "init never scheduled" blocker is GONE.
#
# Current stop: the LAST stage is cloneproc's "cp pinsertchild".  The next stage on this path
# would be task_clear_return_wait()'s "v529 wake=..." probe (kern_exec.c:4543) - it never
# printed.  procs=2, free4K 7491 (was 7340), idle=0s -> the CPU is busy, not idle.
# So it is stuck (or spinning) somewhere in the ~560 lines between
#   kern_fork.c cloneproc: child_proc->p_stat = SRUN;
# and
#   kern_exec.c:4543 task_clear_return_wait(..., TCRW_CLEAR_INITIAL_WAIT);
#
# v553 brackets that range with 6 probes (ring holds 10, all visible at once):
#   v553 cp srrun    after p_stat = SRUN in cloneproc (i.e. cloneproc finished)
#   v553 ex a        after the FIRST cloneproc call site (execve path, kern_exec.c:3977)
#   v553 ex b        after the SECOND one (spawn path, kern_exec.c:5148) - disambiguates the path
#   v553 ex tr pre   before proc_transend(p,0)
#   v553 ex sig post after proc_signalend(p,0)
#   v553 ex clr pre  immediately before task_clear_return_wait(INITIAL_WAIT)
#
# Reading: the last line printed = the code just after it blocked/spun.
set -o pipefail
SELF=$(cd "$(dirname "$0")" && pwd)
DEV=${G0245D_DEV:-$(cd "$SELF/../../../.." && pwd)}
PKG=${G0245D_PKG:-$( { cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v553" 2>/dev/null || cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v550"; } && pwd )}
UX=${G0245D_UX:-/home/myth/g0245d-clean/UniXNU-runtime}
XW=${G0245D_XW:-$UX/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work}
OUT=${G0245D_OUT:-$HOME/g0245d-auto/auto/v553}
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3
[ -d "$XW" ]  || { echo "NO_XW $XW"; exit 1; }
[ -d "$PKG" ] || { echo "NO_PKG $PKG"; exit 1; }

echo "=== 0a) kern_fork.c: cloneproc tail (idempotent) ==="
"$PY" - "$XW/bsd/kern/kern_fork.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()
if 'v553 cp srrun' in s:
    print('already applied')
else:
    old = '\tchild_proc->p_stat = SRUN;\n'
    new = ('\tchild_proc->p_stat = SRUN;\n'
           '\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v553 cp srrun"); }\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('p_stat anchor !=1: %d' % n)
    p.write_text(s.replace(old, new, 1)); print('applied')
PYEOF
grep -q 'v553 cp srrun' "$XW/bsd/kern/kern_fork.c" || { echo PATCH_NO_V553_FORK; exit 1; }

echo "=== 0b) kern_exec.c: five brackets (idempotent) ==="
"$PY" - "$XW/bsd/kern/kern_exec.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()
if 'v553 ex clr pre' in s:
    print('already applied')
else:
    def probe(tag):
        return ('\t{ extern void boot_progress_stage(const char *);\n'
                '\t  boot_progress_stage("%s"); }\n' % tag)

    # 1/2: after both cloneproc() call sites, tagged a (execve) and b (spawn)
    call = '\t\timgp->ip_new_thread = cloneproc(old_task, NULL, p, CLONEPROC_FLAGS_FOR_EXEC);\n'
    if s.count(call) != 2:
        raise SystemExit('cloneproc call anchor !=2: %d' % s.count(call))
    s = s.replace(call, call + probe('v553 ex a'), 1)
    s = s.replace(call, call + probe('v553 ex b'), 1)

    # 3: before proc_transend
    old = '\tif (proc_transit_set) {\n\t\tproc_transend(p, 0);\n\t}\n'
    if s.count(old) != 1:
        raise SystemExit('proc_transend anchor !=1: %d' % s.count(old))
    s = s.replace(old, probe('v553 ex tr pre') + old, 1)

    # 4: after proc_signalend
    old = '\tif (proc_signal_set) {\n\t\tproc_signalend(p, 0);\n\t}\n'
    if s.count(old) != 1:
        raise SystemExit('proc_signalend anchor !=1: %d' % s.count(old))
    s = s.replace(old, old + probe('v553 ex sig post'), 1)

    # 5: right before the initial-wait clear
    old = ('\t/* Clear the initial wait on the thread before handling spawn policy */\n'
           '\tif (imgp && imgp->ip_new_thread) {\n'
           '\t\ttask_clear_return_wait(get_threadtask(imgp->ip_new_thread), TCRW_CLEAR_INITIAL_WAIT);\n'
           '\t}\n')
    if s.count(old) != 1:
        raise SystemExit('initial-clear anchor !=1: %d' % s.count(old))
    s = s.replace(old, probe('v553 ex clr pre') + old, 1)
    p.write_text(s); print('applied')
PYEOF
for t in 'v553 ex a' 'v553 ex b' 'v553 ex tr pre' 'v553 ex sig post' 'v553 ex clr pre'; do
  grep -qF "$t" "$XW/bsd/kern/kern_exec.c" || { echo "PATCH_NO [$t]"; exit 1; }
done
echo "patches OK"

echo "=== 1) build ==="
START=$(date +%s)
G0245D_VER=v553 G0245D_OUT="$OUT" G0245D_UX="$UX" G0245D_DEV="$DEV" \
G0245D_SOC=${G0245D_SOC:-/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common} \
  bash "$PKG/build_v501_env.sh"
RC=$?
echo "build rc=$RC"
[ "$RC" -eq 0 ] || exit 1

echo "=== 2) gate ==="
K=$UX/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho
for t in 'v553 cp srrun' 'v553 ex a' 'v553 ex b' 'v553 ex tr pre' 'v553 ex sig post' 'v553 ex clr pre' \
         'load_init_program enter' 'v526 twr enter'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V553; exit 1; }
done
cat > "$OUT/build-host.txt" <<EOF
version=v553
host=$(hostname)
built_at=$(date '+%F %T %z')
build_seconds=$(( $(date +%s) - START ))
based_on=v550 snapshot + v553 probes (kern_fork.c / kern_exec.c)
commit=$(git -C "$DEV" rev-parse --short HEAD 2>/dev/null)
note=kernel line; not armed. To flash: echo v553 > \$HOME/g0245d-auto/auto/ARMED
EOF
echo "V553_BUILD_OK"
cat "$OUT/MD5.txt"
