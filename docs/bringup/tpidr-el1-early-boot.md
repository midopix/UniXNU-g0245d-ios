# XNU/arm64 early boot: TPIDR_EL1 空指针导致 Data Abort 的定位与统一兜底

> 面向 XNU bring-up 的通用排障记录。设备标识、本机路径、私有仓链接均已去除。

## 症状

早期启动阶段，BootProgress 面板停在固定点，内核反复打印同一组异常：

```
esr = 0x96000005    ec = 0x25    far = 0x1c8 / 0x1d0
```

- `EC=0x25` = Data Abort from a lower EL (same level)，`0x96000005` 的 bit[6]=0 表示
  translation fault on read，RRW 位指示用户/内核态。
- `far` 是一个**很小的常数**（`0x1c8`、`0x1d0`），不是合法虚拟地址 —— 典型的
  `[NULL + struct_offset]` 解引用。

## 定位方法

用对应版本的 `kernel.macho` 做符号化：

```bash
llvm-addr2line -e kernel.macho -f -C <pc-from-panel>
llvm-objdump  -d --start-address=<pc-0x20> --stop-address=<pc+0x20> kernel.macho
```

两版卡点分别落在：

```
ml_get_timebase+4:
    mrs  x8, TPIDR_EL1          ; current_thread()
    ldr  x9, [x8, #0x1c8]       ; ← fault, 0x1c8 = machine.CpuDatap->cpu_base_timebase

get_preemption_level+4:   // 地址随 ASLR/版本变化，以符号名为准
    mrs  x8, TPIDR_EL1
    ldr  w0, [x8, #0x1d0]       ; ← fault, 0x1d0 = machine.preemption_count
```

两条路径都先读 `TPIDR_EL1` 再解引用固定偏移，且 `far` 恰等于该偏移 ——
说明**问题不在某个函数，而在 TPIDR_EL1 此时是 0**。

## 根因

arm64 上 XNU 用 `TPIDR_EL1` 保存当前线程指针（`current_thread()` 直接读它）。
早期启动代码路径会执行 `msr TPIDR_EL1, xzr` 清零该寄存器，此后、在第一个合法线程被
装载进 TPIDR_EL1 **之前**，任何 TLS accessor 都会拿到 NULL：

```c
thread_t th = current_thread();          // == NULL
th->machine.CpuDatap->cpu_base_timebase; // [NULL + 0x1c8] → Data Abort
```

此时 `getCpuDatap()` / `get_preemption_level()` / `lck_ticket_lock()` 等任一 consumer
都可能先被踩到，表现为"卡点随版本漂移"。

## 为什么逐函数 guard 是打地鼠

连续三个版本分别给不同 consumer 加 NULL 判断：

1. `ml_get_timebase()` 判 TPIDR_EL1==0 → 返回 `ml_get_hwclock()`；
2. `get_preemption_level_for_thread()` 判 `thread==NULL` → 返回 0；
3. `lck_ticket_lock()` 也可能踩到 —— 只要 TPIDR_EL1 仍是 0，下一个 accessor 继续崩。

每修一个，卡点就跳到下一个。这类 bug 的正确修法是**在源头统一恢复**，而不是枚举消费者。

## 方案 A：异常入口统一兜底（推荐）

在同步异常入口 `sleh_synchronous_sp1()` 的最前面，检查并在必要时重装当前线程：

```c
void sleh_synchronous_sp1(arm_context_t *context, uint32_t esr, vm_offset_t far)
{
    {
        unsigned long long tp;
        __asm__ volatile("mrs %0, TPIDR_EL1" : "=r"(tp));
        if (__builtin_expect(tp == 0ull, 0)) {
            thread_t th = (thread_t)0;
            for (int i = 0; i < MAX_CPUS; i++) {
                cpu_data_t *cd =
                    (cpu_data_t *)CpuDataEntries[i].cpu_data_vaddr;
                if (cd != NULL && cd->cpu_active_thread != (thread_t)0) {
                    th = cd->cpu_active_thread;
                    break;
                }
            }
            if (th != (thread_t)0)
                machine_set_current_thread(th);   // 写回 TPIDR_EL1
        }
    }
    /* ...原有异常处理继续... */
}
```

原理：遍历各 CPU 的 `CpuDataEntries[]`，取第一个非空 `cpu_active_thread`，用
`machine_set_current_thread()` 把它装进 TPIDR_EL1。异常处理照常返回后，故障指令
重执行，此时 `current_thread()` 已有效，Data Abort 消失。

要点：

- 这段必须放在入口**任何 C 代码触碰 current_thread() 之前**；
- 用 `CpuDataEntries[].cpu_data_vaddr` 而不是直接取 `__builtin_thread_pointer()`（后者已是 NULL）；
- 遍历找 active thread 只用于 early boot 兜底，稳态下不会进入该分支。

## 校验

构建产物里放可检索的标记串，便于现场确认新内核生效：

```bash
strings -a kernel.macho | grep -cF 'tpidr guard'      # 异常入口兜底
strings -a kernel.macho | grep -cF 'preempt guard'    # 逐函数 guard（保留）
```

真机面板上打点（本例的 `vNNN` 标记）能确认执行到了哪一步：
若异常卡点的 `pc`/`far` 不再是上述地址/偏移，说明兜底生效。

## 适用范围

本文结论针对 XNU 20F66 / arm64 的 early-boot 阶段。其它版本偏移可能不同，
定位手法（addr2line + 反汇编 + 看 `far` 是否为常数偏移）通用。
