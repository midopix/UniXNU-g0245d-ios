# 官网其他机型仓库里有什么能用的（2026-12-16  surveyed）

来源：unixnu.com 的机型索引 + 各机型仓库。结论先说：**有三样能直接用，其中一样是同一颗
SoC、同一个系统版本的移植，进度已经到 SpringBoard。**

## 1. `midopix/UniXNU-msm8996-common` → `dts/msm8996.dtsi` ★★★★★

我们自己仓库里就有一份 380 行的 SoC 描述，转自 mainline Linux
`arch/arm64/boot/dts/qcom/msm8996.dtsi`，并且**与 G0245D stock board.dtb 交叉核对过**。
上一轮我说"本机没有 msm8996.dtsi"，是漏看了自己的仓库。

它一次性填掉了 v815 常数表里的 6 个 `[todo]`：

| 项 | 值 | 备注 |
|---|---|---|
| GIC | distributor `0x09bc0000` (64 KiB) + redistributor `0x09c00000` (1 MiB, stride `0x40000`) | **GICv3**，不是 v2；上游 XNU 只有 GICv2 |
| timer | PPI 27 | armv8 secure-phys |
| 控制台 | `blsp2_uart2` @ `0x75b0000`，SPI 114 | 板子本来就有调试串口 |
| 触摸总线 | `blsp2_i2c6` @ `0x75ba000`，SPI 106 | 注释写 Synaptics DSX @ 0x20 |
| USB3 | wrapper `0x6af8800` (irq 180)，DWC3 core `0x6a00000` (irq 181) | |
| 显示 | mdss `0x900000`、mdp `0x901000`、dsi0 `0x994000`、dsi phy `0x994400`、DSI PLL `0x994800` | MDP5，不是 DPU |
| 时钟 | gcc `0x300000`、mmcc `0x8c0000`、kryocc `0x6400000` | 外设驱动都要先开时钟 |

剩下仍缺的只有两个：**PMIC**（PM8994/PMI8994，msm8996.dtsi 里没有节点，一般靠 SPMI/USID 探测）
和 **TLMM GPIO**（pin 表在 stock DTS 或 UEFI 侧 DT 里）。

矛盾点也记下来：触摸芯片两个来源说法不一 —— dtsi 注释是 Synaptics DSX @ `0x20`，
本板 panel 文件写 FocalTech ft8716。FT8716 本身就是触摸 IC，可能是同一颗的不同叫法，
也可能有两个硬件变种，上机时 `0x20` 和 `0x38` 各读一次 ID 即可定案。

## 2. `Yuanchu000I/UniXUN-g0345d`（格力 G3）★★★★★

同 **MSM8996**、同 **iOS 16.5 / 20F66 / Darwin 22**，768 个文件，分支
`device/g0345d-ios16.5`。它的 `docs/status.md` 写着：

- **V223–V227**：`SpringBoard`、`backboardd`、`containermanagerd`、`lsd`、`keybagd`、
  `notifyd`、`amfid`、`configd` 同时运行，**0 个 SIGTRAP/ABRT/SEGV，15 个活进程**；
- `IOSurfaceRoot` 扫描（cap = 512）与 **1080×1920 RGB24 帧缓冲 CPU blit** 实机验证；
- 根文件系统是 **RAM 上的 MockFS v3 / CPG**，13 个 20F66 donor kext 预链接。

也就是说：**我们路线图上的 M1→M3，他们已经走完了**；我们现在卡的 exec copyout，他们那一版
把整段 exec 做成了 `0x90`–`0x106` 的探针序列（`exec-copyout.patch`、`exec-handoff.patch`、
`post-load-exec.patch`、`exec-return.patch`、`exec-tail.patch`），并且已经有
"return to user" 与 "first user sync" 的探针 —— 说明他们确实回到了用户态。

可直接借的东西：

| 路径 | 内容 | 用途 |
|---|---|---|
| `components/Blsp8996/BlspI2c.cpp` (7 KB) + `Blsp8996Regs.h` | BLSP I2C 驱动 | 触摸总线，同 SoC 直接可用 |
| `components/NativeUfs8996/` | 和我们那份同源 | 对表用 |
| `components/Adreno530/NativeAdreno530.cpp` + `Adreno530Regs.h` | Adreno 530 内核驱动 | **用户已定：GPU 走 NativeMetal**，内核侧就用这份 |
| `components/ArmDTPlatform/`、`ArmCpu/` | ADT 平台层 | 机器层对表 |
| `diagnostics/ios16-20F66-v227/patches/xnu/` | 46+ 补丁：`msm8996-machine-layer`、`enable-native-providers`、`architectural-timer-entry`、`mockfs-*`（intermediate-lookup / statfs / typed-allocation / memory-device-width / test-file）、`cpg-backing-gate`、`cpg-reserved-backing`、`amfi-*` | 直接对表，尤其 **MockFS v3 + CPG** |
| `docs/bringup/usb-ep0-v115-20261129.md` | EP0 `SetEpConfig` 卡在 `DALEPENA=0`，USB2 PHY bit 8 在 Start 后仍为 0 | 省我们一次踩坑 |

**最重要的一条战略判断**：我们的根是 v290 时代的 mockfs（`bsd_init.c:1106` 那句
`require_rootauth = FALSE /* mockfs has no seal */` 就是它的痕迹），而他们是 **MockFS v3 / CPG**。
如果 exec 的 EFAULT 本质是"根文件系统提供的内存语义不满足 exec 的期望"，那么换 v3 比在旧
mockfs 上修 pmap 更省力。这条要在 M1 的第一轮验证里就试着排除。

## 3. giulia（一加 Ace 5，SM8650）★★

官方文档里的 `scripts/debug_terminal.py` 与 `scripts/debug-terminal.cmd`：CDC 日志采集、
有界诊断命令、按主题导出、**GSC1 帧缓冲解码**（最高 1264×2780 RGB565）。工具是主机侧的，
设备端必须实现同一套协议 —— 我们板子没有，所以现在只能当"以后有 USB 了照抄协议"的参考。
文档也明说："修改 USB ID 本身不提供协议兼容性。"

## 4. 其他机型

机型索引里 200+ 个代号，绝大多数是 SM8xxx/MTK/Exynos，硬件代差太大。真正同代（msm8996）
的只有 g0245d 自己和 g0345d。官方维护的 sheng（SM8550）离我们最远。

## 5. 本轮动作

1. `g0245d_plat.h` 用 msm8996.dtsi 填掉 6 个 TODO（v816），只剩 PMIC / TLMM / 触摸 IRQ；
2. 驱动表加一行 `gpu`（Adreno 530 @0xb00000, irq 300；SMMU @0xb40000），注释写明
   **内核侧 NativeAdreno530、用户态 NativeMetal**；
3. 把 `BlspI2c.cpp` + `Blsp8996Regs.h` 存到本地备查（下一步做 I2C 时直接改）；
4. 下一步：把 v227 的 `mockfs-*` / `cpg-*` 补丁与我们的 mockfs 对表，判断是否整体换 v3。
