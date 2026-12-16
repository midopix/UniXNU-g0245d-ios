/*
 * g0245d_plat.h -- G0245D 平台常数表（v816 起：用 msm8996.dtsi 填掉大部分 TODO）
 *
 * 出处标记：
 *   [dtsi] UniXNU-msm8996-common 的 dts/msm8996.dtsi（转自 mainline Linux
 *          arch/arm64/boot/dts/qcom/msm8996.dtsi，并与 G0245D stock board.dtb 交叉核对）
 *   [dts]  本板 dts/g0245d.dts
 *   [ufs]  drivers/NativeUfs8996/Ufs8996Regs.h（CAF msm-3.18）
 *   [pnl]  dts/panel-ft8716.txt（stock QFIL board.dtb 解码）
 *   [todo] 仍无出处
 *
 * 规矩不变：没有出处的写 G0245D_TODO，不许猜。
 */

#ifndef _G0245D_PLAT_H_
#define _G0245D_PLAT_H_

#define G0245D_TODO 0ull

/* ---- 帧缓冲 / 面板 ------------------------------------------------ */
/* [dts] reserved-memory/splash_region: framebuffer@83401000, 0x23ff000 */
#define G0245D_FB_PHYS        0x83401000ull
#define G0245D_FB_SIZE        0x23ff000ull
#define G0245D_PANEL_W        1080u          /* [pnl] 1080x1920 */
#define G0245D_PANEL_H        1920u
#define G0245D_PANEL_BPP      24u            /* [pnl] rgb888 */
#define G0245D_PANEL_LANES    4u
#define G0245D_PANEL_FPS      60u
#define G0245D_PANEL_PCLK_HZ  134558000ull   /* [pnl] 1148*1954*60 */
#define G0245D_PANEL_DSICLK_HZ 100919000ull  /* [pnl] pclk*3/4 lanes */
#define G0245D_PANEL_HFP 32u
#define G0245D_PANEL_HBP 32u
#define G0245D_PANEL_HPW 4u
#define G0245D_PANEL_VFP 16u
#define G0245D_PANEL_VBP 16u
#define G0245D_PANEL_VPW 2u
#define G0245D_BL_MIN 1u
#define G0245D_BL_MAX 0x3b9u

/* ---- 显示子系统 MDP5 + DSI0 --------------------------------------- */
/* [dtsi] mdss@900000 / mdp@901000 / dsi0@994000 / dsi0-phy@994400 */
#define G0245D_MDSS_PHYS      0x900000ull
#define G0245D_MDSS_SIZE      0x1000ull
#define G0245D_MDSS_IRQ       83u
#define G0245D_VBIF_PHYS      0x9b0000ull
#define G0245D_MDP_PHYS       0x901000ull
#define G0245D_MDP_SIZE       0x90000ull
#define G0245D_DSI0_PHYS      0x994000ull
#define G0245D_DSI0_SIZE      0x400ull
#define G0245D_DSIPHY_PHYS    0x994400ull
#define G0245D_DSIPLL_PHYS    0x994800ull

/* ---- UFS 2.0 ------------------------------------------------------ */
/* [ufs]/[dtsi] ufshc@624000 0x2500 IRQ 265; phy@627000 */
#define G0245D_UFS_PHYS     0x624000ull
#define G0245D_UFS_SIZE     0x2500ull
#define G0245D_UFS_IRQ      265u
#define G0245D_UFSPHY_PHYS  0x627000ull
#define G0245D_UFSPHY_SIZE  0x1000ull

/* ---- 中断控制器：GICv3（不是 v2） --------------------------------- */
/* [dtsi] distributor 0x9bc0000 (64 KiB) + redistributor 0x9c00000 (1 MiB,
 * 单 region, stride 0x40000)。mainline 用 3-cell specifier。 */
#define G0245D_GICD_PHYS    0x09bc0000ull
#define G0245D_GICD_SIZE    0x10000ull
#define G0245D_GICR_PHYS    0x09c00000ull
#define G0245D_GICR_SIZE    0x100000ull
#define G0245D_GICR_STRIDE  0x40000ull
#define G0245D_GIC_MAX_IRQ  512u
#define G0245D_TIMER_IRQ    27u       /* [dtsi] armv8 timer PPI 27 (sec-phys) */
#define G0245D_IRQ_TYPE_SPI 0u        /* [dtsi] <0 n 4> 形式 = SPI */

/* ---- BLSP 串行总线 ------------------------------------------------ */
/* [dtsi] 控制台 = blsp2_uart2 @0x75b0000（SPI 114）
 *        触摸   = blsp2_i2c6  @0x75ba000（SPI 106） */
#define G0245D_UART2_PHYS   0x75b0000ull
#define G0245D_UART2_SIZE   0x1000ull
#define G0245D_UART2_IRQ    114u
#define G0245D_CONSOLE_BAUD 115200u
#define G0245D_I2C6_PHYS    0x75ba000ull
#define G0245D_I2C6_SIZE    0x1000ull
#define G0245D_I2C6_IRQ     106u

/* 触摸控制器地址：两个来源不一致，上机再定
 *   [dtsi] 注释写 "touch = blsp2_i2c6, Synaptics DSX @ 0x20"
 *   [pnl]  panel 文件写 "FocalTech ft8716"
 * FT8716 本身就是触摸 IC，所以两种说法可能是同一颗芯片的不同叫法，
 * 也可能板子有两个变种。探测时两个地址都读：0x20（DSX）、0x38（FT）。 */
#define G0245D_TOUCH_ADDR_DSX 0x20u
#define G0245D_TOUCH_ADDR_FT  0x38u
#define G0245D_TOUCH_IRQ    G0245D_TODO   /* [todo] 中断线走 GPIO，pin 表还没有 */

/* ---- USB3 (DWC3) -------------------------------------------------- */
/* [dtsi] qcom,dwc3 wrapper @0x6af8800 (irq 180/347/133/243)，
 *        snps,dwc3 core @0x6a00000 0x10000 (irq 181) */
#define G0245D_USB3_PHYS    0x6af8800ull
#define G0245D_USB3_SIZE    0x400ull
#define G0245D_USB3_IRQ     180u
#define G0245D_DWC3_PHYS    0x6a00000ull
#define G0245D_DWC3_SIZE    0x10000ull
#define G0245D_DWC3_IRQ     181u

/* ---- 时钟控制器（外设驱动都要先开时钟） ---------------------------- */
/* [dtsi] gcc@300000 0x90000, mmcc@8c0000 0xb000, kryocc@6400000 */
#define G0245D_GCC_PHYS     0x300000ull
#define G0245D_GCC_SIZE     0x90000ull
#define G0245D_MMCC_PHYS    0x8c0000ull
#define G0245D_MMCC_SIZE    0xb000ull

/* ---- GPU：Adreno 530 + SMMU --------------------------------------- */
/* [dtsi] gpu@b00000 0x3f000 (irq 300)；adreno-smmu@b40000 0x10000
 * (global irq 334/329/330, #iommu-cells = <1>)。
 *
 * 路线由用户定：**内核侧用 NativeAdreno530，用户态走 NativeMetal**。
 * 兄弟机型 G0345D 已经有 diagnostics/ios16-20F66/components/Adreno530/
 * {NativeAdreno530.cpp, Adreno530Regs.h} 可以直接借。上游的 Adreno740/
 * AdrenoMetal 组件只覆盖 A7xx，A5xx 必须自己一份。 */
#define G0245D_GPU_PHYS     0xb00000ull
#define G0245D_GPU_SIZE     0x3f000ull
#define G0245D_GPU_IRQ      300u
#define G0245D_SMMU_PHYS    0xb40000ull
#define G0245D_SMMU_SIZE    0x10000ull
#define G0245D_SMMU_IRQ0    334u
#define G0245D_GPU_STACK_NATIVE_METAL 1u

/* ---- 仍然缺的两个 ------------------------------------------------ */
/* [todo] PMIC（PM8994/PMI8994）与 TLMM GPIO 在 msm8996.dtsi 里都没有节点。
 * PMIC 地址通常靠 SPMI/USID 探测；GPIO 表要靠 stock DTS 或 UEFI 侧 DT。 */
#define G0245D_PMIC_PHYS    G0245D_TODO
#define G0245D_TLMM_PHYS    G0245D_TODO

/* ---- 驱动位图 ------------------------------------------------------ */
#define G0245D_DRV_FB     (1u << 0)
#define G0245D_DRV_UFS    (1u << 1)
#define G0245D_DRV_GIC    (1u << 2)
#define G0245D_DRV_I2C    (1u << 3)
#define G0245D_DRV_TOUCH  (1u << 4)
#define G0245D_DRV_USB    (1u << 5)
#define G0245D_DRV_PMIC   (1u << 6)
#define G0245D_DRV_GPIO   (1u << 7)
#define G0245D_DRV_GPU    (1u << 8)

#endif /* _G0245D_PLAT_H_ */
