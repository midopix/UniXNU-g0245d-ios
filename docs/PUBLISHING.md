# 公开仓约定（发布清洁化）

> 中文摘要：本仓是**纯源码**发布仓。设备序列号、个人路径、Apple/OEM 二进制一律不进仓。
> 2026-12-07 对**工作树**做了完整脱敏：151 个文件里的构建机主目录换成 `$HOME`、
> 设备序列号换成 `$G0245D_SERIAL`（`scripts/desensitize.py`，纯模式匹配、幂等）。
>
> **2026-12-13：历史已全部重写。** 光清工作树不够——旧路径和序列号仍留在
> 2026-12-07 之前的提交里。当天用 `git filter-repo` 重写了全部 160 个提交：
>
> ```sh
> git filter-repo --force \
>   --replace-text replacements.txt \
>   --mailmap mailmap.txt
> ```
>
> `replacements.txt` 把构建机的家目录、WSL 挂载的 Windows 用户目录、Windows 风格
> 同名路径、设备序列号、主机名，分别替换成 `$HOME` / `<win-workdir>` /
> `<SERIAL>` / `<host>`（模式见下面的自检脚本）；
> `mailmap.txt` 把历史里的个人邮箱统一成 `@users.noreply.github.com`。
> 重写后用 `git rev-list main | xargs git grep` 逐提交复扫六类模式，命中数全部为 0，
> 且在 HEAD 上跑 `check-public-safety.py` 通过。
>
> **后果：所有提交哈希都变了。** 旧的 clone 必须重新拉取——
> `git fetch --force && git reset --hard origin/main`，或干脆重新 clone。
> 旧历史保留在重写前的本地镜像里，不对外发布。
>
> **同日删库重建。** 重写后旧对象在 GitHub 侧仍可能按哈希直连取到，直到服务端 GC。
> 为此把仓库整体删除后以同名重建，再把重写后的历史推上去——新库与旧库没有任何共享对象，
> 连不可达对象也不存在。重建后复扫六类模式仍全为 0，`check-public-safety.py` 通过。

## 一、脱敏约定

| 信息 | 仓内形态 | 使用方式 |
|---|---|---|
| 设备序列号 | `G0245D_SERIAL` 环境变量 / `<SERIAL>` 占位符 | 刷机前 `export G0245D_SERIAL=<你的序列号>` |
| 工程根路径 | 脚本相对定位 `$(cd "$(dirname "$0")/../../.." && pwd)` | clone 到任意目录都能跑 |
| 个人 home | `$HOME` | 标准 shell 变量 |
| chip-id | `G0245D_CHIP_ID` 环境变量 / `<CHIP-ID>` | `export G0245D_CHIP_ID=<你的chip-id>` |

刷机脚本（如 `scripts/linux/flash-arm.sh`）在 `G0245D_SERIAL` 未设置时会拒绝操作，
不会误刷到别的设备——这是刻意的安全设计。

## 二、仓内不含什么（合规红线）

- **Apple 固件二进制**：kernelcache / IPSW / 系统卷（`out/ipsw/`）——受版权保护，仅本地保留。
- **OEM 固件镜像**：QFIL 的 aboot / tz / modem / NON-HLOS 等——`proprietary-files.txt`
  只记录**哈希和路径清单**，实体由使用者自行从官方渠道获取并校验。
- **原始刷机照片**、个人绝对路径、设备序列号、设备种子。

## 三、发布前自检

每次提交前跑：

```sh
python3 scripts/linux/check-public-safety.py
```

它检查五类问题：设备序列号（S+12位数字模式）、个人绝对路径（`/home/<user>/`）、
WSL 挂载的 Windows 用户目录（`/mnt/<drive>/Users/<user>/`）、16 位数字 chip-id、
以及 >2MB 的非文本文件（防止固件误入）。退出码非 0 即禁止发布。占位写法
（`<user>`、`...`）和全同数字串（日志里的 `0000000000000000`）不算命中。

## 四、完整复现仍需的材料

源码仓本身不足以构建固件。需要：
1. 按 `docs/pitfalls.md` 在用户目录准备工具链（clang/lld/sdk fakeroot 等）；
2. 按 `proprietary-files.txt` 准备厂商 DXE 固件（否则 `SPMI.inf is not found`）；
3. 按 `board.toml` 的 pin 获取 XNU feeds / kernelcache / DeviceTree（本地缓存在
   `unixnu-src/out/`，不进 git）。

这些材料的获取与校验流程见 `docs/xnu-materials.md`。

## 五、已知问题：Porting record CI 一直是红的

`Device documentation` workflow（`.github/workflows/porting-record.yml`）自
2026-11-27 起每次运行都失败，原因只有一个：

```
porting record: device: unknown component NativeUfs8996
```

官方 `UniXNU` 仓的 `components.toml` 没有注册 MSM8996 的 UFS 组件，而本仓
`board.toml` 的 `[components].include` 里写了 `NativeUfs8996`。

- **不能简单删掉它**：`configs/g0245d_defconfig` 的 `CONFIG_XNU_EXTRA_LD_ARCHIVES`
  force-load `build/native-ufs-8996/libNativeUfs8996.a`，`bsd_init` 的探针直接调用
  `ufs8996_ver` / `ufs8996_uic_*`，去掉 archive 会以 `symbol(s) not found` 链接失败。
- **没有绕过开关**：`scripts/porting-record.py` 的 `validate()` 有
  `allow_custom_components` 参数，但 `check` 路径上硬编码为 `False`。
- **解决路径**：在上游 `UniXNU/components.toml` 注册一个 MSM8996 UFS transport 组件。
  在此之前这条 workflow 保持红，属已知状态；它不影响 `sync-devices.py` 对仓库的
  发现与官网收录（那是读 `board.toml` + `porting.toml`，不读 CI 结论）。

本地复现 CI 的判断可以这样跑（`BASE` 换成推送前的 HEAD）：

```sh
python3 ../UniXNU/scripts/porting-record.py check --device . --base <prev-head>
```
