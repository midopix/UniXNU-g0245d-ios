# Ubuntu 本机构建脚本（2026-11-28）

这组脚本是 **11-28 晚在这台 Ubuntu 机器上实际跑通** 的版本（本机从 v405 追平到最新），
与同目录上一级 `run-vNNN.sh`（Windows/WSL 路径）不同。所有 PATH / strip / board.toml 坑
都已固化进脚本，可直接重跑。

## 前置（一次性，本机已落地）

1. runtime overlay：build script 4 处 `<obj>.o_CFLAGS_ADD` + interlock 放宽
   （`python3 apply_bp_cflags.py <runtime>/scripts/build-xnu-4k-baseline.sh`，幂等）
2. `patch-xnu-entry-probe-g0245d-mmu-adapt.patch`（CPACR 偏移 +0x68/+0x6c）应用到
   runtime 与 tree 的 `scripts/patch-xnu-entry-probe.py`
3. boot-progress kit 11 文件 → `tree/kits/g0245d/`；`.config` 加 `CONFIG_XNU_BOOT_PROGRESS=y`
4. `xcrun` shim（`xcrun ar` → GNU ar）在 `~/.workbuddy/binaries/gitlocal/bin/`
5. 最小 UEFI 目录 `/home/myth/uefi-min/.../FrameBufferSerialPortLib/Font.h`（panic screen 必需）

详见私有仓 `UBUNTU-LOCAL-REBUILD.md`。

## 构建

```bash
bash run-v456bp-local.sh 2>&1 | tee /tmp/build-v456bp.log   # boot-progress 基线
bash run-v457prb-local.sh 2>&1 | tee /tmp/build-v457prb.log  # panic screen
bash run-v458prb-local.sh 2>&1 | tee /tmp/build-v458prb.log  # stage4 reset
bash run-v472dash-local.sh 2>&1 | tee /tmp/build-v472dash.log # DASH-v1 仪表盘（当前主线）
```

> `run-v472dash-local.sh` 需要 DASH 版 `arm_init.c`（本目录 `arm_init.c.dash-v1-bak`
> 即改好的源码副本），换机时 copy 回
> `out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work/osfmk/arm/arm_init.c` 再跑。
> 版本号接续 Windows 侧 v471 全局递增（不是按机器分 lineage）。

## 本机 PATH 铁律（已写进各脚本）

- `gitlocal/bin` 必须打头：提供 dtc + 系统 clang 21 + xcrun shim
- 工具链 clang 是坏 shim（指向 `/opt/unixnu-linux`），不能进 PATH 打头
- **必须 export `UNIXNU_TOOLCHAIN`**：payload.py 据此选 cctools strip，否则 GNU strip 不认 Mach-O
- 探针渲染器用系统 clang（工具链 clang 的 `-fptrauth-function-pointer-type-discrimination`
  对 `aarch64-none-elf` 目标非法）

## 已验证产物 md5

| 版本 | boot.img md5 |
|---|---|
| v456bp | `ffbbe68cf007de4150f12824ad395241` |
| v457prb | `405475c439407f46f4ec7ce12a976bf6` |
| v458prb | `8f0f765eeebe0cd9ffc15fe0831d064c` |
| v472dash | `a75256b24f88ab2be982754f4bb7ba94` |

md5 与 Windows 侧不同属正常（bsd_init.c lineage 差异，功能等价）。
