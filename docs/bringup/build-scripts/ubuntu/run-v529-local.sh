#!/bin/bash
# v529 (v501 line): v528's panel finally showed the handshake tail in order:
#   ... cp pinsearchild -> v527 clearwait -> v527 ubt done -> bsd_init: calling
#   mountroot_post_hook -> bsd_init: done -> v524 ast loop
# So bsd_utaskbootstrap() completed and task_clear_return_wait() ran, yet
# "v526 twr enter" never appears: the init thread is never scheduled.
# v529 asks the decisive question: did the wakeup actually find a waiter?
# thread_wakeup() discards the wait_result, so we call thread_wakeup_prim() directly
# and report it (THREAD_AWAKENED=0 means a waiter was woken, THREAD_NOT_WAITING=10
# means nobody was parked there), plus the task's returnwait flags before/after.
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v529
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) report return-wait wakeup result (idempotent) ==="
"$PY" - "$XW/osfmk/kern/task.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1]); s = p.read_text()
if 'v529 wake' in s:
    print('v529 already applied')
else:
    old = ('void\n'
           'task_clear_return_wait(task_t task, uint32_t flags)\n'
           '{\n'
           '\tif (flags & TCRW_CLEAR_INITIAL_WAIT) {\n'
           '\t\tthread_wakeup(task_get_return_wait_event(task));\n'
           '\t}\n')
    new = ('void\n'
           'task_clear_return_wait(task_t task, uint32_t flags)\n'
           '{\n'
           '\tif (flags & TCRW_CLEAR_INITIAL_WAIT) {\n'
           '\t\t{ extern void boot_progress_stage(const char *);\n'
           '\t\t  extern int snprintf(char *, unsigned long, const char *, ...);\n'
           '\t\t  extern kern_return_t thread_wakeup_prim(event_t, boolean_t, wait_result_t);\n'
           '\t\t  static char v529_buf[64];\n'
           '\t\t  unsigned v529_fl = task->t_returnwaitflags;\n'
           '\t\t  kern_return_t v529_wr = thread_wakeup_prim(task_get_return_wait_event(task),\n'
           '\t\t      FALSE, THREAD_AWAKENED);\n'
           '\t\t  snprintf(v529_buf, sizeof(v529_buf), "v529 wake=%d fl=%x/%x",\n'
           '\t\t      (int)v529_wr, v529_fl, task->t_returnwaitflags);\n'
           '\t\t  boot_progress_stage(v529_buf); }\n'
           '\t}\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('clear_return_wait anchor !=1: %d' % n)
    s = s.replace(old, new, 1)
    p.write_text(s)
    print('v529 applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v529 wake" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/kern/task.c" || { echo PATCH_NO_V529; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v529 \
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
for t in 'v529 wake' 'v526 twr enter' 'v527 ubt done'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V529; exit 1; }
done
echo "V529_BUILD_OK"
cat "$OUT/MD5.txt"
