# G0245D 诊断显示切换：事件日志 → 结构化仪表盘（DASH）

> 决策日期 2026-11-30 07:32。状态：**已决策，下一版构建即执行，不必再问**。
> 这一份是"用哪种显示方式"的权威规格。构建脚本与补丁都要按本文件来，
> 旧的 vNNN 事件日志打点方式从本版起**弃用**。

## 1. 决策（一句话）

**从下一版起，屏幕改成"结构化仪表盘"：固定行、每个子系统占一行、由心跳每拍整屏重写。
不再用旧方式（在代码路径上撒 `vNNN xxx` 标签、走到哪里打哪里、冻结就只剩几行）。**

- 新方式代号 `DASH`（dashboard），版本从 `DASH-v1` 起。
- 旧方式 = 事件日志打点（`g0245d_status("vNNN xxx")` / `g0245d_trace()` 撒点）。
  它继续存在于代码里不删（历史探针、判读表有用），但**不再是主显示手段**，
  不再为定位卡点而新增 vNNN 标签。
- 判读方式随之改变：一张照片 = 全状态快照，不再靠多张照片拼时间线。

## 2. 为什么切（依据）

OPPO R11 上那张 `UniXNU boot diagnostics` 照片（同框架、不同设备 SDM660）给出的对照：

| | OPPO R11（对方） | 我们 G0245D（旧） |
|---|---|---|
| 显示架构 | 结构化仪表盘：每个子系统固定一行，周期重绘 | 事件日志：走到探针才打一行 |
| 一张照片 | 20+ 行全状态（USB/MEM/GIC/PROC/TIMER/UFS…） | 只有 v432/hb307/v454 几行 |
| 内核冻结时 | 仍是完整一屏（只是数值定格） | 打印停止，屏上只剩前几行 |
| 关键自述 | `live XNU - no automatic reboot`、`IRQ-off hard lock stops refresh` | 无对应机制 |

结论：**"显示多少"不是屏幕能力差异，是信息架构差异**。对方内核同样早期
（大量字段为 0 / `deadbeef` / 空），但因为它有整屏状态表 + 周期重绘，
一张照片就能全判读。我们缺的正是这个。

另外注意：对方 `time=133s`，我们 v471 秒表 `570480 ms ≈ 570s` —— **我们内核活得更久**。
所以这不是"我们跑得 nearer"，纯粹是可观测性设计落后。这个差距可以低成本补上。

## 3. 现有显示基础设施（已核实，直接用）

源：`osfmk/arm/arm_init.c` 里 `g0245d v226 console` 段。已具备：

- `iso_font` 直接画帧缓冲，无需串口/驱动。
- `G0245D_CON_TOP = 1140`，字符高 `G0245D_CON_CH = 32`
  ⇒ `g0245d_con_rows ≈ 1140/32 = 35` 行可用。
- `G0245D_CON_XOFF = 300`：面板行内旋转补偿（列 0 落在屏幕 x=780）。
- 已有按行随机写原语：`g0245d_con_fill_row(r)` + `g0245d_con_putc/puts/putu`
  + `g0245d_con_sync()`。
- 心跳 `g0245d_hb()` 每拍会把最后几行重写一遍：
  - `con_rows-1`：`g0245d_status()` 写最后标签 `>label`
  - `con_rows-2`：`g0245d_con_ruler()` 列标尺（可选保留）
  - `con_rows-4`：`hb307 <trace>/<hb>` 心跳行（可覆盖为 DASH 行）
  - `con_rows-5`：v433 UFS 首块行（可覆盖）
  - `con_rows-9`：v454 WDT 行（可覆盖）

**结论：整屏重写的能力已经现成，DASH 只是重新分配这些固定行的用途。**

> **⚠️ 必须同时扩大固定区（2026-11-30 v490 事故教训）**：光在 hb 里"pin"一行是不够的。
> `g0245d_con_nscroll = g0245d_con_rows - 4` 时滚动环占 `0..N-5`，而 DASH 行在
> `N-9..N-1` —— 其中 `N-5..N-9` **落在滚动环内**，任何后续 `g0245d_con_printf`
> 换行都会把它们冲掉（v489 的 GIC 判据行就是这样消失的：照片上只剩 trace 残影）。
> 落地 DASH 时必须先把 `nscroll` 改成 `rows - 9`，让 `N-9..N-1` 真正脱离滚动环，
> 否则画了也白画。这是 DASH-v1 规格初版遗漏、v490 补上的关键前提。

## 4. 状态源（已有变量，DASH 直接读）

| 显示项 | 符号 / 读法 | 出处 |
|---|---|---|
| 心跳计数 | `g0245d_hb_count` | arm_init.c |
| trace 序号 | `g0245d_trace_seq` | arm_init.c |
| 开机毫秒（秒表） | `v471_ms_since_boot()` → `CNTPCT_EL0 / (CNTFRQ_EL0/1000)` | arm_init.c v471 |
| 最后标签 | `g0245d_last_label` | arm_init.c |
| WDT 预算 / 累计喂狗 | `g0245d_wdt_pet_budget` / `g0245d_wdt_pets` | arm_init.c v454 |
| WDT 寄存器 | `ufs8996_wdt_status(vals[4])`（EN/STS/BARK/BITE，base `0x09830000`） | NativeUfs8996.cpp |
| UFS verdict | `g0245d_u405_ready` / `g0245d_u405_summary[]` | arm_init.c |
| UFS 首块签名/字 | `ufs8996_ud_sig` / `ufs8996_ud_d0..d7` | NativeUfs8996.cpp |
| 内存 | 现有 mh / 页统计（能拿到就上，拿不到就固定显示 `0`） | — |

## 5. DASH-v1 行布局（固定行号，从 `N = g0245d_con_rows` 往下排）

```
N-1   DASH hb=<hb> tr=<trace> ms=<boot_ms>        ← 主心跳/秒表行
N-2   DASH pet=<pets> budget=<budget> sts=<WDT_STS> bark=<BARK> bite=<BITE>
N-3   DASH label=<g0245d_last_label>              ← 死亡标签仍保留在这里
N-4   DASH ufs=<u405_summary> sig=<ud_sig>
N-5   DASH ud=<d0> <d1> <d2> <d3>
N-6   DASH ud=<d4> <d5> <d6> <d7>
N-7   DASH wdt EN=<EN> STS=<STS>                  ← 与 N-2 互补，便于照片直读
N-8   （保留给 stage / mh，可选）
...   上半屏继续保留 console 滚动区（IOLog / panic 文字照常往上滚）
```

规则：

1. **每行一个子系统，行号固定不变**，值用 `g0245d_con_putu(..., 16, 8)` 定宽十六进制。
2. **由 `g0245d_hb()` 每拍整块重写 N-1..N-8**，不做追加、不滚出屏幕。
3. 需要打印事件时，仍走 console 滚动区（`con_seq`/`g0245d_con_printf`），
   允许往上滚，但**不再占用 DASH 固定行**。
4. 数值为 0 或无数据时也照打（跟对方一样），这样能区分"没跑到"和"没打点"。
5. 字段不够一行宽时（cols 有限），优先级：`hb/tr/ms` > `pets/sts` > `label` > `ufs` > `ud`。

## 6. 实现步骤（下一版构建直接照做）

1. 在 `arm_init.c` 加 `g0245d_dash_render()`：
   - 用 `g0245d_con_fill_row(r)` + `g0245d_con_puts/putu` 按 §5 逐行写。
   - 全局只读上面 §4 的状态变量，不改任何控制流。
2. 在 `g0245d_hb()` 末尾（`g0245d_con_sync()` 之前）调一次 `g0245d_dash_render()`。
3. 把旧的 `hb307` / `v433 ud row` / `v454 wdt row` 三个固定行**改为调用新函数**，
   或者保留它们但移到 DASH 行之上（避免覆盖）。二选一，默认**改成调用新函数**。
4. 加 gate 字符串（长于 4 字节，避免短字面量内联到立即数导致 strings 查不到）：
   `static const char volatile dash_v1_tag[] = "DASH-v1 dashboard render"; (void)dash_v1_tag[0];`
5. 构建完 `strings kernel.macho | grep "DASH-v1"` 必须命中才允许打包。
   注意：`hb307 ` 这类短串在 strings 里恒为 0，**不要**拿它当 gate。

## 7. 判读方式（新）

- 一张照片读全部行；重点是 `ms=` 是否随照片增长（内核是否还在跑）和 `label=` 死亡点。
- 冻结时整屏定格 = 秒表停；这跟旧方式"打印停止、屏幕残留"要区分开（看 `ms` 字段）。
- 旧的 v432/hb/v454 判读表保留作历史对照，但**新照片优先按 DASH 行判读**。

## 8. 明确不要做的事

- 不要再为定位卡点新增 `vNNN xxx` 标签（撒点式）。要加的是 DASH 的一行字段。
- 不要动 pmap/trap/exec 的控制流来"配合显示"——DASH 只改显示层。
- 不要删历史探针代码（回滚需要），但让它们默认不占用屏幕固定行。

## 9. 与审计链/公开仓的关系

- 本文件只是**私有仓**的构建决策，含本机路径与设备信息，不进公开仓。
- 公开仓的 `diagnostics/g0245d/` 审计链不受影响（它锚定的是 v471 判读，不是显示方式）。

---

## 10. DASH-v2（2026-11-30，借鉴 OPPO R11 界面，v471 lineage 落地）

> 用户提供 OPPO R11（SDM660）的 `UniXNU boot diagnostics` 照片，界面明显比 DASH-v1 强：
> 蓝色标题栏带全局摘要（`time=133s ... free=110723`）、中段独立标注 console 滚动区、
> 下半屏每子系统一行带彩色标签（USB/ENVM/DISPLAY/MEM/RAMDISK/CPU/SMP/GIC/TIMER/UFS…），
> 还有自述 `live XNU - no automatic reboot` / `an IRQ-off hard lock stops refresh`。
> 结论（与 §2 一致）：这是**信息架构**差异，不是内核进度差异——低成本可补。DASH-v2 吸收其结构。

### 10.1 v471 全量源码已恢复（前置）

本机原是 v452 lineage（缺 exec/dyld 探针），根因 v352..v471 的 118 文件改动从未进仓。
2026-11-30 已补传 `artifacts/xnu-work-v471/zzz900-CONSOLIDATED-v471.patch` 并按 RESTORE.md
恢复到 Windows 侧 v471 lineage（`git reset --hard aca3bea` → `git apply`）。
**注意**：`osfmk/kern/boot_progress.h` 是 Windows 工作树未跟踪文件，不在补丁里，
`reset --hard` 会清掉；恢复后需从 `build/xnu/ios-obj/EXPORT_HDRS/osfmk/kern/boot_progress.h`
拷回 `xnu-work/osfmk/kern/`，否则 make 报 `No rule to make target boot_progress.h`。

### 10.2 DASH-v2 实现（v473）

`g0245d_dash_render()` 在 `tree/.cache/xnu-work/osfmk/arm/arm_init.c`，由 `g0245d_hb()` 每拍重写。
gate 串 `DASH-v2 dashboard render`（strings 命中）；源码副本
`docs/bringup/build-scripts/ubuntu/arm_init.c.v471-dashv2`。

**行号**：v471 lineage 的 N-1..N-9 全被活跃判读行占用（status/ruler/probe/hb307/v432/v435/
v442/v453/v454），所以 DASH-v2 放 **N-10..N-18**（con_rows=35 → row 25..17）：

| 行 | 内容（全部 v471 真值，无 fake 0） |
|---|---|
| N-10 | `DASH live XNU hb=<hb> tr=<trace> ms=<g0245d_ms()>`（OPPO 标题栏风格秒表） |
| N-11 | `DASH label=<g0245d_last_label>`（死亡点） |
| N-12 | `DASH UFS <g0245d_u405_summary>`（v407 真值 verdict） |
| N-13 | `DASH ud sig=<ufs8996_ud_sig>`（首块签名） |
| N-14 | `DASH ud d0-d3=<8hex×4>` |
| N-15 | `DASH ud d4-d7=<8hex×4>` |
| N-16 | `DASH WDT pet=<pets> budget=<budget> STS=<..> BITE=<..>`（v454 真值 + 寄存器） |
| N-17 | `DASH no auto reboot; IRQ-off hard lock stops refresh`（OPPO 自述） |
| N-18 | `DASH-v2 g0245d / XNU 16.5 / MSM8996`（版本标识） |

### 10.3 判读（v473 起）

一张照片读 N-10..N-18 全部 DASH 行 + N-1..N-9 的 v471 判读行：
- `ms=` 增长 = 内核活着；定格 = 真冻结
- `label=` = 最后死点标签
- `UFS`/`ud`/`WDT` 真值直接可读（v472dash 上这些是 0，因为当时是 v452 lineage）
- 真 exec/dyld 探针（v381/v442）现在在源码里，可复现 Windows 侧失败点

### 10.4 ★ 大坑：`git clean -fdq` 会清掉补丁不含的未跟踪源文件

恢复 v471 时若照 RESTORE.md 跑 `git reset --hard aca3bea && git clean -fdq`，
会连带清掉 Windows 工作树里**从未进补丁**的未跟踪源文件（boot_progress.h、kpc.c 等，
约 200 个），症状是 build 报 `No rule to make target .../osfmk/arm64/kpc.c` 或
`.../osfmk/kern/boot_progress.h`。**正确做法：不要 git clean**；只 `reset --hard`
（它不动未跟踪文件），然后 apply 补丁。若已经 clean 了，从同基线的 ipados profile
树 `out/g0245d/ipados-17.7.11-21H461/g0245d/tree/.cache/xnu-work/` 按相对路径补回
缺失文件（只补 ios 树不存在的，别覆盖 v471 补丁改过的文件）。

另一个坑：`rm -rf ios-obj` 删掉 `startup.o.json` 会强制 unixnu 重跑 bootstrap pass；
v471 全量源码下 bootstrap 极慢且易失败。可从 ipados profile 的 `startup.o.json`
拷回跳过 bootstrap（它只是 archive builder 读的 compile record，不参与链接）。

### 10.5 第三个坑：v471 补丁引用 ud_d4..d7 但驱动未导出

v471 全量补丁的 arm_init.c（v432/v435 行）引用 `ufs8996_ud_d4..d7`，但本机
NativeUfs8996 组件只导出 d0..d3（符号在旧 .o 里，源码里找不到定义；Windows 侧
驱动改动从未进仓）→ 链接报 `Undefined symbols _ufs8996_ud_d4..d7`。
修复：在 arm_init.c 顶部加 4 个 `__attribute__((weak)) volatile unsigned int
ufs8996_ud_d4..d7 = 0`，让 DASH 与 v471 hb 都能链接，显示 0 表示本机驱动未填。

### 10.6 DASH-v3（v474）：修复 DASH 行被 console 滚动覆盖（2026-11-30 09:16）

**症状**：v473 照片里 DASH 行只看到 `DASH label` / `DASH live XNU` 两行清晰，
其余 UFS/WDT 行模糊残缺，与 v454/v435 交错，顶部大片空白——远不如 R11。

**根因**：`g0245d_con_nscroll = rows - 4`（=31），console 滚动区占 row 0..30
（整屏 35 行的 31 行），而 DASH-v2 的 N-10..N-18 = row 25..17 完全在滚动区内，
每次 trace printf 换行就覆盖；只有 heartbeat 每拍重写时短暂可见。

**修复**：`g0245d_con_nscroll = rows - 18`（=17），console 滚动区缩到 row 0..16，
底部 18 行（row 17..34 = v471 活跃行 N-1..N-9 + DASH N-10..N-18）成为固定仪表盘。
这正是 R11 的分区结构：console 中段、结构化状态固定在底部。
gate 串改为 `DASH-v3 dashboard render`。

**注意**：nscroll 改小后 ring 回卷清屏范围也变小（wrap 时只清 row 1..nscroll-1），
不影响固定行；历史判读表仍有效（v432/v435/v442/v453/v454 行位置不变）。

### 10.7 ★ 真正的 R11 界面：BootProgress kit 早已在本机内核里（v475）

搜索 R11 仓库 `unixnu-r11`（huhaitao1136-cpu）发现其诊断屏源码 = `package/BootProgress.c`，
而**本机 DEV 仓 `kits/g0245d/BootProgress.c`（1428 行）就是它的更新版**——同样的
`bp_line/bp_line_bg`、`bar`、`line(0..42)`、彩色分区、stage history、process census、
`Kernel console (latest lines; an IRQ-off hard lock stops refresh)` 标注。
符号在本机 v474 内核里全在（_boot_progress_bind/_init/_display_owned/_prepare_scanout）。

**为什么一直没显示**：`boot_progress_bind()` 是唯一给 `display.frame` 赋值的地方，
而它只由 `video_console.c` 调用（需 XNU 自己建 framebuffer 映射的 vinfo）；
Stage 5 pmap_switch/exec 卡点时到不了那个 bind 点 → display.frame=0 → 彩色页永不绘制。
`boot-diag-resume` 机制虽有，但也要 display.frame 已设置才生效。

**v475 解法**：在 DASH 渲染里检测 `boot-diag-fb=1`（board.toml kernel_args 临时加），
用 `g0245d_fb_kva(g0245d_con_base)` 把 firmware framebuffer 物理地址转成内核 kva，
主动调 `boot_progress_bind(kva, w, h, stride, 32)` 喂给 kit。kit 接管整屏后 DASH 停画
（两个写者会互相擦）。构建后 `git checkout -- board.toml` 恢复。

> 这是显示层的正确路线：不要再造单色 DASH 行去模仿 R11，直接用已经编译进内核的 R11 kit。

### 10.8 v476（2026-11-30 09:45）：v475 没接管的两个真因已修

v475 照片（09:29）仍是单色 DASH-v3，`boot-diag-fb=1` 虽然进了 payload 命令行、bind 代码也在内核里，
但彩色面板没出现。源码核对得到两条独立原因：

1. `g0245d_kva_live` 在 `arm_vm_init.c` 定义并初始化 `FALSE`，全树从未置 `TRUE`。
   v475 的 `if (diag_opt && !diag_bound && g0245d_kva_live && ...)` 因此恒假，
   `boot_progress_bind()` 从未被调用。
2. v475 在 bind 后用 `boot_progress_display_owned` 决定是否停画 DASH，
   但 kit 里只有 `boot_progress_prepare_scanout()` 会置这个变量，
   `boot_progress_bind()` 不置 —— 即使绑定成功也会两个写者互相擦。

v476 修复（`UniXNU-g0245d-ios`）：
- `arm_vm_init()` 末尾 `g0245d_kva_live = TRUE`（ptov 表与内核 pmap 已就绪后）；
- `BootProgress.c` 新增 `boot_progress_bound()` 返回 `enabled && display.bound && display.frame`；
- DASH 停画判据改为 `boot_progress_display_owned || boot_progress_bound()`；
- 新增 N-8 诊断行 `DASH bp opt=<> kva=<hex> bind=<> own=<> drawn=<>`，
  若彩色面板仍未出现，这一行直接指出断在哪一环；
- gate 串 `DASH-v4 boot-progress handoff`，`nm` 必须命中 `_boot_progress_bound`。

构建产物：`<build-out>/auto/v476/boot.img`，md5 `b5371c42669886dbbff68b4062607e53`，
FAT kernel 13,598,208 B，所有 gate 通过。09:45:17 已刷入（serial <SERIAL>，flash-status=ok）。
**下一步：拍屏幕照。** 期望看到 R11 风格彩色面板；若仍是 DASH，按 N-8 行判读 `kva`/`drawn`。

### 10.9 v477（2026-11-30 09:54）：fb_kva 返回 0，改走 identity bind

v476 两张照片（09:48/09:50）均为：
`DASH bp opt=1 kva=00000000 bind=0 own=0 drawn=0`。
说明 v476 的 bind 链路已走到，但 `g0245d_fb_kva(g0245d_con_base)` 返回 0 ——
该 firmware framebuffer 不在 ptov/gPhysBase 窗口内；而 kit 的常规
`boot_progress_bind()` 只接受 `base >= 0xffff000000000000ULL` 的高 VA，所以仍不接管。

关键事实：单色控制台一直在直接写 `g0245d_con_base`（`g0245d_con_sync()` 从不翻译），
且 `ms=` 持续增长、文字清晰 ⇒ 这个指针在本板上就是有效 VA。

v477 修复：
- 撤销 v476 的 `g0245d_kva_live = TRUE`（未解决实际问题，避免无谓全局副作用）；
- kit 新增 `boot_progress_bind_identity()`：允许低 VA，但仍校验 depth/w/h/stride/溢出；
- DASH 先试高 VA bind，`fb_kva()==0` 时用 `g0245d_con_base` 原值走 identity bind；
- N-8 行增加 `pa=` 字段：`DASH bp opt=<> pa=<hex> kva=<hex> bind=<> own=<> drawn=<>`；
- gate 串 `DASH-v5 identity framebuffer bind`，`nm` 须同时命中
  `_boot_progress_bound` 与 `_boot_progress_bind_identity`。

产物：`<build-out>/auto/v477/boot.img`，md5 `970b5c886f55e1c06ee85cd9c6e426cf`，
FAT kernel 13,614,600 B，gate 全过。09:54:40 已刷入，flash-status=ok。
**待拍照判读**：若彩色面板出现，`drawn=1` 时 DASH 自动停画（符合预期）；
若仍单色，读 N-8 的 `pa=` 与 `bind=`，再决定是否需要在 kit 里放开 stride/depth 约束。

### 10.10 v478（2026-11-30 10:03）：bind=1 drawn=0 的真因 = CNTFRQ_EL0=0

v477 照片（09:56）：`DASH bp opt=1 pa=83401000 kva=00000000 bind=1 own=0 drawn=0`。
identity bind 已调用，但 kit 没接管。源码核对：
`BootProgress.c:boot_progress_init()` 读 `CNTFRQ_EL0`，本板该寄存器为 0
（HANDOFF §14.62 早有 `frq 0` 记录），于是 `if (!boot_progress_frequency) return;`
直接返回，`enabled=0`，所有 bind 被 `if (!enabled || !take()) return;` 静默拒绝。
同一份代码里的 `g0245d_ms()` 早已用 19.2 MHz 兜底，所以秒表正常——
**这就是"控制台活着、kit 却始终 drawn=0"的解释。**

v478 修复：
- `boot_progress_init()` 当 `CNTFRQ_EL0 < 1000` 时用 `19200000ull` 兜底；
- `bind` 改为重试到 `boot_progress_bound()` 为真（前 8 拍每拍一次，之后每 16 拍一次）；
- kit 导出 `boot_progress_bind_result()` / `boot_progress_bind_count()`；
- 新增 N-7 行 `DASH bp2 act=<> res=<> cnt=<> w=<> h=<> rb=<> d=<>`（res 0=接受/1=disabled/2=已占用/3=未调用）；
- gate 串 `DASH-v6 counter frequency fallback`，`_boot_progress_bind_result` 也进 gate。

产物：`<build-out>/auto/v478/boot.img`，md5 `5263890bc67525687070c1bd8d919d2a`，
FAT kernel 13,614,600 B，gate 全过。10:03:13 已刷入，flash-status=ok。
**下一步：拍屏。** 彩色面板出现后，DASH 行自动消失属预期；用面板的 stage history /
process census 继续推进 Stage 5 核心（当前 `DASH label=v371 i2` 只是 `pmap_switch_internal`
里 `validate_pmap_mutable()` 之后的上下文切换探针，按 §14.47/14.49 判读不是根因）。

### 10.11 v479（2026-11-30 10:16）：res=1 的真因 = 24bpp 被 kit 当成 32bpp 拒收

v478 照片（10:04）：`DASH bp2 act=1 res=1 cnt=11 w=1080 h=1920 rb=3240 d=24 drawn=0`。
CNTFRQ 兜底已生效（`act=1`），但 identity bind 仍被拒（`res=1`）。源码核对：
`boot_progress_bind_identity()` 硬性要求 `depth == 32 && rb >= w*4`，
而本板 `rb=3240 = 1080*3`、`d=24` —— 这是 **RGB888 / 24bpp**，
几何校验必然失败，`bind_result` 停在 1。

第二个隐患（即使放开 24bpp 也会出现）：控制台靠
`fx = (w-1-x)-XOFF`、`fy = h-1-y`（XOFF=300）做 180° 方向修正才写出正向文字；
kit 的 `bp_line_bg()` 原本按 `frame + y*stride + x*4` 直接写，
会得到上下颠倒且左右镜像的面板。

v479 修复：
- kit 新增 `boot_progress_bind_identity_ex(..., depth, flip, xoff)`；identity bind
  接受 24/32bpp，`rb >= w*(depth/8)`；旧五参入口保留为 wrapper；
- `BootProgressDisplay.h` 新增统一 `bp_px()`：24bpp 按 **G,R,B** 字节序写 3 字节
  （与 `g0245d_fb_band` 一致），32bpp 仍写 uint32；`flip=1` 时复刻控制台的
  180° + XOFF 变换，其余设备保持 `flip=0` 不受影响；
- `bp_clear()` / `bp_line_bg()` 全部改走 `bp_px()`，消除 32bpp 越界写；
- `arm_init.c.v479-rgb888` 传 `flip=1, xoff=G0245D_CON_XOFF(300)`；
- gate 串 `DASH-v7 RGB888 panel`，新增 `_boot_progress_bind_identity_ex` 符号校验；
- **构建脚本必须同步 `BootProgressDisplay.h`**：运行时树 `tree/kits/g0245d/`
  是独立副本而非软链，只同步 `BootProgress.c` 会用旧头文件编译出 32bpp 写入。

产物：`<build-out>/auto/v479/boot.img`，md5 `8f8119bfb2b939225f77a1bbd806df4c`，
FAT kernel 13,614,600 B，gate 全过（`_boot_progress_bound` /
`_boot_progress_bind_identity` / `_boot_progress_bind_identity_ex` /
`_boot_progress_bind_result` 均链接成功）。10:16:16 已刷入，flash-status=ok / MATCH。
**下一步：拍屏。** 成功标志：整屏切换为 R11 风格彩色面板、DASH 行消失、文字正向。
若仍单色，读 N-8 / N-7 的 `pa/res/cnt/d/drawn` 继续判读。

### 10.12 v479 判读：彩色面板接管成功（2026-11-30 10:17 照片）

两张照片首次拍到**完整的彩色 BootProgress 面板**：

```
 [UniXNU boot diagnostics - live XNU - native 4K - no automatic reboot]
 ...
 OBS pulse-worker=2 anchor=0 binds=5 result=0 depth=24 base=83401000 (0=bound 1=invalid 2=...)
```

`result=0` + `depth=24` + `base=83401000` = **bind 被接受、面板已接管**。
彩色区域同时开始渲染 stage history（`setconf?` / `bsd_autoconf?` /
`loattach?` / `ether_family_init?` / `net_init_run?` / `inittodr?`）与 console 镜像，
文字**正向可读** —— 说明 GRB 字节序 + 180°/XOFF 方向修正都对。

**遗留问题：屏幕上半部仍有单色 DASH 探针残影**（`9826 v357 s1 …`）。
根因：`g0245d_con_px()` / `g0245d_con_putc()` 不检查 kit 是否已接管，
kit 清屏后 mono 控制台继续写像素，两个写者互相覆盖；而 `bp_line_bg()`
只重绘变化的字符，被覆盖的行因 `previous[row] == text` 被跳过，残影永久保留。

v480 修复：在 `g0245d_con_px()` 与 `g0245d_con_putc()` 入口加
`boot_progress_display_owned || boot_progress_bound()` 早退，
kit 接管后 mono 路径完全静默。gate 串 `DASH-v8 quiet mono console`。
产物 `<build-out>/auto/v480/boot.img`，md5 `f79c87bfa094c876047dea1ede7a18bf`。

### 10.13 面板第一次读出的核心状态（v479，2026-11-30 10:17）

彩色面板的价值立刻体现出来了——它把原先滚出屏幕的状态钉在固定行上：

| 行 | 值 | 含义 |
|---|---|---|
| `MEM totalMiB` | **60** | 只识别到 60 MiB 物理内存（板上应为 GB 级），是后续分配墙的高概率诱因 |
| `free4K` | 7363 / 7427 | 约 28 MiB 空闲页 |
| `SMP req/run/cond` | 0/0/0 `boot=0,1` | 只有 boot CPU + CPU1 上线，无 IPI 请求 |
| `CPU IRQ phase` | 0 `id=1023` | 无挂起中断，IRQ 子系统处于 phase 0 |
| `CLIENT calls` | 0 | mach client 尚未调用 |
| `PROC pass0 seen0 worker2` | 0 | `bsd_init` pass0 未完成，只看到 2 个 worker |
| `UFS requests/verified4K/published` | **0/0/0** | UFS 从未发起任何读，根设备未发布 |
| `UFS probe/match/root` | **0/0/0** | UFS personality 从未 match，`start()` 未执行 |
| `obs ... binds=5 result=0` | bind 5 次后成功 | 前 4 次几何/时钟未就绪，第 5 次接管 |

面板 stage 序列（自下而上）：
`inittodr?` → `setconf?`（最新）。

对应 `bsd/kern/bsd_init.c` 源码：

```c
bsd_init_kprintf("calling inittodr\n"); inittodr(0);
while (TRUE) {
    bsd_init_kprintf("calling setconf\n"); setconf();
    bsd_init_kprintf("vfs_mountroot\n");   vfs_mountroot();
    ...
}
```

`setconf()` 唯一的重活是 `IOFindBSDRoot(rootdevice, …, &rootdev, &flags)`，
它要在 IOKit registry 里找根设备；而 `UFS probe=0 / match=0 / published=0`
说明**根本没有任何块设备注册**。所以当前冻点 =
`setconf() → IOFindBSDRoot()`，且没有任何 `vfs_mountroot` / `v296 cyc` 输出
（证明还没进挂载循环）。

**这与 §14.60 的 mockfs 路线直接相关**：要么让 `IOFindBSDRoot` 立刻返回错误、
走 `rootdev = makedev(6,0)` + `sd0a` 的兜底，进入 `vfs_mountroot` 的 mockfs 分支；
要么先修 `MEM totalMiB=60` 的内存识别（60 MiB 下 IOKit/驱动分配必然失败）。
下一版应优先在 `IOFindBSDRoot` 前后插固定行探针，把"卡在调用内"变成可判读的
`v481 ir call` / `v481 ir ret err=<n>`。

### 10.14 v480 消残影 / v481 核心探针（2026-11-30 10:31–10:35）

**v480（已自动刷入）**：`g0245d_con_px()` 与 `g0245d_con_putc()` 入口加
`boot_progress_display_owned || boot_progress_bound()` 早退 —— kit 接管后 mono 路径完全静默，
上半屏 `DASH v35x` 残影不再产生。gate 串 `DASH-v8 quiet mono console`，
md5 `f79c87bfa094c876047dea1ede7a18bf`，10:31:28 起流水线、10:31:31 完成并重启。

**v481（已构建武装）**：面板把冻点钉在 `setconf()`，本版在
`bsd_init.c:setconf()` 里 `IOFindBSDRoot()` 前后插 printf：

```c
printf("v481 ir in dev=%s\n", rootdevice);
err = IOFindBSDRoot(rootdevice, sizeof(rootdevice), &rootdev, &flags);
printf("v481 ir out err=%d rootdev=0x%x dev=%s\n", err, (unsigned)rootdev, rootdevice);
```

`printf` 走 `console_putc → PE_kprintf`，而 `pe_kprintf.c:68` 在
`boot_progress_active()` 时把 `PE_kputc` 换成 `boot_progress_putc`，所以探针直接进彩色面板，
不经 mono 路径（v480 已静默），不会被盖掉。

判读表：

| 面板现象 | 结论 | 下一步 |
|---|---|---|
| 有 `v481 ir in`、无 `v481 ir out` | 楔死在 `IOFindBSDRoot()` 内部 | 在 `IOFindBSDRoot` 内部再二分（IOService 遍历 / 等待） |
| 有 `ir in` + `ir out err≠0` | 正常返回错误，但随后 `vfs_mountroot` 没输出 | 查 `vfs_mountroot` 入口与 mockfs 分支 |
| 有 `ir in` + `ir out err=0` | 找到根设备，问题在更后面 | 转 `vfs_mountroot` / UFS 驱动 |

gate 串 `DASH-v9 IOFindBSDRoot probe`，新增 gate C 校验两个探针串，
md5 `066585a3065dd5c55c9bbeae9c2fa3a3`。

### 10.15 v482：`printf` 画不上面板，只有 `bsd_init_kprintf` 能（2026-11-30 10:41）

v481 在 `setconf()` 里插的 `printf("v481 ir in dev=%s\n", ...)` **一条都没出现在面板上**。
看 `bsd/kern/bsd_init.c` 的宏定义就明白了：

```c
#if DEBUG_BSDINIT
#define bsd_init_kprintf(x, ...) kprintf("bsd_init: " x, ## __VA_ARGS__)
#else
/* g0245d v248: the stage names are plain literals; replay them on the panel
 * in addition to boot_progress_stage(), which our console cannot see. */
extern void g0245d_trace_lit(const char *s);
#define bsd_init_kprintf(x, ...) do {                                   \
        g0245d_trace_lit("bsd " x);                                     \
        boot_progress_stage("bsd_init: " x);                            \
} while (0)
#endif
```

注释写得很清楚：**我们的 console 看不到** `boot_progress_stage`，反过来 bsd 的 `printf`
也不进 kit 面板（kit 只接管 `PE_kprintf` 与 video/serial console 的 putc）。
面板上的 `pid=0 kernel_task bsd_init: calling setconf` 全部来自 `boot_progress_stage()`。

结论（写死，别再踩）：**要在彩色面板上打探针，必须走 `bsd_init_kprintf`，且只能传字面量**
（该宏丢弃可变参数，`%d/%s` 无效）。要多态输出就用分支 + 不同字面量。

v482 的探针：

```c
bsd_init_kprintf("v482 ir in\n");
err = IOFindBSDRoot(rootdevice, sizeof(rootdevice), &rootdev, &flags);
if (err) { bsd_init_kprintf("v482 ir out ERR\n"); }
else     { bsd_init_kprintf("v482 ir out OK\n"); }
```

判读：

| 面板 | 结论 |
|---|---|
| 有 `bsd_init: v482 ir in`、无 `out` | 楔死在 `IOFindBSDRoot()` 内部（当前最可能） |
| `in` + `out ERR` | 正常返回错误 → 应接着看到 `vfs_mountroot`，否则查 `mountroot` 分支 |
| `in` + `out OK` | 找到根设备，问题在 vfs/驱动层 |

**附带确认（照片）：** 5 张照片横跨 10:32:13→10:36:30，面板 `time=10s idle=3s`
完全不变，`PC 0s p0 0/0` 无进展、`UFS requests=0`，面板自述行
"an IRQ-off hard lock stops refresh" —— 心跳线程已死，页面是冻结帧，
所以"手机没变化"不等于"没刷进去"（v481 md5 已 MATCH）。

### 10.16 v483：历史区 6 → 10 行，`IOFindBSDRoot()` 摊开成 11 步（2026-11-30 11:08）

v482 的照片给出两条硬事实：`stage:` 停在 `bsd_init: v482 ir in` 且没有 `out`（楔死在
`IOFindBSDRoot()` 内部）；`time=10s idle=3s`（进入后正好 3 秒停摆，与函数开头那个 3 秒的
`waitForMatchingService(gIOBSD)` 吻合）。要定位到具体语句，6 行历史不够用，所以这版先改面板容量，
再一次性插 11 个探针 —— **一轮拍照就能读出停点**，不用一次只加一条。

三处改动：

1) `kits/g0245d/BootProgressCore.h`

```c
#define BP_HISTORY 10          /* was 6 */

static void bp_copy(char *out, const char *in) {
  unsigned n = 0;
  while (n < BP_COLS-1 && in[n]) { out[n] = in[n]; ++n; }
  /* bsd_init_kprintf 传的是以 "\n" 结尾的字面量；渲染器把任何不可打印字节画成 '?'，
     所以历史区每行末尾那个 '?' 就是换行 —— 不是文本被截断。 */
  while (n && (out[n-1] == '\n' || out[n-1] == '\r')) { --n; }
  out[n] = 0;
}
```

2) `kits/g0245d/BootProgress.c`：历史区占 6-15 行，原来固定画在 12-15 的 4 行 PC 采样让位。

```c
  if (BP_HISTORY <= 6) {   /* 本板 PC 采样恒为 "PC 0s p0 0/0"，留着只占行 */
    ... line(12+i, ...) ...
  }
  bar(16, " Kernel console ...", 0xffffff00, BP_BAR_SECTION);
```

**回退办法**：`BP_HISTORY` 改回 6，PC 采样行自动回来（代码没删，只是条件为假）。

3) `iokit/bsddev/IOKitBSDInit.cpp`：`g0245d_trace()` 走的是直绘 console，v480 quiet 之后
照片上已经看不到它，因此探针一律改用 `boot_progress_stage()`：

```cpp
/* 声明必须放在 "kern_return_t" 整行之上 */
extern "C" void boot_progress_stage(const char *text);

kern_return_t
IOFindBSDRoot( char * rootName, unsigned int rootNameSize, dev_t * root, u_int32_t * oflags )
{
    ...
```

★ 坑：`kern_return_t` 独占一行在函数名上方，把声明插到 `IOFindBSDRoot(` 之前会编译成
`kern_return_t extern "C" void ...` ⇒ `error: expected unqualified-id`（v483 首次构建就栽在这）。
构建脚本里已用正则归一化，可反复执行。

11 个探针与判读（照片上**最后出现的那条 = 停点**）：

| 探针 | 代码位置 | 停在它的含义 |
|---|---|---|
| `fbr1 svc` | `serviceMatching(gIOResourcesKey)` 之前 | 进入函数后立刻死，怪异，先看是不是 stage 本身的问题 |
| `fbr2 iobsd wait` | 3 秒 `waitForMatchingService` 之前 | 卡在等待里 ⇒ 超时唤醒路径死了（定时器/线程唤醒） |
| `fbr3 waited` | 3 秒等待之后 | 等待正常返回，死在紧随的 `OSDataAllocation`（kalloc 睡墙） |
| `fbr4 str ok` | 临时路径缓冲分配成功 | — |
| `fbr5 chosen` | `/chosen` 处理完、进入 `didRam` 块之前 | 死在 `/chosen` 属性处理 |
| `fbr6 pool` | 8 MB 永久池分配之前 | — |
| `fbr7 pool ok` | 池子拿到并对齐 | 池子分配失败（`g0245d_va==0`）时不会有这一条 |
| `fbr8 copy` | 1.4 MB 根镜像 `memcpy` 之前 | **最多疑**：池子落在 physmap 之外时，写用户/未映射 VA 会变成异常死循环，整机不再刷新，正好是"IRQ-off hard lock"的样子 |
| `fbr9 mdev` | `mdevadd()` 之前 | — |
| `fbr10 md0` | `strlcpy(rdBootVar,"md0")` 之后 | — |
| `fbr11 exit` | `iofrootx:` 之后（`setRootMedia` 前） | 已过内存盘，检查返回后的 `mountroot` 路径 |

配套构建脚本：`docs/bringup/build-scripts/ubuntu/run-v483-local.sh`
（gate 串 `fbr11 exit`，gate D 用 `strings kernel.macho | grep -cF` 校验 11 个串全在）。
