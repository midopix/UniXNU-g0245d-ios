#!/bin/bash
# 本机 Ubuntu 构建 v483：把 IOFindBSDRoot 内部摊开成 11 个可见步骤。
#
# v482 的照片给出两条硬事实：
#   1) 面板 stage 停在 "v482 ir in"（历史 6 行全是 7s），说明卡点在
#      IOFindBSDRoot() 内部，而不是 setconf() 之前。
#   2) 面板最后一次刷新是 time=10s idle=3s —— 也就是 7s 进入 +3s 之后整机
#      才停摆。函数开头恰好有一个 3 秒的 waitForMatchingService(gIOBSD)，所以
#      "3 秒整"不是巧合，需要逐个步骤确认到底停在哪一步。
#
# 本版改动：
#   * BootProgressCore.h  BP_HISTORY 6 -> 10（原来 6 行历史只够 6 个探针）
#   * BootProgressCore.h  bp_copy 去掉尾随 \n（面板上那个 "?" 就是换行被当
#     不可打印字符画出来的，读数时容易误以为文本被截断）
#   * BootProgress.c      行 12-15 的 PC 采样在 BP_HISTORY>6 时不清屏（原来
#     永远读 0/0，占着 4 行没信息量），让历史区占满 6-15 行
#   * IOKitBSDInit.cpp    在 IOFindBSDRoot 里插 11 个 boot_progress_stage
#     探针（g0245d_trace 走的是直绘 console，v480 quiet 之后我们已经看不到
#     它了；boot_progress_stage 才是面板渲染的那一路）
#
# gate 串 "fbr11 exit"。
set -o pipefail
export V365_BASE=/home/myth
export V365_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios
export V365_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common
export V429_OUT=/home/myth/g0245d-auto/auto/v483
export UNIXNU_TOOLCHAIN=/home/myth/WorkBuddy/2026-11-18-16-21-42/G0245D/workspace/tmp/unixnu-toolchain
export PATH="$UNIXNU_TOOLCHAIN/CommandLineTools/usr/bin:$UNIXNU_TOOLCHAIN/bin:/home/myth/.workbuddy/binaries/gitlocal/bin:/home/myth/.workbuddy/binaries/python/envs/default/bin:$PATH"
export BISON_PKGDATADIR=/home/myth/.workbuddy/binaries/gitlocal/root/usr/share/bison
export M4=/home/myth/.workbuddy/binaries/gitlocal/root/usr/bin/m4
export XNU_BOOT_PROGRESS=1
UX=/home/myth/WorkBuddy/2026-11-18-16-21-42/G0245D/src/unixnu-g0245d/unixnu-src
O=$UX/out/g0245d/ios-16.5-20F66/g0245d
OBJ=$O/tree/build/xnu/ios-obj/DEVELOPMENT_ARM64_BCM2837
mkdir -p "$V429_OUT"; cd "$UX" || exit 1
UK=$OBJ/mach.development.bcm2837.unstripped
K=$O/kernel/kernel.macho
P=$O/payload/payload.img
MC=/home/myth/.workbuddy/binaries/gitlocal/bin/mcopy

echo "=== 0a) install v483 sources into the active xnu tree ==="
SCRIPTS=$V365_DEV/docs/bringup/build-scripts/ubuntu
cp -f "$SCRIPTS/arm_init.c.v482-stagehook" "$O/tree/.cache/xnu-work/osfmk/arm/arm_init.c" || exit 1
cp -f "$SCRIPTS/arm_vm_init.c.v482-orig" "$O/tree/.cache/xnu-work/osfmk/arm64/arm_vm_init.c" || exit 1
# The runtime tree has its own copy of the kit (not a symlink to DEV).
cp -f "$V365_DEV/kits/g0245d/BootProgress.c" "$O/tree/kits/g0245d/BootProgress.c" || exit 1
cp -f "$V365_DEV/kits/g0245d/BootProgressCore.h" "$O/tree/kits/g0245d/BootProgressCore.h" || exit 1
cp -f "$V365_DEV/kits/g0245d/BootProgressDisplay.h" "$O/tree/kits/g0245d/BootProgressDisplay.h" || exit 1

echo "=== 0a2) patch bsd_init.c: IOFindBSDRoot probes via bsd_init_kprintf (idempotent) ==="
python3 - "$O/tree/.cache/xnu-work/bsd/kern/bsd_init.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

# 先清掉 v481 那两条 printf 探针（它们永远画不到面板上）
s = s.replace('\tprintf("v481 ir in dev=%s\\n", rootdevice);\n', '')
s = s.replace('\tprintf("v481 ir out err=%d rootdev=0x%x dev=%s\\n", err, (unsigned)rootdev, rootdevice);\n', '')

needle = "\terr = IOFindBSDRoot(rootdevice, sizeof(rootdevice), &rootdev, &flags);\n"
if needle not in s:
    raise SystemExit('IOFindBSDRoot call site not found in bsd_init.c')

if 'v482 ir in' not in s:
    rep = ('\tbsd_init_kprintf("v482 ir in\\n");\n'
           + needle +
           '\tif (err) { bsd_init_kprintf("v482 ir out ERR\\n"); }\n'
           '\telse { bsd_init_kprintf("v482 ir out OK\\n"); }\n')
    s = s.replace(needle, rep, 1)
    p.write_text(s)
    print('patched setconf(): v482 ir in / out ERR / out OK (bsd_init_kprintf)')
else:
    p.write_text(s)
    print('bsd_init.c already patched for v482')
PYEOF

echo "=== 0a3) patch IOKitBSDInit.cpp: 11 step probes inside IOFindBSDRoot (idempotent) ==="
python3 - "$O/tree/.cache/xnu-work/iokit/bsddev/IOKitBSDInit.cpp" <<'PYEOF'
import re
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

DECL = ('/* g0245d v483: the panel renders boot_progress_stage() rows; g0245d_trace()\n'
        ' * draws straight onto the text console, which v480-quiet no longer shows. */\n'
        'extern "C" void boot_progress_stage(const char *text);\n\n')

# The return type sits on its own line above the function name, so the
# declaration has to go above the whole "kern_return_t" line.  Splice it in
# front of "IOFindBSDRoot(" alone and the compiler sees
# "kern_return_t extern \"C\" void ...", which is exactly the v483 build error.
FUNC_ANCHOR = 'kern_return_t\n\nIOFindBSDRoot( char * rootName, unsigned int rootNameSize,\n'
# normalise whatever an earlier (buggy) run left behind: drop any v483 block,
# then collapse the newlines the removal leaves in front of the definition.
s = re.sub(r'/\* g0245d v483:.*?\*/\n+extern "C" void boot_progress_stage\(const char \*text\);\n+',
           '', s, flags=re.S)
s = re.sub(r'kern_return_t\n+IOFindBSDRoot\(', 'kern_return_t\n\nIOFindBSDRoot(', s)
if FUNC_ANCHOR not in s:
    raise SystemExit('IOFindBSDRoot definition anchor not found')
s = s.replace(FUNC_ANCHOR, DECL + FUNC_ANCHOR, 1)
print('boot_progress_stage declaration placed above IOFindBSDRoot')

def probe(tag):
    return '\tboot_progress_stage("%s");\n' % tag

# (anchor, tag, position) -- position 'before' inserts the probe ahead of the anchor.
STEPS = [
    ('\tmatching = IOService::serviceMatching(gIOResourcesKey);\n', 'fbr1 svc', 'before'),
    ('\tif ((service = IOService::waitForMatchingService(matching, 3ULL * kSecondScale))) {\n', 'fbr2 iobsd wait', 'before'),
    ('\t{ extern void g0245d_trace(const char *);\n\t  g0245d_trace("v291 wait done"); }\n', 'fbr3 waited', 'after'),
    ('\trdBootVar = str.data() + kMaxPathBuf;\n', 'fbr4 str ok', 'after'),
    ('\tif (!didRam) {\n\t\tdidRam = 1;\n', 'fbr5 chosen', 'before'),
    ('\t\t\tg0245d_raw = (vm_offset_t)(uintptr_t)\n', 'fbr6 pool', 'before'),
    ('\t\t\t{ extern void g0245d_trace(const char *);\n\t\t\t  g0245d_trace("v292 perm pool"); }\n', 'fbr7 pool ok', 'after'),
    ('\t\t\t\t{ extern void g0245d_tracev(const char *, unsigned long long);\n\t\t\t\t  g0245d_tracev("v376 root bytes",\n', 'fbr8 copy', 'before'),
    ('\t\t\t\t\tdev_t g0245d_dev = mdevadd(-1,\n', 'fbr9 mdev', 'before'),
    ('\t\t\t\tstrlcpy(rdBootVar, "md0", kMaxBootVar);\n', 'fbr10 md0', 'after'),
    ('iofrootx:\n\n\tIOService::setRootMedia(service);\n', 'fbr11 exit', 'after'),
]

added = 0
for anchor, tag, pos in STEPS:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('anchor missing for probe %r' % tag)
    s = s.replace(anchor, (probe(tag) + anchor) if pos == 'before' else (anchor + probe(tag)), 1)
    added += 1
p.write_text(s)
print('IOFindBSDRoot step probes added: %d (total present: %d)' % (added, sum(1 for _, t, _ in STEPS if t in s)))
PYEOF
[ -f "$O/tree/.cache/xnu-work/iokit/bsddev/IOKitBSDInit.cpp" ] || { echo PATCH_NO_FILE; exit 1; }

echo "=== 0b) enable boot-diag-fb in board.toml (build-time only) ==="
python3 - <<'PY'
from pathlib import Path
import os
p = Path(os.environ['V365_DEV']) / 'board.toml'
s = p.read_text()
if 'boot-diag-fb' not in s:
    needle = '"boot-progress=2"]'
    if needle not in s:
        raise SystemExit('board.toml kernel_args pattern not found')
    s = s.replace(needle, '"boot-progress=2", "boot-diag-fb=1"]', 1)
    p.write_text(s)
print('kernel_args:', [l for l in s.splitlines() if 'kernel_args' in l][0].strip())
PY

echo "=== 0c) force recompile touched .o, KEEP OBJ tree ==="
# NEVER rm -rf OBJ: unixnu skips the component/boot-progress prepare steps when
# OBJ is absent, which silently drops XNU_BOOT_PROGRESS=1 and all component flags.
for n in arm_init arm_vm_init startup bsd_init kern_exec kern_exit video_console pmap sleh corecrypto_sha2 IOKitBSDInit; do
  find "$OBJ" -name "$n.o" -type f -print -delete 2>/dev/null
done
# Kit source and display header changed: force a fresh archive too.
rm -f "$O/tree/build/boot-progress/BootProgress.o" "$O/tree/build/boot-progress/libBootProgress.a"
rm -f "$UK" "$OBJ/.boot-progress-mode"

echo "=== 1) build kernel ==="
./unixnu build kernel -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" >"$V429_OUT/kernel-build.log" 2>&1
RC=$?
echo "build kernel rc=$RC"
if [ ! -f "$UK" ]; then echo NO_KERNEL; tail -80 "$V429_OUT/kernel-build.log"; exit 1; fi
grep -n -iE 'error:|undefined|failed' "$V429_OUT/kernel-build.log" | tail -20

echo "=== 2) prelink ==="
./unixnu prelink --skip-prelink -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" --unique-chip-id 0x47403234 >"$V429_OUT/prelink.log" 2>&1 || { echo PRELINK_FAILED; tail -20 "$V429_OUT/prelink.log"; exit 1; }

echo "=== 3) HARD GATES ==="
N=$(strings "$K" | grep -cF 'DASH-v10 stage hook probes' || true)
echo "  gate A v482 handoff string count = $N"
[ "$N" -ge 1 ] || { echo GATE_FAIL_NO_V482_GATE; exit 1; }
N=$(strings "$K" | grep -cF 'boot-diag-fb' || true)
echo "  gate A2 boot-diag-fb string count = $N"
[ "$N" -ge 1 ] || { echo GATE_FAIL_NO_DIAG_ARG; exit 1; }
NM="$UNIXNU_TOOLCHAIN/CommandLineTools/usr/bin/nm"
for sym in _boot_progress_bound _boot_progress_bind_identity _boot_progress_bind_identity_ex _boot_progress_bind_result _boot_progress_stage; do
  M=$("$NM" -g "$UK" 2>/dev/null | grep -cF "$sym" || true)
  echo "  gate A3 $sym symbol count = $M"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_NO_KIT_SYMBOL; exit 1; }
done
for p in 'PE initialized' 'arm_vm_init enter' 'load_init_program enter'; do
  M=$(strings "$K" | grep -cF "$p" || true); echo "  gate B [$M] $p"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_BOOT_PROGRESS; exit 1; }
done
for p in 'v482 ir in' 'v482 ir out ERR' 'v482 ir out OK'; do
  M=$(strings "$K" | grep -cF "$p" || true); echo "  gate C [$M] $p"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_NO_IOFIND_PROBE; exit 1; }
done
# Gate D: all eleven IOFindBSDRoot step probes must be in the linked kernel.
# A probe that only exists in the .cpp but was optimised/not rebuilt shows up here.
for p in 'fbr1 svc' 'fbr2 iobsd wait' 'fbr3 waited' 'fbr4 str ok' 'fbr5 chosen' \
         'fbr6 pool' 'fbr7 pool ok' 'fbr8 copy' 'fbr9 mdev' 'fbr10 md0' 'fbr11 exit'; do
  M=$(strings "$K" | grep -cF "$p" || true); echo "  gate D [$M] $p"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_NO_FBR_PROBE; exit 1; }
done

echo "=== 4) payload (full PATH; cctools strip via UNIXNU_TOOLCHAIN) ==="
./unixnu payload -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" --unique-chip-id 0x47403234 >"$V429_OUT/payload.log" 2>&1
PRC=$?; echo "payload rc=$PRC"; tail -12 "$V429_OUT/payload.log"
[ "$PRC" = 0 ] || exit 1
grep -q 'staged kernel stripped to' "$V429_OUT/payload.log" || { echo GATE_FAIL_NOT_STRIPPED; exit 1; }

echo "=== 5) FAT kernel size gate (<17MB) ==="
rm -f /tmp/kchk-dash.macho
"$MC" -n -i "$P" ::/EFI/UniXNU/Payloads/kernel.macho /tmp/kchk-dash.macho || { echo FAT_EXTRACT_FAILED; exit 1; }
KSZ=$(stat -c%s /tmp/kchk-dash.macho)
echo "  FAT kernel = $KSZ bytes"
[ "$KSZ" -lt 17000000 ] || { echo GATE_KERNEL_TOO_BIG; exit 1; }

echo "=== 6) unixnu.toml readable gate ==="
rm -f /tmp/chk-dash.toml
"$MC" -n -i "$P" ::/EFI/UniXNU/unixnu.toml /tmp/chk-dash.toml || { echo TOML_EXTRACT_FAILED; exit 1; }
grep -c 'entry' /tmp/chk-dash.toml

echo "=== 7) pack ==="
python3 "$V365_DEV/tools/pack_fd.py" --base /home/myth/g0245d-clean/assets/stock-boot-trimmed.img --fd /home/myth/g0245d-clean/assets/GOOD-fd-bootshim-v195.bin --ramdisk "$P" --out "$V429_OUT/boot.img" >"$V429_OUT/pack.log" 2>&1 || { echo PACK_FAILED; tail -20 "$V429_OUT/pack.log"; exit 1; }
cp "$K" "$V429_OUT/kernel.macho"; cp "$P" "$V429_OUT/payload.img"
(cd "$V429_OUT" && md5sum boot.img kernel.macho payload.img > MD5.txt && cat MD5.txt)
echo "V483_BUILD_OK"
