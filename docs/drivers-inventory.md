# 驱动家底与本轮补的空缺（v815）

一句话：**"缺"的不是白纸，绝大多数已经有了地基，缺的是最后一层接线。** 本轮把所有缺口先落成
可编译、可调用、会如实报告状态的骨架，等到对应里程碑只填表和逻辑，不再从零开始。

## 1. 已经有地基的（之前的评估说它们"为零"，是错的）

| 子系统 | 实际家底 | 我上一轮的说法 | 更正 |
|---|---|---|---|
| UFS 2.0 | `dev-v668/drivers/NativeUfs8996`：**2,257 行** kext，`IOPlatformDevice` provider，UIC 层（DME link start/reset）+ UTRL 传输层，寄存器表来自 CAF msm-3.18；`Info.plist` 齐全 | "3 个文件的探针" | 探针只是内核侧的读数，驱动本体在这边，缺的是**装进 payload + IOKit 匹配** |
| 面板 | `dts/panel-ft8716.txt`：FocalTech ft8716 1080×1920，60 fps，24 bpp，4 lanes；18 包 on 序列、2 包 off 序列、porch、背光范围全部解码自 stock board.dtb | 未提 | 面板初始化不需要再猜 |
| 显示内存 | `dts/g0245d.dts`：`framebuffer@83401000`，0x23ff000（约 36 MB） | 未提 | 帧缓冲窗口是已知的 |
| 设备树 | `dts/g0245d.dts` 已注明三段路线：Stage 2 = `&ufshc &ufsphy`，Stage 3 = `&dsi0 &mdp &blsp2_i2c6` | 未提 | 硬件分期本来就写在注释里 |

## 2. 真正为零的（本轮补骨架）

| 子系统 | 现状 | 缺的东西 |
|---|---|---|
| 中断控制器 | 零 | GICD/GICC 基址（本机 dts 里没有 gic 节点）、寄存器布局、IRQ 分发 |
| I2C | 零 | `blsp2_i2c6` 基址、时钟/电源域、FIFO 时序 |
| GPIO（TLMM） | 零 | TLMM 基址、pin 表（触摸中断线要用） |
| 触摸 | 零 | ft8716 走 i2c6 + 一条中断；上电时序、坐标上报 |
| PMIC | 零 | PM8994 基址、charger/LDO 通路 |
| USB3（DWC3） | 零 | DWC3 基址、PHY、CDC 端点（M4 的日志通道） |

## 3. 本轮新增的东西

### `osfmk/arm/g0245d_plat.h`

平台常数表，每个常量都标了出处：

- `[dts]` / `[ufs]` / `[pnl]`：有出处，直接用
- `[todo]`：**没有出处的写 0，并注明去哪儿取**

这条规矩是硬的：猜出来的基址会在使能那一刻把内核写到别的寄存器上，比缺一个驱动更难查。

已知的真实值：帧缓冲 `0x83401000`/`0x23ff000`；UFS 控制器 `0x624000`/`0x2500`、
IRQ 265；UFS PHY `0x627000`/`0xda8`；面板 1080×1920、4 lanes、pixel clock 134.558 MHz、
DSI clock 100.919 MHz。
未知的：GICD/GICC、TLMM、PMIC、USB3、i2c6 —— 全部 `G0245D_TODO`。

### `osfmk/arm/g0245d_drv.c`

八个入口（fb / ufs / gic / i2c / touch / usb / pmic / gpio），统一返回码：

```
0 ok      1 noreg（常数表还是 TODO）   2 noimpl（地址有了，逻辑没写）   3 nohw
```

`g0245d_drv_probe_all()` 跑一轮，返回"已就绪位图"——**现在应当是 `0x00000001`（只有 fb）**，
每补一个子系统这个数就变大。这就是"补到哪儿了"的可观测进度，不用凭感觉。

`g0245d_drv_report()` 把它变成板面上一行 `D00000001`，等有调用时机就接上去。

文件里**没有任何 MMIO 访问**，所以进内核也不改变启动行为。

### 构建验证

```
kernel.macho 56,385,536 B  md5 447457d26599fb2cfe1aaeb21602a9a6   error: 0 条
llvm-nm 里可见：_g0245d_drv_probe_all / _g0245d_drv_report /
                _g0245d_fb_init / _g0245d_ufs_init / _g0245d_gic_init
boot.img 41,783,296 B  md5 bf0bc3bf90d0a3771addc5dff39c107b
```

`osfmk/conf/files.arm64` 加了一行 `osfmk/arm/g0245d_drv.c standard`（备份
`/home/myth/files.arm64.v815.bak`）。入口都带 `__attribute__((used))` 并挂在一张 keepalive
表上——v809 踩过"没有调用者被 strip 掉、改了等于没改"的坑。

## 4. 每个子系统到"可用"就差这几步

| 子系统 | 下一步 | 需要的输入 | 里程碑 |
|---|---|---|---|
| UFS | 把 kext 装进 payload，用 `IOPlatformDevice` 匹配 `ufshc`，先只读 CAP/VER | 无（常数齐） | M4 |
| 面板/显示 | 打开 DSI+MDP，跑 18 包 on 序列，再做双缓冲 | DSI0/MDP5 基址 `[todo]` | M3 |
| 中断 | GIC 初始化 + 定时器中断投递 | GICD/GICC 基址 `[todo]` | M2 |
| I2C | blsp2_i2c6 初始化，读触摸 ID | i2c6 基址、时钟 `[todo]` | M3 |
| 触摸 | ft8716 上电 + 中断 + 坐标 | 上一条 + GPIO 表 | M3 |
| USB | DWC3 初始化，暴露 CDC | DWC3 基址 `[todo]` | M4 |
| PMIC | 电量/充电读取 | PM8994 基址 `[todo]` | M5 |

`[todo]` 那些基址只有两个来源：`msm8996.dtsi`（本机没有这个文件）或 UEFI 侧 DT
（`uefi-g0245d` 仓）。拿到之后改 `g0245d_plat.h` 一行，不需要动骨架结构。

## 5. 为什么现在补而不是"到跟前再说"

1. **形状先定下来**，后面每一轮只是在固定位置填一个地址、加一段寄存器序列，不会每轮重新设计；
2. **进度可量化**：`D` 掩码从 `00000001` 一路涨到 `11111111`，不用每次问我"到哪了"；
3. **防止返工**：现在就知道 UFS kext 已经 2,257 行，就不会有人再去内核里重写一份。
