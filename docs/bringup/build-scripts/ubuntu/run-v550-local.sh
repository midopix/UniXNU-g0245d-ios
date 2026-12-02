#!/bin/bash
# v550 (XNU line; jumps past the UEFI line's v532-v542 so the two machines stop colliding).
#
# v531 panel:
#   v531 st=4 rq=24 icpu=0 cur=0 pst=6 cpri=95
#   v531 handoff -> (no v526 twr enter, no v531 resumed)
#
#   st=4 (TH_RUN), icpu==cur==0  : init IS queued on this CPU's run queue.
#   rqc=24                       : 24 runnable kernel threads ahead of it, pri 81..95.
#   cpri=95, init pri=31         : the hand-off switched to one of THEM, not to init.
#
# Root of the ordering problem: this kernel uses CONFIG_SCHED_MULTIQ, and
# sched_multiq_choose_thread() *favours the current thread's sched group* (the bootstrap
# thread is in kernel_task's group, together with those 24 threads).  init lives in its
# own freshly created group at pri 31 -> it is behind all of them, every time.
#
# v550:
#   1. boost the init thread to pri 96 (BASEPRI_REALTIME, highest non-RT band; kernel
#      threads default to 95).  After its first block/wake it re-enters the runq in
#      the top band, so the "favour own group" rule no longer buries it.
#   2. forced dispatch: sched_multiq_choose_thread() returns the designated thread
#      first (dequeued exactly the way the normal path dequeues).  One-shot.
#   3. the v531 hand-off (assert_wait + thread_block) is what triggers thread_select
#      -> choose_thread -> forced dispatch.
#
# Panel reading:
#   v550 st=4 pri=96 -> v550 forced -> v531 handoff -> v526 twr enter -> v513 bsdinit enter
#                                                                       : init runs (WIN)
#   v550 forced -> v531 handoff -> nothing                         : dispatch did not land
#
# Caveat: pri 96 is a bring-up device, not a policy.  User threads cap at 63, so once the
# kernel's own threads livelock, userland starves no matter what - the real cure is still
# a timer interrupt.  This round only answers "can init run at all".
set -o pipefail
SELF=$(cd "$(dirname "$0")" && pwd)
DEV=${G0245D_DEV:-$(cd "$SELF/../../../.." && pwd)}
PKG=${G0245D_PKG:-$(cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v531" 2>/dev/null && pwd)}
UX=${G0245D_UX:-/home/myth/g0245d-clean/UniXNU-runtime}
XW=${G0245D_XW:-$UX/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work}
OUT=${G0245D_OUT:-$HOME/g0245d-auto/auto/v550}
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3
[ -d "$XW" ]  || { echo "NO_XW $XW"; exit 1; }
[ -d "$PKG" ] || { echo "NO_PKG $PKG"; exit 1; }

echo "=== 0a) sched_multiq.c: designated-thread forced dispatch (idempotent) ==="
"$PY" - "$XW/osfmk/kern/sched_multiq.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'g0245d_v550_target' in s:
    print('v550 multiq already applied')
else:
    a_old = 'const struct sched_dispatch_table sched_multiq_dispatch = {\n'
    a_new = ('/* v550: bring-up only.  One-shot "run this thread next" request, consumed by\n'
             ' * sched_multiq_choose_thread() under the pset lock, exactly where the normal\n'
             ' * path dequeues, so no new lock discipline is introduced. */\n'
             'thread_t g0245d_v550_target = THREAD_NULL;\n\n'
             'const struct sched_dispatch_table sched_multiq_dispatch = {\n')
    b_old = ('\tboolean_t choose_bound_runq = FALSE;\n'
             '\n'
             '\tif (bound_runq->highq < priority &&\n')
    b_new = ('\tboolean_t choose_bound_runq = FALSE;\n'
             '\n'
             '\t/* v550: forced dispatch of the designated thread (bring-up, one-shot) */\n'
             '\tif (g0245d_v550_target != THREAD_NULL) {\n'
             '\t\tthread_t v550_ft = g0245d_v550_target;\n'
             '\t\tif (v550_ft->runq == processor &&\n'
             '\t\t    (v550_ft->state & (TH_WAIT | TH_SUSP | TH_TERMINATE | TH_TERMINATE2)) == 0) {\n'
             '\t\t\tg0245d_v550_target = THREAD_NULL;\n'
             '\t\t\tif (v550_ft->bound_processor != PROCESSOR_NULL) {\n'
             '\t\t\t\trun_queue_remove(multiq_bound_runq(processor), v550_ft);\n'
             '\t\t\t} else {\n'
             '\t\t\t\tsched_group_remove_thread(multiq_main_entryq(processor),\n'
             '\t\t\t\t    v550_ft->sched_group, v550_ft);\n'
             '\t\t\t}\n'
             '\t\t\treturn v550_ft;\n'
             '\t\t}\n'
             '\t}\n'
             '\n'
             '\tif (bound_runq->highq < priority &&\n')
    for old in (a_old, b_old):
        n = s.count(old)
        if n != 1:
            raise SystemExit('multiq anchor !=1 (%r): %d' % (old[:40], n))
    s = s.replace(a_old, a_new, 1).replace(b_old, b_new, 1)
    p.write_text(s)
    print('v550 multiq applied')
PYEOF
grep -q 'g0245d_v550_target' "$XW/osfmk/kern/sched_multiq.c" || { echo PATCH_NO_V550_MULTIQ; exit 1; }

echo "=== 0b) task.c: boost helper (idempotent) ==="
"$PY" - "$XW/osfmk/kern/task.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'g0245d_v550_boost' in s:
    print('v550 helper already applied')
else:
    marker = ('void __attribute__((noreturn))\n'
              'task_wait_to_return(void)\n')
    helper = ('/* v550: put the init task\'s main thread in the top non-RT band and ask the\n'
              ' * scheduler to run it next.  Bring-up device only (see run-v550-local.sh). */\n'
              'void\n'
              'g0245d_v550_boost(task_t task)\n'
              '{\n'
              '\textern void boot_progress_stage(const char *);\n'
              '\textern int snprintf(char *, unsigned long, const char *, ...);\n'
              '\textern thread_t g0245d_v550_target;\n'
              '\tstatic char b[96];\n'
              '\tthread_t th = THREAD_NULL;\n'
              '\tspl_t s;\n'
              '\n'
              '\tqueue_iterate(&task->threads, th, thread_t, task_threads) {\n'
              '\t\tbreak;\n'
              '\t}\n'
              '\tif (th == THREAD_NULL) {\n'
              '\t\tboot_progress_stage("v550 no thread");\n'
              '\t\treturn;\n'
              '\t}\n'
              '\n'
              '\ts = splsched();\n'
              '\tthread_lock(th);\n'
              '\tth->base_pri = 96;          /* BASEPRI_REALTIME: highest non-RT band */\n'
              '\tth->sched_pri = 96;\n'
              '\tthread_unlock(th);\n'
              '\tsplx(s);\n'
              '\n'
              '\tg0245d_v550_target = th;\n'
              '\n'
              '\tsnprintf(b, sizeof(b), "v550 st=%x pri=%d rq=%d",\n'
              '\t    th->state, th->sched_pri, (th->runq != PROCESSOR_NULL));\n'
              '\tboot_progress_stage(b);\n'
              '\tboot_progress_stage("v550 forced");\n'
              '}\n'
              '\n')
    n = s.count(marker)
    if n != 1:
        raise SystemExit('task_wait_to_return anchor !=1: %d' % n)
    s = s.replace(marker, helper + marker, 1)
    p.write_text(s)
    print('v550 helper applied')
PYEOF
grep -q 'g0245d_v550_boost' "$XW/osfmk/kern/task.c" || { echo PATCH_NO_V550_HELPER; exit 1; }

echo "=== 0c) bsd_init.c: call the boost right before the v531 hand-off (idempotent) ==="
"$PY" - "$XW/bsd/kern/bsd_init.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'g0245d_v550_boost' in s:
    print('v550 call site already applied')
else:
    old = ('\t{ extern void g0245d_v531_dump(task_t);\n'
           '\t  g0245d_v531_dump(get_threadtask(thread)); }\n')
    new = old + ('\t{ extern void g0245d_v550_boost(task_t);\n'
                 '\t  g0245d_v550_boost(get_threadtask(thread)); }\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('v531 dump call anchor !=1: %d' % n)
    s = s.replace(old, new, 1)
    p.write_text(s)
    print('v550 call site applied')
PYEOF
grep -q 'g0245d_v550_boost' "$XW/bsd/kern/bsd_init.c" || { echo PATCH_NO_V550_CALL; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v550 \
G0245D_OUT="$OUT" \
G0245D_UX="$UX" \
G0245D_DEV="$DEV" \
G0245D_SOC=${G0245D_SOC:-/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common} \
bash "$PKG/build_v501_env.sh"
RC=$?
echo "build rc=$RC"
[ "$RC" -eq 0 ] || exit 1

echo "=== 2) gate ==="
K=$UX/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho
for t in 'v550 st=%x pri=%d' 'v550 forced' 'v531 handoff' 'v526 twr enter' 'v513 bsdinit enter' 'load_init_program enter'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V550; exit 1; }
done
echo "V550_BUILD_OK"
cat "$OUT/MD5.txt"
