#!/bin/bash
# v526 (v501 line): v525 showed neither "v525 astuser" nor "v525 bsdast", and the stage
# ring stays on pageout's "pgloop preblock".  So the init thread (pid 1) never reaches
# the return-to-user path.  It is created by main_thread_create_waiting() with
# continuation task_wait_to_return() and parked on the task return-wait event; bsd_utaskbootstrap()
# then calls task_clear_return_wait(..., TCRW_CLEAR_ALL_WAIT).
# v526 instruments that exact handshake:
#   v526 twr enter   - init thread started running task_wait_to_return()
#   v526 twr wait    - it had TRW_LRETURNWAIT set and is about to block
#   v526 twr cleared - TRW_LRETURNWAIT already clear, straight to thread_bootstrap_return()
#   v526 twr boot    - about to call thread_bootstrap_return()
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v526
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) instrument task_wait_to_return handshake (idempotent) ==="
"$PY" - "$XW/osfmk/kern/task.c" <<'PYEOF'
import sys
from pathlib import Path

def probe(tag, indent='\t'):
    return (indent + '{ extern void boot_progress_stage(const char *);\n'
            + indent + '  boot_progress_stage("%s"); }\n' % tag)

p = Path(sys.argv[1]); s = p.read_text()
if 'v526 twr enter' in s:
    print('v526 already applied')
else:
    # entry
    old = ('void __attribute__((noreturn))\n'
           'task_wait_to_return(void)\n'
           '{\n'
           '\ttask_t task = current_task();\n')
    new = ('void __attribute__((noreturn))\n'
           'task_wait_to_return(void)\n'
           '{\n'
           + probe('v526 twr enter')
           + '\ttask_t task = current_task();\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('twr entry anchor !=1: %d' % n)
    s = s.replace(old, new, 1)

    # wait branch
    old = ('\tif (task->t_returnwaitflags & TRW_LRETURNWAIT) {\n'
           '\t\tstruct turnstile *turnstile = turnstile_prepare_hash((uintptr_t) task_get_return_wait_event(task),\n'
           '\t\t    TURNSTILE_ULOCK);\n')
    new = ('\tif (task->t_returnwaitflags & TRW_LRETURNWAIT) {\n'
           + probe('v526 twr wait', '\t\t')
           + '\t\tstruct turnstile *turnstile = turnstile_prepare_hash((uintptr_t) task_get_return_wait_event(task),\n'
           '\t\t    TURNSTILE_ULOCK);\n')
    n = s.count(old)
    if n != 1:
        raise SystemExit('twr wait anchor !=1: %d' % n)
    s = s.replace(old, new, 1)

    # cleared / boot
    old = '\tthread_bootstrap_return();\n}'
    new = (probe('v526 twr boot') + '\tthread_bootstrap_return();\n}')
    n = s.count(old)
    if n != 1:
        raise SystemExit('twr boot anchor !=1: %d' % n)
    s = s.replace(old, new, 1)
    p.write_text(s)
    print('v526 applied')
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v526 twr enter" in open(sys.argv[1]).read() else 1)' \
    "$XW/osfmk/kern/task.c" || { echo PATCH_NO_V526; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v526 \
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
for t in 'v526 twr enter' 'v526 twr wait' 'v526 twr boot'; do
  N=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$N] $t"
  [ "$N" -gt 0 ] || { echo GATE_FAILED_V526; exit 1; }
done
echo "V526_BUILD_OK"
cat "$OUT/MD5.txt"
