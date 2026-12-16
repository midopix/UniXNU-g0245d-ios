/*
 * g0245d_drv.c -- 六个子系统驱动的骨架（v815 起）
 *
 * 这里没有任何 MMIO 访问。每个子系统先落一个"形状正确、可以被调用、会如实
 * 报告自己缺什么"的入口，等到对应里程碑再做三件事：
 *   1) 把 g0245d_plat.h 里对应的 G0245D_TODO 换成有出处的地址；
 *   2) 在 *_init() 里打开时钟/电源，做一次只读的 ID 探测；
 *   3) 把 *_probe() 的返回值接到板面，用和现在一样的方式验证。
 *
 * 入口全部 __attribute__((used))，因为本文件目前没有调用者，不加会被链接器
 * 连同字符串一起 strip 掉（v809 上踩过这个坑：改了代码但屏幕没变化）。
 */

#include "g0245d_plat.h"

typedef unsigned int       g0245d_u32;
typedef unsigned long long g0245d_u64;

extern void kprintf(const char *fmt, ...);
extern void g0245d_trace(const char *s);

/* 返回值约定，方便板面上一眼看出卡在哪一类原因 */
#define G0245D_OK          0
#define G0245D_E_NOREG     1   /* 常数表里还是 G0245D_TODO */
#define G0245D_E_NOIMPL    2   /* 地址有了，驱动逻辑还没写 */
#define G0245D_E_NOHW      3   /* 探测到寄存器但没有设备应答 */

#define G0245D_USED __attribute__((used))

static const char *
g0245d_rc_name(int rc)
{
	switch (rc) {
	case G0245D_OK:      return "ok";
	case G0245D_E_NOREG: return "noreg";
	case G0245D_E_NOIMPL: return "noimpl";
	case G0245D_E_NOHW:  return "nohw";
	default:             return "?";
	}
}

/* ------------------------------------------------------------------ */
/* 显示：面板初始化序列                                              */
/* ------------------------------------------------------------------ */

/*
 * [pnl] stock QFIL board.dtb 的 qcom,mdss-dsi-on-command 解码结果，18 个包。
 * 格式 [dtype][payload...]，前 4 个包带了 wait：sleep-out 120 ms、WRCTRLD 1 ms、
 * display-on 5 ms。这一段等 MDP/DSI 驱动做起来时直接用，不需要再去翻 dtb。
 */
static const g0245d_u32 g0245d_panel_on[18][6] = {
	/* dtype, p0, p1, p2, p3, wait_ms */
	{ 0x39, 0x11, 0x00, 0x00, 0x00, 120 },  /* sleep out */
	{ 0x15, 0x53, 0x2c, 0x00, 0x00, 1   },  /* WRCTRLD */
	{ 0x05, 0x29, 0x00, 0x00, 0x00, 5   },  /* display on */
	{ 0x15, 0x55, 0x01, 0x00, 0x00, 0   },  /* CABC on */
	{ 0x15, 0x00, 0x00, 0x00, 0x00, 0   },
	{ 0x39, 0xff, 0x87, 0x16, 0x01, 0   },  /* mfr unlock */
	{ 0x15, 0x00, 0x80, 0x00, 0x00, 0   },
	{ 0x39, 0xff, 0x87, 0x16, 0x00, 0   },
	{ 0x15, 0x00, 0xb0, 0x00, 0x00, 0   },
	{ 0x15, 0xca, 0x03, 0x00, 0x00, 0   },
	{ 0x15, 0x00, 0xb2, 0x00, 0x00, 0   },
	{ 0x15, 0xca, 0x04, 0x00, 0x00, 0   },
	{ 0x15, 0x00, 0xb5, 0x00, 0x00, 0   },
	{ 0x15, 0xca, 0x03, 0x00, 0x00, 0   },
	{ 0x15, 0x00, 0x00, 0x00, 0x00, 0   },
	{ 0x39, 0xff, 0x00, 0x00, 0x00, 0   },  /* mfr lock */
	{ 0x15, 0x00, 0x80, 0x00, 0x00, 0   },
	{ 0x39, 0xff, 0x00, 0x00, 0x00, 0   },
};

static const g0245d_u32 g0245d_panel_off[2][5] = {
	{ 0x05, 0x28, 0x00, 0x00, 16 },         /* display off */
	{ 0x05, 0x10, 0x00, 0x00, 80 },         /* sleep in */
};

/*
 * 现在能做的：把帧缓冲的物理窗口和面板时序记下来，供 M3 的刷新循环用。
 * 还差：DSI/MDP 的寄存器基址（[todo]）、时钟与电源域（[todo]）。
 */
int G0245D_USED
g0245d_fb_init(void)
{
	kprintf("g0245d fb: %ux%u %ubpp %u lanes, fb phys 0x%llx size 0x%llx\n",
	    (g0245d_u32)G0245D_PANEL_W, (g0245d_u32)G0245D_PANEL_H,
	    (g0245d_u32)G0245D_PANEL_BPP, (g0245d_u32)G0245D_PANEL_LANES,
	    (g0245d_u64)G0245D_FB_PHYS, (g0245d_u64)G0245D_FB_SIZE);
	return G0245D_OK;   /* 现在只有"写像素"，就绪；刷新时序归 M3 */
}

/* ------------------------------------------------------------------ */
/* UFS：控制器 + PHY 已经在 dts/NativeUfs8996 里有真实常数            */
/* ------------------------------------------------------------------ */

int G0245D_USED
g0245d_ufs_init(void)
{
	if (G0245D_UFS_PHYS == G0245D_TODO || G0245D_UFSPHY_PHYS == G0245D_TODO) {
		return G0245D_E_NOREG;
	}
	/* 只读探测的做法已经在 bsd_init.c 的 v386/v394 里跑通过：
	 * ml_io_map(0x624000, 0x1000) 之后读 CAP/VER/HCPID。
	 * 这里不做，是因为 kext 版本（drivers/NativeUfs8996，95 KB）已经是
	 * 完整实现，缺的是"装进 payload 并让 IOKit 匹配到"，不是再写一份。 */
	return G0245D_E_NOIMPL;
}

/* ------------------------------------------------------------------ */
/* 中断控制器：M2 的第一道门                                          */
/* ------------------------------------------------------------------ */

int G0245D_USED
g0245d_gic_init(void)
{
	if (G0245D_GICD_PHYS == G0245D_TODO || G0245D_GICR_PHYS == G0245D_TODO) {
		return G0245D_E_NOREG;
	}
	/* 常数已经齐了（GICv3：distributor 0x9bc0000，redistributor 0x9c00000，
	 * stride 0x40000，PPI 27 给 armv8 timer）。缺的是 XNU 侧的 GICv3 驱动：
	 * 上游 XNU 只有 GICv2 的 arm_gic，v3 要自己写 distributor 使能、
	 * redistributor 的 SGI/PPI 配置和 IRQ 分发。 */
	return G0245D_E_NOIMPL;
}

/* ------------------------------------------------------------------ */
/* I2C / GPIO / 触摸 / PMIC / USB                                     */
/* ------------------------------------------------------------------ */

int G0245D_USED
g0245d_i2c_init(void)
{
	/* blsp2_i2c6 @0x75ba000, SPI 106 —— 触摸挂这条线 */
	if (G0245D_I2C6_PHYS == G0245D_TODO) {
		return G0245D_E_NOREG;
	}
	return G0245D_E_NOIMPL;
}

int G0245D_USED
g0245d_gpio_init(void)
{
	if (G0245D_TLMM_PHYS == G0245D_TODO) {
		return G0245D_E_NOREG;
	}
	return G0245D_E_NOIMPL;
}

int G0245D_USED
g0245d_touch_init(void)
{
	/* 两个来源对触摸芯片说法不一致（Synaptics DSX @0x20 / FocalTech ft8716），
	 * 上机时两个地址各读一次 ID 就能定。中断线还没 pin 表，先留 TODO。 */
	int rc = g0245d_i2c_init();
	if (rc != G0245D_OK) {
		return rc;
	}
	return G0245D_E_NOIMPL;
}

int G0245D_USED
g0245d_gpu_init(void)
{
	if (G0245D_GPU_PHYS == G0245D_TODO) {
		return G0245D_E_NOREG;
	}
	/* 常数齐了（Adreno 530 @0xb00000, irq 300；SMMU @0xb40000）。
	 * 实现分两层：内核侧 NativeAdreno530（借 G0345D 的那份），
	 * 用户态走 NativeMetal。要先把 SMMU 上下文和 GPU 时钟起来。 */
	return G0245D_E_NOIMPL;
}

int G0245D_USED
g0245d_pmic_init(void)
{
	if (G0245D_PMIC_PHYS == G0245D_TODO) {
		return G0245D_E_NOREG;
	}
	return G0245D_E_NOIMPL;
}

int G0245D_USED
g0245d_usb_init(void)
{
	/* M4 的日志通道：DWC3 core @0x6a00000 (irq 181) + wrapper @0x6af8800。
	 * 兄弟机型 G0345D 的 usb-ep0 记录显示 EP0 SetEpConfig 会卡在 DALEPENA=0，
	 * USB2 PHY bit8 在 Start 后仍是 0 —— 这条路要先修 PHY 再谈 CDC。 */
	if (G0245D_USB3_PHYS == G0245D_TODO) {
		return G0245D_E_NOREG;
	}
	return G0245D_E_NOIMPL;
}

/* ------------------------------------------------------------------ */
/* 汇总上报                                                            */
/* ------------------------------------------------------------------ */

struct g0245d_drv_entry {
	const char *name;
	unsigned    bit;
	int       (*init)(void);
};

static const struct g0245d_drv_entry g0245d_drv_table[] = {
	{ "fb",    G0245D_DRV_FB,    g0245d_fb_init    },
	{ "ufs",   G0245D_DRV_UFS,   g0245d_ufs_init   },
	{ "gic",   G0245D_DRV_GIC,   g0245d_gic_init   },
	{ "i2c",   G0245D_DRV_I2C,   g0245d_i2c_init   },
	{ "touch", G0245D_DRV_TOUCH, g0245d_touch_init },
	{ "usb",   G0245D_DRV_USB,   g0245d_usb_init   },
	{ "pmic",  G0245D_DRV_PMIC,  g0245d_pmic_init  },
	{ "gpio",  G0245D_DRV_GPIO,  g0245d_gpio_init  },
	{ "gpu",   G0245D_DRV_GPU,   g0245d_gpu_init   },
};

/*
 * 跑一遍所有骨架，返回"已就绪"的位图。现在应当是 0x01（只有 fb）。
 * 每补一个子系统，这个数会变大 —— 这就是"补到哪儿了"的可观测进度。
 */
unsigned G0245D_USED
g0245d_drv_probe_all(void)
{
	unsigned ready = 0;
	unsigned i;

	for (i = 0; i < sizeof(g0245d_drv_table) / sizeof(g0245d_drv_table[0]); i++) {
		int rc = g0245d_drv_table[i].init();
		if (rc == G0245D_OK) {
			ready |= g0245d_drv_table[i].bit;
		}
		kprintf("g0245d drv %-6s %s\n", g0245d_drv_table[i].name,
		    g0245d_rc_name(rc));
	}
	kprintf("g0245d drv ready mask 0x%08x\n", ready);
	return ready;
}

/* 板面一行：D<mask hex>，和 P/S/N 一样读 */
void G0245D_USED
g0245d_drv_report(void)
{
	static const char hex[] = "0123456789abcdef";
	char buf[12];
	unsigned mask = g0245d_drv_probe_all();
	int i;

	buf[0] = 'D';
	for (i = 0; i < 8; i++) {
		buf[1 + i] = hex[(mask >> (28 - 4 * i)) & 0xf];
	}
	buf[9] = 0;
	g0245d_trace(buf);
}

/* 让链接器别把这个入口丢掉（本文件暂时没有调用者，v809 上踩过 strip 的坑） */
static void (*const g0245d_drv_keepalive[])(void)
    __attribute__((used)) = { g0245d_drv_report };
