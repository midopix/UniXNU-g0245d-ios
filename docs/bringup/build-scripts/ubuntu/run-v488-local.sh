# 本机 Ubuntu 构建 v488：PPI 一直停留在 Group0（Secure），所以永远到不了 EL1。
#
# v487 照片（17:24:24 / 17:24:35）第 37 行：
#   GIC EL=1 SRE=1 PMR=ff GRP1=1 GICD=00000012 irqE=0 | R o=0 w=0 i=8000002 g=0
#
# 逐项：
#   o=0        -> 用的是 0 号 redistributor 帧（本核，正常）
#   w=0        -> GICR_WAKER=0，Redistributor **是醒着的**（v487 的唤醒成功了）
#   i=8000002  -> ISENABLER0 的 bit27(定时器)+bit1(SGI1) 都在，写入**生效了**
#   g=0        -> **IGROUPR0=0**，所有 SGI/PPI 都在 Group0（Secure）
#
# 这就是根因链的最后一环：Group0 中断由 EL3 接管，根本不会送到 NS-EL1，
# 所以 XNU 的 IRQ 向量一次都进不去（IRQ=0/0 与 DAIF=200 也正好对上：
# IRQ 未屏蔽，但没有 Group1 中断可送）。
#
# 为什么 g=0：pe_init_fiq() 里 `gicr_write32(GICR_IGROUPR0, 0xFFFFFFFF)` 是在
# redistributor 还没醒的时候写的（v487 之前整段唤醒被编译掉），写入被静默丢弃；
# 醒来之后只补写了 ISENABLER0，没补 IGROUPR0。i 能生效、g 不能，正好印证
# "醒来后写的都生效，睡时写的全丢"。
#
# 本版改动（pe_fiq.c，只在 v487 块之后追加）：
#   醒来后重写 GICR_IGROUPR0=0xFFFFFFFF、IPRIORITYR=0xA0A0A0A0、
#   ISENABLER0=(bit27|SGI1)，并把 igrp/isen/waker 重新回读。
#
# 判读：
#   g=ffffffff -> Group1 生效；若此时 IRQ 仍为 0/0，问题转到 GICD/安全态
#                 （NS 无权改 PPI 分组，需要 DS=1 或 TrustZone 侧放行）
#   g=0        -> 写完仍是 0 => NS 确实无权设置分组，必须走安全世界
#   w=0 且 i=8000002 说明写入通道本身是好的，可用来区分上述两种
#
# gate：沿用 kit 的 "R o=%x w=%x"，额外用源码检查确认 v488 块已注入。
set -o pipefail
export V365_BASE=/home/myth
export V365_DEV=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-g0245d-ios
export V365_SOC=/home/myth/WorkBuddy/2026-11-20-09-43-50/repos/UniXNU-msm8996-common
export V429_OUT=/home/myth/g0245d-auto/auto/v488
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

echo "=== 0a) install v484 sources into the active xnu tree ==="
SCRIPTS=$V365_DEV/docs/bringup/build-scripts/ubuntu
cp -f "$SCRIPTS/arm_init.c.v482-stagehook" "$O/tree/.cache/xnu-work/osfmk/arm/arm_init.c" || exit 1
cp -f "$SCRIPTS/arm_vm_init.c.v482-orig" "$O/tree/.cache/xnu-work/osfmk/arm64/arm_vm_init.c" || exit 1
# The runtime tree has its own copy of the kit (not a symlink to DEV).
cp -f "$V365_DEV/kits/g0245d/BootProgress.c" "$O/tree/kits/g0245d/BootProgress.c" || exit 1
cp -f "$V365_DEV/kits/g0245d/BootProgressCore.h" "$O/tree/kits/g0245d/BootProgressCore.h" || exit 1
cp -f "$V365_DEV/kits/g0245d/BootProgressDisplay.h" "$O/tree/kits/g0245d/BootProgressDisplay.h" || exit 1

echo "=== 0a2) patch bsd_init.c: IOFindBSDRoot probes (kept from v483, idempotent) ==="
python3 - "$O/tree/.cache/xnu-work/bsd/kern/bsd_init.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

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
    print('patched setconf(): v482 ir in / out ERR / out OK')
else:
    p.write_text(s)
    print('bsd_init.c already patched for v482')
PYEOF

echo "=== 0a3) keep the v483 IOFindBSDRoot step probes (idempotent) ==="
python3 - "$O/tree/.cache/xnu-work/iokit/bsddev/IOKitBSDInit.cpp" <<'PYEOF'
import re
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

DECL = ('/* g0245d v483: the panel renders boot_progress_stage() rows; g0245d_trace()\n'
        ' * draws straight onto the text console, which v480-quiet no longer shows. */\n'
        'extern "C" void boot_progress_stage(const char *text);\n\n')
FUNC_ANCHOR = 'kern_return_t\n\nIOFindBSDRoot( char * rootName, unsigned int rootNameSize,\n'
s = re.sub(r'/\* g0245d v483:.*?\*/\n+extern "C" void boot_progress_stage\(const char \*text\);\n+',
           '', s, flags=re.S)
s = re.sub(r'kern_return_t\n+IOFindBSDRoot\(', 'kern_return_t\n\nIOFindBSDRoot(', s)
if FUNC_ANCHOR not in s:
    raise SystemExit('IOFindBSDRoot definition anchor not found')
s = s.replace(FUNC_ANCHOR, DECL + FUNC_ANCHOR, 1)

def probe(tag):
    return '\tboot_progress_stage("%s");\n' % tag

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
for anchor, tag, pos in STEPS:
    if tag in s:
        continue
    if anchor not in s:
        raise SystemExit('anchor missing for probe %r' % tag)
    s = s.replace(anchor, (probe(tag) + anchor) if pos == 'before' else (anchor + probe(tag)), 1)
p.write_text(s)
print('IOFindBSDRoot step probes present: %d' % sum(1 for _, t, _ in STEPS if t in s))
PYEOF

echo "=== 0a4) patch mach_loader.c: load_machfile / parse_machfile probes (idempotent) ==="
python3 - "$O/tree/.cache/xnu-work/bsd/kern/mach_loader.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

HDR = ('/* g0245d v484: boot_progress_stage() is the only path that reaches the panel\n'
       ' * after v480-quiet; g0245d_trace() still draws to the dead console. */\n'
       'extern void boot_progress_stage(const char *text);\n'
       '#define V484_STAGE(...) do { static char v484_b[96]; \\\n'
       '    snprintf(v484_b, sizeof(v484_b), __VA_ARGS__); \\\n'
       '    boot_progress_stage(v484_b); } while (0)\n')

if '#define V484_STAGE' not in s:
    # put it in front of the static-function prototype block, which is stable
    anchor = '/*\n * Prototypes of static functions.\n */\n'
    if anchor not in s:
        raise SystemExit('static prototype block anchor missing')
    s = s.replace(anchor, HDR + '\n' + anchor, 1)
    print('inserted V484_STAGE helper')

STEPS = [
    # ---- load_machfile ----
    ('\tpmap = pmap_create_options(get_task_ledger(ledger_task),\n'
     '\t    (vm_map_size_t) 0,\n'
     '\t    pmap_flags);\n'
     '\tif (pmap == NULL) {\n'
     '\t\treturn LOAD_RESOURCE;\n'
     '\t}\n',
     '\tV484_STAGE("v484 pmap ok");\n', 'after', 'pmap'),
    ('\tmap = vm_map_create_options(pmap, 0,\n'
     '\t    vm_compute_max_offset(result->is_64bit_addr),\n'
     '\t    VM_MAP_CREATE_PAGEABLE);\n',
     '\tV484_STAGE("v484 map ok");\n', 'after', 'map'),
    ('\t\taslr_page_offset += aslr_section_offset;\n\t}\n',
     '\tV484_STAGE("v484 aslr ok");\n', 'after', 'aslr'),
    ('\tlret = parse_machfile(vp, map, thread, header, file_offset, macho_size,\n'
     '\t    0, aslr_page_offset, dyld_aslr_page_offset, result,\n'
     '\t    NULL, imgp);\n',
     '\tV484_STAGE("v484 parse in");\n', 'before', 'parse-in'),
    ('\tlret = parse_machfile(vp, map, thread, header, file_offset, macho_size,\n'
     '\t    0, aslr_page_offset, dyld_aslr_page_offset, result,\n'
     '\t    NULL, imgp);\n',
     '\tV484_STAGE("v484 parse out=%d", (int)lret);\n', 'after', 'parse-out'),
    # ---- parse_machfile ----
    ('\tdepth++;\n',
     '\tV484_STAGE("v484 pmf d=%d", depth);\n', 'after', 'pmf'),
    ('\tfor (pass = 0; pass <= 3; pass++) {\n',
     '\t\tV484_STAGE("v484 pass=%d", pass);\n', 'after', 'pass'),
    ('\t\t\tlcp = (struct load_command *)((uintptr_t)addr + offset);\n',
     '\t\t\tV484_STAGE("v484 p%d c=%x", pass, (unsigned)lcp->cmd);\n', 'after', 'cmd'),
]

added = 0
for anchor, probe, pos, name in STEPS:
    if probe in s:
        continue
    if anchor not in s:
        raise SystemExit('anchor missing for %s' % name)
    s = s.replace(anchor, (probe + anchor) if pos == 'before' else (anchor + probe), 1)
    added += 1
p.write_text(s)
print('mach_loader probes added: %d' % added)
PYEOF
[ -f "$O/tree/.cache/xnu-work/bsd/kern/mach_loader.c" ] || { echo PATCH_NO_FILE; exit 1; }

echo "=== 0a5) patch sleh.c: feed the recorder before the GICv3 dispatch returns ==="
python3 - "$O/tree/.cache/xnu-work/osfmk/arm64/sleh.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()
MARK = 'boot_progress_irq(get_saved_state_pc(state)'
HEAD = ('sleh_irq(arm_saved_state_t *state)\n'
        '{\n'
        '\tcpu_data_t * cdp __unused             = getCpuDatap();\n')
INJECT = HEAD + ('#if defined(G0245D_IRQ_DISPATCH)\n'
                 '\t/* g0245d v485: the v283 dispatch block below returns before the\n'
                 '\t * original boot_progress_irq() call at the bottom of this function,\n'
                 '\t * so its IRQ counter and poll() were never reached -- every photo\n'
                 '\t * showed IRQ=0 and the panel only refreshed from stage() calls. */\n'
                 '\t' + MARK + ',\n'
                 '\t    get_saved_state_cpsr(state), get_saved_state_sp(state));\n'
                 '#endif\n')
if 'the v283 dispatch block below returns' not in s:
    if HEAD not in s:
        raise SystemExit('sleh_irq head anchor missing')
    s = s.replace(HEAD, INJECT, 1)
    p.write_text(s)
    print('sleh.c: boot_progress_irq() moved in front of the dispatch')
else:
    print('sleh.c already patched')
PYEOF
[ -f "$O/tree/.cache/xnu-work/osfmk/arm64/sleh.c" ] || { echo PATCH_NO_SLEH; exit 1; }

echo "=== 0a6b) patch pe_fiq.c: redo the group/priority writes after the wake ==="
python3 - "$O/tree/.cache/xnu-work/pexpert/arm/pe_fiq.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()
if 'g0245d v488' not in s:
    anchor = '\t\tg0245d_gicr_igrp = gicr_read32(GICR_IGROUPR0);\n\t}\n'
    if anchor not in s:
        raise SystemExit('v487 GICR block anchor missing')
    body = ('\t/* g0245d v488: the group/priority writes above ran while the\n'
            '\t * redistributor was still asleep and were dropped -- the readback\n'
            '\t * showed IGROUPR0=0, i.e. every PPI stayed Group0/Secure and the\n'
            '\t * timer never reached NS-EL1.  Redo them now that WAKER reads 0. */\n'
            '\t{\n'
            '\t\tgicr_write32(GICR_IGROUPR0, 0xFFFFFFFF);\n'
            '\t\tfor (unsigned int v488_i = 0; v488_i < 32; v488_i += 4) {\n'
            '\t\t\tgicr_write32(GICR_IPRIORITYR0 + v488_i, 0xA0A0A0A0);\n'
            '\t\t}\n'
            '\t\tgicr_write32(GICR_ISENABLER0,\n'
            '\t\t    (1U << G0245D_VTIMER_INTID) | (1U << G0245D_IPI_SGI));\n'
            '\t\tg0245d_gicr_igrp = gicr_read32(GICR_IGROUPR0);\n'
            '\t\tg0245d_gicr_isen = gicr_read32(GICR_ISENABLER0);\n'
            '\t\tg0245d_gicr_waker = gicr_read32(GICR_WAKER);\n'
            '\t}\n')
    s = s.replace(anchor, anchor + body, 1)
    p.write_text(s)
print('v488 block: %s' % ('present' if 'g0245d v488' in s else 'MISSING'))
PYEOF
grep -c 'g0245d v488' "$O/tree/.cache/xnu-work/pexpert/arm/pe_fiq.c" | grep -q '^[1-9]' || { echo PATCH_NO_V488; exit 1; }

echo "=== 0a6) patch pe_fiq.c: wake the redistributor and stash its state ==="
python3 - "$O/tree/.cache/xnu-work/pexpert/arm/pe_fiq.c" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1]); s = p.read_text()

GLOBALS = ('unsigned int g0245d_gicr_off, g0245d_gicr_waker, '
           'g0245d_gicr_isen, g0245d_gicr_igrp;\n')
if 'g0245d_gicr_waker' not in s:
    anchor = 'unsigned int g0245d_rb_cntfrq;\n'
    if anchor not in s:
        raise SystemExit('pe_fiq globals anchor missing')
    s = s.replace(anchor, anchor + GLOBALS, 1)

BODY = ('\t/* g0245d v487: PPIs are delivered by this core\'s redistributor.\n'
        '\t * The wake block above is compiled out under G0245D_GICV3_G1, so try a\n'
        '\t * non-blocking wake here and re-enable the PPIs afterwards: while the\n'
        '\t * redistributor is asleep, writes to GICR_ISENABLER0 are dropped. */\n'
        '\t{\n'
        '\t\tuint32_t v487_w = gicr_read32(GICR_WAKER);\n'
        '\t\tif (v487_w & GICR_WAKER_PROCESSORSLEEP) {\n'
        '\t\t\tgicr_write32(GICR_WAKER, v487_w & ~GICR_WAKER_PROCESSORSLEEP);\n'
        '\t\t}\n'
        '\t\tg0245d_gicr_off = (unsigned int)(gicr_pe_base - gicr_base);\n'
        '\t\tg0245d_gicr_waker = gicr_read32(GICR_WAKER);\n'
        '\t\tgicr_write32(GICR_ISENABLER0,\n'
        '\t\t    (1U << G0245D_VTIMER_INTID) | (1U << G0245D_IPI_SGI));\n'
        '\t\tg0245d_gicr_isen = gicr_read32(GICR_ISENABLER0);\n'
        '\t\tg0245d_gicr_igrp = gicr_read32(GICR_IGROUPR0);\n'
        '\t}\n')
if 'g0245d v487' not in s:
    anchor = '\t__builtin_arm_wsr64("ICC_IGRPEN1_EL1", 1);\n'
    if anchor not in s:
        raise SystemExit('IGRPEN1 anchor missing')
    s = s.replace(anchor, anchor + BODY, 1)
p.write_text(s)
print('pe_fiq.c patched: %s' % ('yes' if 'g0245d v487' in s else 'no'))
PYEOF
[ -f "$O/tree/.cache/xnu-work/pexpert/arm/pe_fiq.c" ] || { echo PATCH_NO_PE_FIQ; exit 1; }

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
for n in arm_init arm_vm_init startup bsd_init kern_exec kern_exit mach_loader pe_fiq video_console pmap sleh corecrypto_sha2 IOKitBSDInit; do
  find "$OBJ" -name "$n.o" -type f -print -delete 2>/dev/null
done
rm -f "$UK" "$OBJ/.boot-progress-mode"
# kit 源码改了：强制重打 libBootProgress.a，否则链的还是旧归档。
rm -f "$O/tree/build/boot-progress/BootProgress.o" "$O/tree/build/boot-progress/libBootProgress.a"

echo "=== 1) build kernel ==="
./unixnu build kernel -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" >"$V429_OUT/kernel-build.log" 2>&1
RC=$?
echo "build kernel rc=$RC"
if [ ! -f "$UK" ]; then echo NO_KERNEL; tail -80 "$V429_OUT/kernel-build.log"; exit 1; fi
grep -n -iE 'error:|undefined|failed' "$V429_OUT/kernel-build.log" | tail -20

echo "=== 2) prelink ==="
./unixnu prelink --skip-prelink -D "$V365_DEV" --os ios-16.5-20F66 --local-module "soc:msm8996=$V365_SOC" --unique-chip-id 0x47403234 >"$V429_OUT/prelink.log" 2>&1 || { echo PRELINK_FAILED; tail -20 "$V429_OUT/prelink.log"; exit 1; }

echo "=== 3) HARD GATES ==="
N=$(strings "$K" | grep -cF 'R o=%x w=%x' || true)
echo "  gate A v488 GICR row count = $N"
[ "$N" -ge 1 ] || { echo GATE_FAIL_NO_V487_GICR_ROW; exit 1; }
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
for p in 'fbr1 svc' 'fbr2 iobsd wait' 'fbr3 waited' 'fbr4 str ok' 'fbr5 chosen' \
         'fbr6 pool' 'fbr7 pool ok' 'fbr8 copy' 'fbr9 mdev' 'fbr10 md0' 'fbr11 exit'; do
  M=$(strings "$K" | grep -cF "$p" || true); echo "  gate D [$M] $p"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_NO_FBR_PROBE; exit 1; }
done
# Gate E: the v484 load_machfile/parse_machfile probes must all be linked in.
for p in 'v484 pmap ok' 'v484 map ok' 'v484 aslr ok' 'v484 parse in' 'v484 parse out=%d' \
         'v484 pmf d=%d' 'v484 pass=%d' 'v484 p%d c=%x'; do
  M=$(strings "$K" | grep -cF "$p" || true); echo "  gate E [$M] $p"
  [ "$M" -ge 1 ] || { echo GATE_FAIL_NO_V484_PROBE; exit 1; }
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
echo "V488_BUILD_OK"
