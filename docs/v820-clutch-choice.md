# v820 — 死点在 clutch 调度器里选线程

## 照片定案

v819 的第一张照片（5 行大字独占屏幕）读出：

```
P23   S64   E120   L120   A0000
```

`E` 与 `L` 都是 120。`g0245d_es_set` 只有 `g0245d_step()` / `g0245d_live()` 会写，
两者相等就说明**没有第三方踩内存**，120 是仪表自己写进去的。而 120 = 0x78，
全树只有一处：

```c
/* osfmk/kern/sched_clutch.c:2931, sched_clutch_choose_thread() 入口 */
{ extern void g0245d_live(unsigned int, const char *);
  g0245d_live(0x78, "dq ch"); }
```

下一台阶是 `sched_prim.c:3838` 的 `g0245d_live(0x79, "blk")`（121），从来没被记到。

## 结论改写

| 旧判断 | 现在 |
|---|---|
| 卡在 `load_init_program` 的 `copyout` EFAULT | 不是。`A0000` 说明一次 abort 都没取过 |
| 卡在 exec 前一步 | 更靠前：连调度器选线程都没走完 |
| `E120` 是内存被写坏 | 不是，是 `sched_clutch_choose_thread()` 的编号 |

这颗内核跑到**第一次真正选线程**就停住了。这也解释了为什么 execve 计数、abort 计数
全是 0 —— 它根本没走到那里。

## 这一版改了两处

1. `sched_clutch_choose_thread()` 里插 5 个台阶：
   `0x7a hq`（早退判据之后）、`0x7b sel`（选 boundq 判定之后）、
   `0x7c rmv`（进 remove 之前）、`0x7d rmved`（remove 返回后）、
   `0x7e got`（dequeue 之后、return 之前），即 122–126。
2. 板子第 2 行从 `S(相位计数)` 换成 `U(clutch 选线程调用次数)`：
   `U` 在涨 = 调度器还在转（活锁/反复选不到线程）；`U` 不动 = 死在这段里。

相位计数是二阶指标，现在要回答的是"调度器到底还转不转"，选线程次数更直接。

## 一个显示缺陷（已观察）

两张照片里第 5 行（y 1536..1900，A 行）都有明显的横向抖动/网点，其余四行干净。
说明面板最下面那条的刷新或取景有固定问题。`A` 现在恒为 0000 影响不大，
但以后要靠它认 PC 的话，得把 A 行挪到上面。

## 产物

```
kernel.macho     56,389,632 B  md5 0458dc2729e903e3c9ea1133eddd1ccc
                               sha256 ed9059a089ed058338ab57f9cf433b540f27653ed93cb644058ee107e86538ab
kernel.macho.v820              md5 3569e3f1fce96f70f017eea1f7799f88
boot.img         41,783,296 B  md5 d25340a344a7b540818288b7d04a6806
```

`error:` 0 行。2026-12-17 13:11:35 由看门狗刷入并重启
（`Sending OKAY 0.911s / Writing OKAY 0.287s`）。
