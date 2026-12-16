/*
 * g0245d_plat.h -- G0245D 平台常数表（v815 起）
 *
 * 目的：把"到跟前再找"的东西提前固定成一份可核对的表。每个常数都必须有出处，
 * 没有出处的写 G0245D_TODO 并注明去哪儿取 —— 禁止猜地址，猜出来的地址会在
 * 真正使能时把内核打到别的寄存器上，比缺一个驱动更难查。
 *
 * 出处标记：
 *   [dts]  dts/g0245d.dts（本机）
 *   [ufs]  drivers/NativeUfs8996/Ufs8996Regs.h（本机，源自 CAF msm-3.18）
 *   [pnl]  dts/panel-ft8716.txt（解自 stock QFIL board.dtb 的 mdss 节点）
 *   [todo] 尚无出处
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
#define G0245D_PANEL_BPP      24u            /* [pnl] rgb888, rgb_swap_rgb */
#define G0245D_PANEL_LANES    4u
#define G0245D_PANEL_FPS      60u
#define G0245D_PANEL_PCLK_HZ  134558000ull   /* [pnl] 1148*1954*60 */
#define G0245D_PANEL_DSICLK_HZ 100919000ull  /* [pnl] pclk*3/4 lanes */
/* porches [pnl] */
#define G0245D_PANEL_HFP 32u
#define G0245D_PANEL_HBP 32u
#define G0245D_PANEL_HPW 4u
#define G0245D_PANEL_VFP 16u
#define G0245D_PANEL_VBP 16u
#define G0245D_PANEL_VPW 2u
/* 背光 [pnl] */
#define G0245D_BL_MIN 1u
#define G0245D_BL_MAX 0x3b9u

/* ---- UFS 2.0（ufshc + QMP PHY） ----------------------------------- */
/* [ufs] ufshc@624000, reg 0x2500, GIC SPI 265; ufsphy@627000, reg 0xda8 */
#define G0245D_UFS_PHYS     0x624000ull
#define G0245D_UFS_SIZE     0x2500ull
#define G0245D_UFS_IRQ      265u
#define G0245D_UFSPHY_PHYS  0x627000ull
#define G0245D_UFSPHY_SIZE  0xda8ull

/* ---- I2C（触摸走 blsp2_i2c6） ------------------------------------- */
/* [dts] Stage 3 备注提到 &blsp2_i2c6，但没有给出 reg；[todo] 从 msm8996.dtsi 取 */
#define G0245D_I2C6_PHYS    G0245D_TODO
#define G0245D_I2C6_IRQ     G0245D_TODO
#define G0245D_TOUCH_IRQ    G0245D_TODO     /* [todo] 触摸中断线，靠 GPIO 表 */

/* ---- 中断控制器 / GPIO / PMIC / USB3 ------------------------------ */
/* [todo] 以下四组本机都没有出处，等 msm8996.dtsi 或 UEFI 侧 DT 带过来再填 */
#define G0245D_GICD_PHYS    G0245D_TODO
#define G0245D_GICC_PHYS    G0245D_TODO
#define G0245D_GIC_MAX_IRQ  0u
#define G0245D_TLMM_PHYS    G0245D_TODO
#define G0245D_PMIC_PHYS    G0245D_TODO
#define G0245D_USB3_PHYS    G0245D_TODO
#define G0245D_USB3_IRQ     G0245D_TODO

/* ---- 驱动位图（和 g0245d_drv.c 里的顺序一致） ---------------------- */
#define G0245D_DRV_FB     (1u << 0)
#define G0245D_DRV_UFS    (1u << 1)
#define G0245D_DRV_GIC    (1u << 2)
#define G0245D_DRV_I2C    (1u << 3)
#define G0245D_DRV_TOUCH  (1u << 4)
#define G0245D_DRV_USB    (1u << 5)
#define G0245D_DRV_PMIC   (1u << 6)
#define G0245D_DRV_GPIO   (1u << 7)

#endif /* _G0245D_PLAT_H_ */
