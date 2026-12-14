#!/usr/bin/env python3
"""v781: instrument the IOKit storage chain at the root-mount boundary.

Symptoms: boot passes AMFI and stops at
    panic("Failed to mount root device")   (IOKitBSDInit.cpp, wait loop)
The panic only says "nothing matched".  It does not say whether

    (a) our UFS IOBlockStorageDevice never started,
    (b) it started but IOBlockStorageDriver never published an IOMedia,
    (c) a media exists but the partition scheme / APFS never attached,
    (d) APFS attached but the required boot-uuid volume is missing.

v781 paints four counters on the fixed board rows (47/49/51) right before
the wait and again right before the panic:

    row 47  md<IOMedia> bd<IOBlockStorageDevice> dr<IOBlockStorageDriver> gs<IOGUIDPartitionScheme>
    row 49  rd<reads> wr<writes> rf<read fails> wf<write fails> bl<blocks>
    row 51  first 60 chars of the serialized matching dictionary

Counters come from the driver itself (g0245d_blk_*), so "rd" is the honest
answer to "did anything ever touch the device after the publish".
"""
import os as _os
BASE = _os.environ.get("G0245D_BASE", "/home/unixnu")

import os
import re
import sys

WORK = BASE + "/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work"
ARM = os.path.join(WORK, "osfmk/arm/arm_init.c")
BSD = os.path.join(WORK, "iokit/bsddev/IOKitBSDInit.cpp")
UFS = BASE + "/dev-v668/drivers/NativeUfs8996/NativeUfs8996.cpp"


def read(p):
    with open(p, "r", encoding="utf-8", errors="surrogateescape") as f:
        return f.read()


def write(p, s):
    with open(p, "w", encoding="utf-8", errors="surrogateescape", newline="\n") as f:
        f.write(s)


# ---------------------------------------------------------------- 1. arm_init
s = read(ARM)

anchor = """/* g0245d v774: one labelled 64-bit value onto one fixed board row."""
assert anchor in s, "arm_init anchor missing"

if "g0245d_pin_text" not in s:
    helper = '''/* g0245d v781: arbitrary short text onto one fixed board row.
 *
 * The storage bring-up needs a dictionary dump, not a number, and the panic
 * message is clipped to 24 columns by debug.c.  Same row geometry as
 * g0245d_pin_val(): row = 1 + idx * 2.
 */
G0245D_NOSSP void
g0245d_pin_text(unsigned int idx, const char *text)
{
	if (text != 0) {
		g0245d_pin_draw(idx, text);
	}
}

'''
    s = s.replace(anchor, helper + anchor, 1)
    write(ARM, s)
    print("arm_init.c: added g0245d_pin_text")
else:
    print("arm_init.c: g0245d_pin_text already present")

# ---------------------------------------------------------------- 2. driver
d = read(UFS)
old_decl = """static volatile uint32_t ufsblock_reads;
static volatile uint32_t ufsblock_failures;
static volatile uint32_t ufsblock_writes;
static volatile uint32_t ufsblock_write_failures;
static volatile uint32_t ufsblock_blocks;"""
new_decl = """/* g0245d v781: the same counters, published for the kernel's board rows so
 * a photo taken at the root-mount panic shows whether anything ever read
 * from the device after the media was published. */
extern "C" {
extern volatile uint32_t g0245d_blk_reads;
extern volatile uint32_t g0245d_blk_writes;
extern volatile uint32_t g0245d_blk_rdfail;
extern volatile uint32_t g0245d_blk_wrfail;
extern volatile uint32_t g0245d_blk_blocks;
}
volatile uint32_t g0245d_blk_reads;
volatile uint32_t g0245d_blk_writes;
volatile uint32_t g0245d_blk_rdfail;
volatile uint32_t g0245d_blk_wrfail;
volatile uint32_t g0245d_blk_blocks;
#define ufsblock_reads          g0245d_blk_reads
#define ufsblock_writes         g0245d_blk_writes
#define ufsblock_failures       g0245d_blk_rdfail
#define ufsblock_write_failures g0245d_blk_wrfail
#define ufsblock_blocks         g0245d_blk_blocks"""

if "g0245d_blk_reads" not in d:
    assert old_decl in d, "driver counter block missing"
    d = d.replace(old_decl, new_decl, 1)
    write(UFS, d)
    print("NativeUfs8996.cpp: counters exported")
else:
    print("NativeUfs8996.cpp: counters already exported")

# ---------------------------------------------------------------- 3. BSD init
s = read(BSD)

if "g0245d_count_class" not in s:
    hook_anchor = """IOFindBSDRoot( char * rootName, unsigned int rootNameSize,
    dev_t * root, u_int32_t * oflags )
{"""
    assert hook_anchor in s, "IOFindBSDRoot definition missing"

    helper = '''/* g0245d v781: how far did the storage chain get?
 *
 * "Failed to mount root device" is thrown by the wait below and says only
 * that nothing matched.  Counting the registry classes separates the four
 * possible stops:
 *
 *   md 0                -> no media at all: our IOBlockStorageDevice never
 *                          produced one (IOBlockStorageDriver did not attach)
 *   md>0, dr 0          -> media exists without a block driver: impossible,
 *                          kept as a sanity check
 *   md>0, gs 0          -> media exists but the GPT/APFS schemes never probed
 *   gs>0, md>0, panic   -> schemes published, APFS still did not hand back a
 *                          volume with the required boot-uuid
 *
 * Reads/writes are the driver's own counters: if rd is still 1 after the
 * whole boot, nothing ever asked the device for a sector past the GPT probe.
 */
static int
g0245d_count_class(const char *cls)
{
	int n = 0;
	OSDictionary *m = IOService::serviceMatching(cls);
	OSIterator *it;

	if (!m) {
		return -1;
	}
	it = IOService::getMatchingServices(m);
	if (it) {
		IOService *svc;
		while ((svc = OSDynamicCast(IOService, it->getNextObject())) != NULL) {
			n++;
		}
		it->release();
	}
	m->release();
	return n;
}

static void
g0245d_rootdiag(OSDictionary *matching)
{
	extern void g0245d_pin_text(unsigned int, const char *);
	extern volatile unsigned int g0245d_blk_reads;
	extern volatile unsigned int g0245d_blk_writes;
	extern volatile unsigned int g0245d_blk_rdfail;
	extern volatile unsigned int g0245d_blk_wrfail;
	extern volatile unsigned int g0245d_blk_blocks;
	char buf[72];

	snprintf(buf, sizeof(buf), "781 md%d bd%d dr%d gs%d vo%d",
	    g0245d_count_class("IOMedia"),
	    g0245d_count_class("IOBlockStorageDevice"),
	    g0245d_count_class("IOBlockStorageDriver"),
	    g0245d_count_class("IOGUIDPartitionScheme"),
	    g0245d_count_class("AppleAPFSVolume"));
	g0245d_pin_text(23, buf);

	snprintf(buf, sizeof(buf), "781 rd%u wr%u rf%u wf%u bl%u",
	    (unsigned int)g0245d_blk_reads, (unsigned int)g0245d_blk_writes,
	    (unsigned int)g0245d_blk_rdfail, (unsigned int)g0245d_blk_wrfail,
	    (unsigned int)g0245d_blk_blocks);
	g0245d_pin_text(24, buf);

	buf[0] = 0;
	if (matching) {
		OSSerialize *ser = OSSerialize::withCapacity(8);
		if (ser) {
			if (matching->serialize(ser) && ser->text()) {
				snprintf(buf, sizeof(buf), "%s", ser->text());
			}
			ser->release();
		}
	}
	if (buf[0] == 0) {
		snprintf(buf, sizeof(buf), "781 matching NULL");
	}
	g0245d_pin_text(25, buf);
}

'''
    s = s.replace(hook_anchor, helper + hook_anchor, 1)

    # call site 1: just before the wait loop
    wait_anchor = """	{ extern void g0245d_trace(const char *);
	  g0245d_trace("v281 fbr waiting"); }
	do {"""
    assert wait_anchor in s, "wait anchor missing"
    s = s.replace(wait_anchor,
                  """	g0245d_rootdiag(matching);
	{ extern void g0245d_trace(const char *);
	  g0245d_trace("v281 fbr waiting"); }
	do {""", 1)

    # call site 2: final state, right before the panic
    panic_anchor = """#elif XNU_TARGET_OS_IOS
			panic("Failed to mount root device");"""
    assert panic_anchor in s, "panic anchor missing"
    s = s.replace(panic_anchor,
                  """#elif XNU_TARGET_OS_IOS
			g0245d_rootdiag(matching);
			panic("Failed to mount root device");""", 1)

    write(BSD, s)
    print("IOKitBSDInit.cpp: rootdiag installed (2 call sites)")
else:
    print("IOKitBSDInit.cpp: rootdiag already installed")
