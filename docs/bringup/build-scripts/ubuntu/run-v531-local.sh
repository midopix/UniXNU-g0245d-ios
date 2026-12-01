#!/bin/bash
# v531 (v501 line): v530's panel settled the question.
#   v529 wake=0 fl=3/3   -> the wakeup DID find a waiter (THREAD_AWAKENED)
#   v530 t0 st=4 rq=...  -> state 4 == TH_RUN (TH_RUN is 0x04), runq non-zero
#                           i.e. the init thread is runnable and already queued
#   v530 blk in -> out   -> thread_block() returned at once, no switch
#
# Why blk in/out was a no-op: thread_block() does NOT park you; you must assert_wait()
# first.  Without it thread_select() sees `still_running` (state == TH_RUN) and, when
# no queued thread outranks you (init pri=31 vs bootstrap kernel thread), returns the
# current thread - no context switch at all.
#
# So v531 does two things, in one round:
#   1. probe: v531 st= rqc= icpu= cur= pst= cpri=
#        rqc  = run-queue count of THIS processor (is the local runq really empty?)
#        icpu = which cpu_id the init thread's runq belongs to (-1 = not queued)
#      rqc>=1 && icpu==cur  -> local wakeup, hand-off is purely a preemption problem
#      rqc==0 || icpu!=cur  -> the thread was parked on another processor's runq
#   2. hand-over: assert_wait() then thread_block(), which makes the switch mandatory
#      (still_running false -> thread_select must pick another thread).
#
# Panel reading:
#   v531 st=.. -> v531 handoff -> v526 twr enter -> v513 bsdinit enter  : WIN, init runs
#   v531 handoff only, no v526                                         : nothing runnable
#   v531 handoff -> v531 resumed                                       : block returned at once
#
# Downstream is already instrumented (v513 bsdinit enter / lip call / load_init_program
# enter / SystemOS mount enter ...), so one photo shows exactly how far init gets.
#
# KNOWN COST: this parks the bootstrap thread, so vm_pageout() never runs this round.
# Accepted: the round's goal is "can init run at all".
set -o pipefail
# Paths: overridable by env, so a fresh clone on another machine works unchanged.
SELF=$(cd "$(dirname "$0")" && pwd)
DEV=${G0245D_DEV:-$(cd "$SELF/../../../.." && pwd)}
PKG=${G0245D_PKG:-$(cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v531" 2>/dev/null && pwd)}
UX=${G0245D_UX:-/home/myth/g0245d-clean/UniXNU-runtime}
XW=${G0245D_XW:-$UX/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work}
OUT=${G0245D_OUT:-$HOME/g0245d-auto/auto/v531}
[ -d "$XW" ]  || { echo "NO_XW $XW"; exit 1; }
[ -d "$PKG" ] || { echo "NO_PKG $PKG"; exit 1; }
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0a) osfmk side: v531 state dump helper (idempotent) ==="
"$PY" - "$XW/osfmk/kern/task.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'g0245d_v531_dump' in s:
    print('v531 helper already applied')
else:
    marker = ('void __attribute__((noreturn))\n'
              'task_wait_to_return(void)\n')
    helper = ('/* v531: state of the init task\'s main thread *and* of this processor\'s\n'
              ' * run queue, so one panel line tells whether the wakeup landed locally. */\n'
              'void\n'
              'g0245d_v531_dump(task_t task)\n'
              '{\n'
              '\textern void boot_progress_stage(const char *);\n'
              '\textern int snprintf(char *, unsigned long, const char *, ...);\n'
              '\tstatic char b[96];\n'
              '\tthread_t th = THREAD_NULL;\n'
              '\tprocessor_t p = current_processor();\n'
              '\tint st = -1, icpu = -1, rqc = -1;\n'
              '\n'
              '\tqueue_iterate(&task->threads, th, thread_t, task_threads) {\n'
              '\t\tbreak;\n'
              '\t}\n'
              '\tif (th != THREAD_NULL) {\n'
              '\t\tst = th->state;\n'
              '\t\tif (th->runq != PROCESSOR_NULL) {\n'
              '\t\t\ticpu = th->runq->cpu_id;\n'
              '\t\t}\n'
              '\t}\n'
              '\tif (p != PROCESSOR_NULL) {\n'
              '\t\trqc = SCHED(processor_runq_count)(p);\n'
              '\t}\n'
              '\tsnprintf(b, sizeof(b), "v531 st=%x rqc=%d icpu=%d cur=%d pst=%d cpri=%d",\n'
              '\t    st, rqc, icpu, (p != PROCESSOR_NULL) ? p->cpu_id : -1,\n'
              '\t    (p != PROCESSOR_NULL) ? p->state : -1, current_thread()->sched_pri);\n'
              '\tboot_progress_stage(b);\n'
              '}\n'
              '\n')
    n = s.count(marker)
    if n != 1:
        raise SystemExit('task_wait_to_return anchor !=1: %d' % n)
    s = s.replace(marker, helper + marker, 1)
    p.write_text(s)
    print('v531 helper applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "g0245d_v531_dump" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/kern/task.c" || { echo PATCH_NO_V531_HELPER; exit 1; }

echo "=== 0b) bsd side: dump + mandatory hand-over (replaces v530's no-op block) ==="
"$PY" - "$XW/bsd/kern/bsd_init.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'v531 handoff' in s:
    print('v531 call site already applied')
else:
    old = ('\t{ extern void g0245d_v530_dump(task_t);\n'
           '\t  g0245d_v530_dump(get_threadtask(thread)); }\n'
           '\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v530 blk in"); }\n'
           '\tthread_block(THREAD_CONTINUE_NULL);\n'
           '\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v530 blk out"); }\n'
           '}\n')
    new = ('\t{ extern void g0245d_v531_dump(task_t);\n'
           '\t  g0245d_v531_dump(get_threadtask(thread)); }\n'
           '\t/* v531: assert_wait first, otherwise thread_block() just returns */\n'
           '\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v531 handoff"); }\n'
           '\t{ static int v531_handoff_event;\n'
           '\t  assert_wait((event_t)&v531_handoff_event, THREAD_UNINT);\n'
           '\t  thread_block(THREAD_CONTINUE_NULL); }\n'
           '\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v531 resumed"); }\n'
           '}\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('v530 block anchor !=1: %d' % n)
    s = s.replace(old, new, 1)
    p.write_text(s)
    print('v531 call site applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v531 handoff" in open(sys.argv[1]).read() else 1)' \
    "$XW/bsd/kern/bsd_init.c" || { echo PATCH_NO_V531_CALL; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v531 \
G0245D_OUT="$OUT" \
G0245D_UX="$UX" \
G0245D_DEV="$DEV" \
G0245D_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common \
bash "$PKG/build_v501_env.sh"
RC=$?
echo "build rc=$RC"
[ "$RC" -eq 0 ] || exit 1

echo "=== 2) gate ==="
K=$UX/out/g0245d/ios-16.5-20F66/g0245d/kernel/kernel.macho
for t in 'v531 st=%x rqc=%d' 'v531 handoff' 'v531 resumed' 'v526 twr enter' 'v513 bsdinit enter' 'load_init_program enter'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V531; exit 1; }
done
echo "V531_BUILD_OK"
cat "$OUT/MD5.txt"
