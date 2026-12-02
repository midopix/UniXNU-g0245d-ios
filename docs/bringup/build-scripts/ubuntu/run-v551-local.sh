#!/bin/bash
# v551 (XNU line): observability fix only - no kernel logic change from v550.
#
# v550 photo (09:07) was a frame frozen BEFORE cloneproc: procs=0 (live nprocs), empty
# stage/ring, idle=6s (activity_at==0).  Cause (BootProgress.c):
#   * after 'started', draw() renders render_snapshot, which only the monitor thread's
#     refresh() updates - and that thread sleeps on assert_wait_timeout(1s) => forever,
#     without a timer interrupt;
#   * boot_progress_stage()/putc() redraw only when the second changes, and the whole
#     boot happens inside second 6, so nothing repainted after cloneproc.
# So we cannot tell whether v550's forced dispatch made init run.  v551 copies the live
# state under the already-held recorder lock before every draw and redraws every stage
# once a process exists (nprocs>0).
#
# Expect the panel to show init's own path: v550 forced -> v531 handoff -> v526 twr enter
# -> v513 bsdinit enter -> ... -> load_init_program enter -> SystemOS mount enter ...
set -o pipefail
SELF=$(cd "$(dirname "$0")" && pwd)
DEV=${G0245D_DEV:-$(cd "$SELF/../../../.." && pwd)}
PKG=${G0245D_PKG:-$( { cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v550" 2>/dev/null || cd "$DEV/../G0245D-xnu-bringup/artifacts/xnu-work-v531"; } && pwd )}
UX=${G0245D_UX:-/home/myth/g0245d-clean/UniXNU-runtime}
XW=${G0245D_XW:-$UX/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work}
OUT=${G0245D_OUT:-$HOME/g0245d-auto/auto/v551}
KIT=$DEV/kits/g0245d/BootProgress.c
[ -d "$XW" ]  || { echo "NO_XW $XW"; exit 1; }
[ -d "$PKG" ] || { echo "NO_PKG $PKG"; exit 1; }
[ -f "$KIT" ] || { echo "NO_KIT $KIT"; exit 1; }

echo "=== 0) gates on sources (fail fast) ==="
N=$(grep -c 'v551' "$KIT" || true);            [ "$N" -ge 3 ] || { echo "NO_V551_KIT ($N)"; exit 1; }
N=$(grep -c 'render_snapshot=state;' "$KIT" || true); [ "$N" -ge 4 ] || { echo "NO_V551_SNAPSHOT ($N)"; exit 1; }
grep -q 'g0245d_v550_target' "$XW/osfmk/kern/sched_multiq.c" || { echo NO_V550_MULTIQ; exit 1; }
grep -q 'g0245d_v550_boost'  "$XW/osfmk/kern/task.c"         || { echo NO_V550_HELPER; exit 1; }
echo "source gates OK"

echo "=== 1) build ==="
START=$(date +%s)
G0245D_VER=v551 \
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
  M=$(strings "$K" | grep -cF "$t" || true)
  echo "  gate [$M] $t"
  [ "$M" -gt 0 ] || { echo GATE_FAILED_V551; exit 1; }
done
# the kit must actually have been recompiled this run
O=$UX/out/g0245d/ios-16.5-20F66/g0245d/tree/build/boot-progress/BootProgress.o
[ -f "$O" ] && [ "$(stat -c %Y "$O")" -ge "$START" ] || { echo "KIT_NOT_REBUILT $O"; exit 1; }
cmp -s "$KIT" "$UX/out/g0245d/ios-16.5-20F66/g0245d/tree/kits/g0245d/BootProgress.c" || { echo KIT_COPY_MISMATCH; exit 1; }
echo "V551_BUILD_OK"
cat "$OUT/MD5.txt"
