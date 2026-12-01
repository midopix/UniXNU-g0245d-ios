#!/bin/bash
# 本机 Ubuntu 构建 v505（v501 线）：跳过 dlil_init 末尾"等线程被调度一次"的 msleep。
#
# v504 照片（08:54:59）——这一步是突破性的：
#   历史：mbi pop in -> mbi pop ok -> mbi done -> knote_init -> eventhandler_init
#         -> aio_init -> pshm_cache_init -> psem_cache_init -> mwk_wq_init -> dlil_init
#   也就是 mbinit **已经通关**（v504 跳过 IOMapperIOVMAlloc 生效），
#   一路走到 dlil_init()。
#
# dlil_init 末尾（bsd/net/dlil.c ~2705）：
#   lck_mtx_lock(&dlil_thread_sync_lock);
#   while (dlil_pending_thread_cnt != 0) {
#       msleep(&dlil_pending_thread_cnt, &dlil_thread_sync_lock, PZERO-1, __func__, NULL);
#   }
#   lck_mtx_unlock(...);
# 这是"等刚创建的两个内核线程至少被调度一次"。msleep 的超时参数是 NULL（无限等），
# 而当前既没有可用中断、线程也没被调度 ⇒ 永久睡死。
#
# 这段等待只是保险，不是功能依赖。本版直接跳过，并留两行探针。
#
# v488 那条线当年能过这段（因为它走到了 exec），说明差别在调度/中断状态，
# 不在功能 —— 所以跳过是安全的。
set -o pipefail
XW=/home/myth/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work
PKG=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/G0245D-xnu-bringup/artifacts/xnu-work-v501
OUT=/home/myth/g0245d-auto/auto/v505
PY=/home/myth/.workbuddy/binaries/python/envs/default/bin/python3

echo "=== 0) patch bsd/net/dlil.c: skip the thread-sync wait (idempotent) ==="
"$PY" - "$XW/bsd/net/dlil.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

if 'g0245d v505' not in s:
    WAIT_OLD = '''	lck_mtx_lock(&dlil_thread_sync_lock);
	while (dlil_pending_thread_cnt != 0) {
		DLIL_PRINTF("%s: Waiting for all the create dlil kernel "
		    "threads to get scheduled at least once.\\n", __func__);
		(void) msleep(&dlil_pending_thread_cnt, &dlil_thread_sync_lock,
		    (PZERO - 1), __func__, NULL);
		LCK_MTX_ASSERT(&dlil_thread_sync_lock, LCK_ASSERT_OWNED);
	}
	lck_mtx_unlock(&dlil_thread_sync_lock);
'''
    WAIT_NEW = '''	/* g0245d v505: this wait is advisory only ("let the two dlil kernel
	 * threads run at least once").  msleep() is called with a NULL timeout,
	 * i.e. it waits forever; with no working interrupts and those threads
	 * not scheduled, the boot wedges here.  Skip it and keep going. */
	boot_progress_stage("v505 dlil wait skipped");
'''
    if WAIT_OLD not in s:
        raise SystemExit('dlil thread-sync wait block not found')
    s = s.replace(WAIT_OLD, WAIT_NEW, 1)

    ENTRY = 'dlil_init(void)\n{\n\tthread_t thread = THREAD_NULL;\n'
    if ENTRY not in s:
        raise SystemExit('dlil_init entry anchor missing')
    s = s.replace(ENTRY, ENTRY + '\tboot_progress_stage("v505 dlil in");\n', 1)
    p.write_text(s)

# The extern has to live at file scope.  The definition is "void\ndlil_init(void)";
# splicing in front of "dlil_init(void)" would put a declaration between the return
# type and the name (same bug class as v483 / v502) -- anchor on the whole prefix.
if 'extern void boot_progress_stage' not in s:
    head = 'void\ndlil_init(void)\n{'
    if head not in s:
        raise SystemExit('dlil_init definition prefix missing')
    s = s.replace(head,
                  'extern void boot_progress_stage(const char *text);\n\n'
                  'void\ndlil_init(void)\n{', 1)
    p.write_text(s)
print('v505 patch: %s' % ('applied' if 'g0245d v505' in s else 'MISSING'))
PYEOF
"$PY" -c 'import sys; sys.exit(0 if "v505 dlil wait skipped" in open(sys.argv[1]).read() else 1)' \
    "$XW/bsd/net/dlil.c" || { echo PATCH_NO_V505; exit 1; }

echo "=== 1) build ==="
G0245D_VER=v505 \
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
for t in 'v505 dlil in' 'v505 dlil wait skipped' 'v504 iovm skip'; do
    N=$(strings "$K" | grep -cF "$t" || true)
    echo "  gate [$N] $t"
    [ "$N" -gt 0 ] || fail=1
done
[ "$fail" -eq 0 ] || { echo GATE_FAILED_V505; exit 1; }
echo "V505_BUILD_OK"
cat "$OUT/MD5.txt"
