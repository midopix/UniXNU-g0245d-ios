# 从 G0345D 抄什么、以及"像苹果手机一样能用"的完整计划

2026-12-16。两份内容：上半是**抄的结果**（有实测数据），下半是**到"日常可用"的完整排期**。

---

# 一、抄的结果：22 个补丁，1 个能直接用，3 个关键修正我们早就有

## 1.1 实测

把 `Yuanchu000I/UniXUN-g0345d`（分支 `device/g0345d-ios16.5`）`diagnostics/ios16-20F66-v227/patches/xnu/`
里 216 个补丁中与我们有交集的 22 个，逐个 `git apply --check` 到我们的 `xnu-work`：

```
tree HEAD aca3bea，dirty 146 个文件（我们自己的 v7xx/v8xx 插桩）

OK      0001-xnu8796-msm8996-machine-layer.patch          （10,658 B）
FAIL    mockfs-*  / cpg-*  / exec-*  / amfi-*  / timer-entry  共 21 个
```

失败原因清一色是"上下文对不上"：那些 hunk 落在我们**自己也改过**的位置
（`kern_exec.c` 的 exec 段、`mockfs_vfsops.c` 的 mountroot、`memdev.c` 的 ioctl 表、
`start.s` 的异常入口）。**这不是他们的问题，是我们两边的插桩互相挤掉了上下文。**

结论：**这些补丁不能当补丁用，只能当教材用。**

## 1.2 但最要紧的三个修正，我们树里已经有了

把三个最小的 mockfs 补丁摊开对照我们的代码：

| 他们的补丁 | 我们的现状 | 结论 |
|---|---|---|
| `mockfs-typed-allocation`：`kalloc_type(struct mockfs_fsnode, …)` 而不是 `kalloc_type(mockfs_fsnode_t, …)` | `mockfs_fsnode.c:91` 已经是 `struct mockfs_fsnode` | **已有** |
| `mockfs-intermediate-lookup`：`(op == LOOKUP \|\| !(cnp->cn_flags & ISLASTCN)) && type == MOCKFS_ROOT` | `mockfs_vnops.c:191` 已经是这个条件 | **已有** |
| `mockfs-memory-device-width`：64 位内核不能用 32 位 `mi_base` 做直映射 | `mockfs_vfsops.c` 里已经是 `!mi_phys && (sizeof(uintptr_t) == sizeof(uint32_t))` | **已有** |

也就是说，mockfs 这条线我们和他们**已经同源同修**。ocx 那条"换 MockFS v3 也许能绕过 exec EFAULT"的
设想需要修正：我们的 mockfs 并不落后，落差不在文件系统层。

## 1.3 真正的落差在哪儿

从 `cpg-backing-gate.patch` 能看清他们的结构：

- 他们的根是 **`N4KROOT` v2 镜像**（magic `N4KROOT` + version 2），由块设备上的镜像挂载；
- **CPG**（compressed page graph）只是**后备存储**：新增 `DKIOCGETN4KCPGINFO` ioctl，
  报告 `logical_bytes` / `backing_bytes`，`n4k_v2_mount_limit()` 用 `backing_bytes` 做上限校验，
  并且要求"CPG 的 logical 必须与块设备 logical 完全相等"。

我们树里**已经有 `n4k_v2_*` 这套**（`mockfs_vfsops.c` 里就有 `n4k_v2_u32(raw_header + 8) == 2`），
所以缺的是三样，按重要性：

1. **`DKIOCGETN4KCPGINFO` 那条 ioctl + `n4k_v2_mount_limit()`**（约 50 行，可整段移植，不依赖他们的插桩）；
2. **machine layer 补丁**（唯一能直接 apply 的那个，10.6 KB）：他们的 `g0345d_*` 机器层骨架，
   把符号名换成 `g0245d_*` 即可；
3. **exec 段的探针**（`0x90`–`0x106`）：不是修复，是"看清卡在哪一级"的仪表，值得照抄编号表。

## 1.4 这一轮实际动了什么

- 把 `BlspI2c.cpp` + `Blsp8996Regs.h`（BLSP I2C 驱动）和 `msm8996.dtsi` 存进仓库 `reference/`；
- `g0245d_plat.h` 用 dtsi 填掉 6 个地址（v816）；
- 驱动表加 `gpu`（Adreno530 + SMMU），路线定为**内核 NativeAdreno530、用户态 NativeMetal**；
- 下一版（v817）要做的第一件事：把 `DKIOCGETN4KCPGINFO` + `n4k_v2_mount_limit()` 移植过来。

---

# 二、到"完全像苹果手机一样可以使用"的完整计划

先把这个目标拆成可验收的东西。"像苹果手机"不是一句形容词，是十一件事。

## 2.1 十一级台阶（每级都有过/不过）

| 级 | 目标 | 过关标准（可测） | 现状 |
|---|---|---|---|
| **P0 观测** | 不拍屏也能看见内核 | USB 或串口能 stream 日志；一版刷机 ≤2 分钟 | 90%（差 USB/串口） |
| **P1 进用户态** | `launchd` 真的跑起来 | pid 1 存活，屏幕打出用户态第一条标记，无 panic | **当前，35%** |
| **P2 系统服务** | 起 backboardd / SpringBoard | SpringBoard 不在 launchd 里反复重启；`ps` 能看到 ≥10 个进程 | 0% |
| **P3 能看能点** | 显示 + 触摸 | 60 fps 无撕裂；单指拖动跟手；亮度可调；息屏/唤醒正常 | 显示 15%，触摸 0% |
| **P4 能存** | 真 UFS + 磁盘根 | 断电重启后 `/var/mobile` 里的文件还在；能装/删 App | 存储驱动 40%，文件系统 0% |
| **P5 能供电** | PMIC + 电量 + 充电 | 电量百分比准确；插电充电；低电正常关机不丢数据 | 0% |
| **P6 能出声** | 音频 | 扬声器放音乐；音量键生效；录音 3 秒可回放 | 0% |
| **P7 能上网** | Wi-Fi | 连上 WPA2 热点，Safari 打开网页 | 0%（PCIe 通路未验证） |
| **P8 界面流畅** | GPU / Metal | 主屏滑动不掉帧；能跑一个 3D 场景 | 0%（NativeMetal 未接） |
| **P9 能拍能感** | 相机 + 传感器 | 后摄预览出图；重力/光线读数正确 | 0% |
| **P10 应用** | 常用 App | 侧载 3 个常用 App 并能正常使用 | 0% |
| **P11 日常** | 连续可用 | 连续 7 天不崩；崩溃能自动恢复；能无线更新 | 0% |

"完全像苹果手机"= P11 通过。**P0–P4 是地基，P5–P9 是外设，P10–P11 才是"日常"。**

## 2.2 每一级要做什么（关键动作，不写空话）

**P1（现在）**：把 `DKIOCGETN4KCPGINFO` + `n4k_v2_mount_limit` 移植进来；用 `0x90`–`0x106` 编号表
把 exec 每级打成屏上数字；如果 exec 仍 EFAULT，就在同一处对照他们的 machine layer，
看 `copyout` 之前的 `vm_map_switch(get_task_map(task))` 之后 pmap 是否真的切了。

**P2**：donor kext 预链接（他们 13 个 20F66 kext）；`IOKitBSDInit` 之后的匹配链；
`launchd` 需要的 mach 服务端口（bootstrap port）；`amfi` 就绪（他们有 `amfi-context/order/readiness` 三个补丁）。

**P3**：MDP5 + DSI0 上电序列（我们已有 18 包 on 序列）；双缓冲 + 脏区；触摸走 `blsp2_i2c6`
（`BlspI2c.cpp` 已备），两个候选地址 `0x20`/`0x38` 都读；中断先轮询。

**P4**：`NativeUfs8996`（2,257 行）从"UIC link start + UTRL"推进到真读写；GPT/LUN 解析；
`N4KROOT` v2 镜像放到 UFS 上；Data 分区挂载。

**P5**：PMIC 地址还没有（msm8996.dtsi 里没有节点），要先从 stock DTS/SPMI 探测；充电曲线、
电量计、热区。

**P6**：音频要 I2S/TDM + codec（WCD9335 一类）+ 时钟域，属于"全套新写"。

**P7**：PCIe0 先枚举，然后 BHI/BHIE → QMI（giulia 的经验：他们停在 firmware-ready 前的 QMP open）。

**P8**：NativeAdreno530（G0345D 有现成）+ NativeMetal 用户态；先要 SMMU 上下文。

**P9**：CSI/ISP 是最重的一块（相机在 iOS 里依赖 AppleCameraInterface）；传感器走 I2C + 中断。

**P10**：iOS App 要签名。侧载可行（自签 + `amfi` 开发模式），App Store 不可行（需要 Apple ID 服务端校验）。

**P11**：崩溃内核（XNU 的 panic log 落盘）、看门狗、A/B 分区式更新。

## 2.3 明确做不到的（现在就说清楚，免得白花时间）

| 期望 | 现实 |
|---|---|
| App Store 下载 App | **做不到**。需要 Apple 服务端校验 + 设备证明链，不是内核层能解决的 |
| iCloud 登录 / 查找我的 iPhone | **做不到**，同上（要 Apple 服务器信任这台设备） |
| Apple Pay / 面容 ID 支付 | **做不到**（Secure Enclave 是另一颗芯片，硬件层面就没有） |
| Netflix 等 DRM 视频 | **做不到**（FairPlay 需要 Apple 授权链） |
| 蜂窝通话/短信 | **极难**。要 modem 固件 + QMI + 运营商认证，giulia 也没做成 |
| 指纹解锁 | 可能。指纹传感器走 SPI（我们 dtsi 里就有 `spi@7579000`），但匹配/存储要自己做 |

**"像苹果手机一样"的诚实定义**：一台能开机、能触控、能听歌、能上网、能拍照、能装自己签名的 App、
连续一周不崩的机器。**不是**一台能登录 Apple ID 的 iPhone。这个区别必须写在目标里，否则永远"没达成"。

## 2.4 排期（单人，以 G0345D 为参照）

| 阶段 | 乐观 | 现实 | 关键风险 |
|---|---|---|---|
| P0 观测 | 1 周 | 2–3 周 | USB PHY（他们的 EP0 也卡过） |
| P1 进用户态 | 2 周 | 3–5 周 | exec 的 EFAULT 若属结构性（4K/16K），翻倍 |
| P2 系统服务 | 3 周 | 6–8 周 | donor kext 依赖链 |
| P3 显示+触摸 | 4 周 | 2–3 月 | 触摸是从零（全树 0 行） |
| P4 存储 | 6 周 | 2–3 月 | UFS 传输层 + GPT |
| P5 电源 | 4 周 | 2 月 | PMIC 地址还得先找 |
| P6 音频 | 6 周 | 3 月 | codec + 时钟 |
| P7 Wi-Fi | 8 周 | 3–4 月 | PCIe + 固件下载链 |
| P8 GPU | 6 周 | 3 月 | SMMU + Metal 用户态 |
| P9 相机 | 8 周 | 3–4 月 | ISP 最重 |
| P10 应用 | 3 周 | 1–2 月 | 签名/侧载 |
| P11 日常 | 6 周 | 3 月 | 稳定性靠熬 |

**串起来现实估计：18–24 个月**（单人、每周 20 小时以上）。如果能持续借用 G0345D 的成果
（他们已经过 P1–P3），**P1–P3 可以压到 3 个月以内**，整体 12–15 个月。

## 2.5 接下来四周的具体安排

| 周 | 动作 | 交付 |
|---|---|---|
| 第 1 周 | 移植 `DKIOCGETN4KCPGINFO` + `n4k_v2_mount_limit`；exec 段 0x90–0x106 编号上屏 | v817/v818 + 屏上数字 |
| 第 2 周 | 按屏上数字定位 exec 停在哪；对照 machine layer 补丁 | 一页"停在哪一行"的结论 |
| 第 3 周 | 修 exec；若 EFAULT 与 pmap 有关，做 `pmap_enter`+memcpy 对照 | launchd 起来/不起来的明确结论 |
| 第 4 周 | 若 launchd 起来：donor kext 预链接 + backboardd；若没起来：转 P0，先做 USB 日志通道 | P2 起点，或一条不再拍屏的日志通路 |
