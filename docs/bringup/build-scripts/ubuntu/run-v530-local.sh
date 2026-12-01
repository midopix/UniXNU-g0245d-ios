#!/bin/bash
# v530 (v501 line): v529 only asked "did the wakeup find a waiter".  v530 answers the
# question that actually decides the branch, in one round:
#
#   After task_clear_return_wait() the init (pid 1 main) thread should be TH_RUN and
#   sitting on a run queue.  If it is, the failure is purely a hand-over problem:
#   thread_setrun() on the same CPU only raises ast_on(AST_PREEMPT), and this core has
#   no timer interrupt, so the AST is never taken; the woken thread waits forever while
#   the bootstrap thread walks on into vm_pageout() and the CPU parks in WFE.
#
# v530 prints the init task's thread state right after the wakeup, then voluntarily
# hands the CPU over (thread_block).  Panel reading:
#
#   v530 t0 st=... -> v530 blk in -> v526 twr enter : hand-over worked, init runs (WIN)
#   v530 t0 st=... -> v530 blk in -> (nothing)      : nothing runnable; thread never TH_RUN
#   v530 t0 st=... -> v530 blk in -> v530 blk out   : block returned at once; runq empty
#
# st bits: 1=TH_WAIT 2=TH_RUN 4=TH_SUSP.  rq=0 means "not on any run queue" (setrun bug
# rather than a preemption problem).  sp=thread suspend count, pri=sched_pri.
#
# NOTE: struct thread is opaque on the bsd side (bsd_init.c sees only the forward
# declaration), so the state dump lives in osfmk/kern/task.c and is called from bsd.
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v530
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0a) osfmk side: thread-state dump helper (idempotent) ==="
"$PY" - "$XW/osfmk/kern/task.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'g0245d_v530_dump' in s:
    print('v530 helper already applied')
else:
    marker = ('void __attribute__((noreturn))\n'
              'task_wait_to_return(void)\n')
    helper = ('/* v530: bsd cannot see struct thread, so report the init task\'s\n'
              ' * main thread state from here, right after the return-wait wakeup. */\n'
              'void\n'
              'g0245d_v530_dump(task_t task)\n'
              '{\n'
              '\textern void boot_progress_stage(const char *);\n'
              '\textern int snprintf(char *, unsigned long, const char *, ...);\n'
              '\tstatic char b[96];\n'
              '\tthread_t th;\n'
              '\tint i = 0;\n'
              '\n'
              '\tqueue_iterate(&task->threads, th, thread_t, task_threads) {\n'
              '\t\tsnprintf(b, sizeof(b), "v530 t%d st=%x rq=%lx pri=%d sp=%d",\n'
              '\t\t    i, th->state, (unsigned long)th->runq,\n'
              '\t\t    (int)th->sched_pri, (int)th->suspend_count);\n'
              '\t\tboot_progress_stage(b);\n'
              '\t\tif (++i >= 2) {\n'
              '\t\t\tbreak;\n'
              '\t\t}\n'
              '\t}\n'
              '\tif (i == 0) {\n'
              '\t\tboot_progress_stage("v530 threads empty");\n'
              '\t}\n'
              '}\n'
              '\n')
    n = s.count(marker)
    if n != 1:
        raise SystemExit('task_wait_to_return anchor !=1: %d' % n)
    s = s.replace(marker, helper + marker, 1)
    p.write_text(s)
    print('v530 helper applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "g0245d_v530_dump" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/kern/task.c" || { echo PATCH_NO_V530_HELPER; exit 1; }

echo "=== 0b) bsd side: dump + voluntary hand-over (idempotent) ==="
"$PY" - "$XW/bsd/kern/bsd_init.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'g0245d_v530_dump' in s:
    print('v530 call site already applied')
else:
    old = ('\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v527 ubt done"); }\n'
           '}\n')
    new = ('\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v527 ubt done"); }\n'
           '\t{ extern void g0245d_v530_dump(task_t);\n'
           '\t  g0245d_v530_dump(get_threadtask(thread)); }\n'
           '\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v530 blk in"); }\n'
           '\tthread_block(THREAD_CONTINUE_NULL);\n'
           '\t{ extern void boot_progress_stage(const char *);\n'
           '\t  boot_progress_stage("v530 blk out"); }\n'
           '}\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('ubt tail anchor !=1: %d' % n)
    s = s.replace(old, new, 1)
    p.write_text(s)
    print('v530 call site applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "g0245d_v530_dump" in open(sys.argv[1]).read() else 1)' \
    "$XW/bsd/kern/bsd_init.c" || { echo PATCH_NO_V530_CALL; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v530 \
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
for t in 'v530 t%d st=%x' 'v530 blk in' 'v530 blk out' 'v529 wake' 'v526 twr enter'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V530; exit 1; }
done
echo "V530_BUILD_OK"
cat "$OUT/MD5.txt"
