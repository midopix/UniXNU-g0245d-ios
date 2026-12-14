#!/usr/bin/env python3
"""v783: make the block path obey SCSI discipline -- the probe path already
does, the block path never did.

v782 board said:  sg1 oc0 st2 is5 db0 l0
  stage 1 (command failed), OCS=0 (transport SUCCESS), doorbell retired,
  SCSI status = 2 = CHECK CONDITION at LBA 0.  The device is refusing
  READ(10) at the SCSI layer.

History already knows this failure mode:
  - v415: READ(10) rejected, sense_key=6 (UNIT ATTENTION) ASC=0x29
    (power-on reset); while a UA is pending every non-REQUEST-SENSE
    command gets CHECK CONDITION.
  - v418: REQUEST SENSE reads and thereby clears the UA.
  - probe path clears IS (write-1-to-clear) after every command;
    ufsblockCommand never did -- every command after the first one
    "completes" instantly on the stale bit.

v783 changes in the block path:
  1. clear IS (UTP_TRANSFER_COMP) after every ufsblockCommand.
  2. capture sense key/ASC/ASCQ (v415 layout: resp UPIU +34) on failure.
  3. on CHECK CONDITION: REQUEST SENSE, small delay, re-issue -- up to 6
     attempts, recording the attempt count.
  4. board row 55 now reads
     782 sg<stage> oc<ocs> st<scsi> sk<key> as<ASC> aq<ASCQ> at<tries> is db l by
  5. grid bytes 27..31 = stage / sk / asc / ascq / attempts.
"""
import os as _os
BASE = _os.environ.get("G0245D_BASE", "/home/unixnu")

import os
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


# ---------------------------------------------------------------- driver
d = read(UFS)

old_decl = """volatile uint32_t g0245d_blk_stage;
volatile uint32_t g0245d_blk_ocs;
volatile uint32_t g0245d_blk_st;
volatile uint32_t g0245d_blk_lba;
volatile uint32_t g0245d_blk_isreg;
volatile uint32_t g0245d_blk_db;
volatile uint32_t g0245d_blk_bytes;"""
new_decl = old_decl + """
volatile uint32_t g0245d_blk_sk;
volatile uint32_t g0245d_blk_asc;
volatile uint32_t g0245d_blk_ascq;
volatile uint32_t g0245d_blk_att;"""
if "g0245d_blk_sk" not in d:
    assert old_decl in d, "v782 decl block missing"
    d = d.replace(old_decl, new_decl, 1)
    print("driver: sense globals added")
else:
    print("driver: sense globals already present")

old_hdr = """extern volatile uint32_t g0245d_blk_isreg;
extern volatile uint32_t g0245d_blk_db;
extern volatile uint32_t g0245d_blk_bytes;
}"""
new_hdr = """extern volatile uint32_t g0245d_blk_isreg;
extern volatile uint32_t g0245d_blk_db;
extern volatile uint32_t g0245d_blk_bytes;
extern volatile uint32_t g0245d_blk_sk;
extern volatile uint32_t g0245d_blk_asc;
extern volatile uint32_t g0245d_blk_ascq;
extern volatile uint32_t g0245d_blk_att;
}"""
if new_hdr not in d:
    assert old_hdr in d, "v782 extern block missing"
    d = d.replace(old_hdr, new_hdr, 1)
    print("driver: sense externs added")
else:
    print("driver: sense externs already present")

old_tail = """  const bool ok = complete && ufsblock_ocs == 0u && ufsblock_status == 0u;
  if (!ok) {
    /* g0245d v782: freeze the failure scene. */
    g0245d_blk_stage = 1u;
    g0245d_blk_ocs = ufsblock_ocs;
    g0245d_blk_st = ufsblock_status;
    g0245d_blk_isreg = isv;
    g0245d_blk_db = dbv;
  }
  return ok;
}"""
new_tail = """  /* g0245d v783: IS is write-1-to-clear.  The probe path clears it after
   * every command; the block path never did, so every command after the
   * first "completed" instantly on the stale bit. */
  v394Write32(base, Ufs8996::REG_IS, Ufs8996::IS_UTP_TRANSFER_COMP);

  const bool ok = complete && ufsblock_ocs == 0u && ufsblock_status == 0u;
  if (!ok) {
    /* g0245d v782: freeze the failure scene. */
    g0245d_blk_stage = 1u;
    g0245d_blk_ocs = ufsblock_ocs;
    g0245d_blk_st = ufsblock_status;
    g0245d_blk_isreg = isv;
    g0245d_blk_db = dbv;
    /* g0245d v783: v415 sense layout -- fixed sense starts at response
     * UPIU offset 34: byte2 = sense key (low nibble), byte12 = ASC,
     * byte13 = ASCQ. */
    {
      volatile uint8_t *ucv2 = ucd;
      g0245d_blk_sk = ucv2[512 + 36] & 0x0fu;
      g0245d_blk_asc = ucv2[512 + 46];
      g0245d_blk_ascq = ucv2[512 + 47];
    }
  }
  return ok;
}

/* g0245d v783: REQUEST SENSE through the same transport context (the v418
 * sequence, bound to the ctx pages).  Reading the sense data clears a
 * pending UNIT ATTENTION / contingent allegiance; without it every later
 * command stays CHECK CONDITION. */
static void ufsblockReqSense(void)
{
  uintptr_t base = g0245d_ufs_ctx_base;
  uint8_t *utrd = g0245d_ufs_ctx_utrd;
  uint8_t *ucd = g0245d_ufs_ctx_ucd;
  volatile uint8_t *u;
  volatile uint32_t *u32;
  volatile uint32_t *prdt;
  const uint64_t data_phys = ufsblock_data_phys();
  unsigned w;

  if (!base || !utrd || !ucd) { return; }
  u32 = reinterpret_cast<volatile uint32_t *>(utrd);
  prdt = reinterpret_cast<volatile uint32_t *>(ucd + 1024);
  for (w = 0; w < 4096u; w++) { utrd[w] = 0; ucd[w] = 0; }

  prdt[0] = (uint32_t)data_phys;
  prdt[1] = (uint32_t)(data_phys >> 32);
  prdt[2] = 0;
  prdt[3] = 18u - 1u;

  u32[0] = 0x05000000u;
  u32[2] = 0x0fu;
  u32[4] = (uint32_t)g0245d_ufs_ctx_ucd_phys;
  u32[5] = (uint32_t)(g0245d_ufs_ctx_ucd_phys >> 32);
  *reinterpret_cast<volatile uint16_t *>(utrd + 24) = 128u;
  *reinterpret_cast<volatile uint16_t *>(utrd + 26) = 128u;
  *reinterpret_cast<volatile uint16_t *>(utrd + 28) = 1u;
  *reinterpret_cast<volatile uint16_t *>(utrd + 30) = 256u;

  u = ucd;
  u[0] = 0x01u; u[1] = 0x40u; u[2] = 0x00u; u[3] = 0x00u;
  u[12] = 0u; u[13] = 0u; u[14] = 0u; u[15] = 18u;
  u[16] = 0x03u; u[20] = 0x12u;   // REQUEST SENSE, allocation 18

  v394Write32(base, Ufs8996::REG_UTRL_BASE_L,
              (uint32_t)g0245d_ufs_ctx_utrd_phys);
  v394Write32(base, Ufs8996::REG_UTRL_BASE_H,
              (uint32_t)(g0245d_ufs_ctx_utrd_phys >> 32));
  v394Write32(base, Ufs8996::REG_UTRL_CLEAR, 1u);
  for (w = 0; w < 100000u; w++) { }
  for (w = 0; w < 100000u; w++) {
    if (v394Read32(base, Ufs8996::REG_HCS) & 1u) { break; }
  }
  v394Write32(base, Ufs8996::REG_UTRL_RUN, 1u);
  v394Write32(base, Ufs8996::REG_UTRL_DB, 1u);
  for (w = 0; w < 1000000u; w++) {
    if (v394Read32(base, Ufs8996::REG_IS) & Ufs8996::IS_UTP_TRANSFER_COMP) {
      break;
    }
  }
  for (w = 0; w < 200000u; w++) {
    if ((v394Read32(base, Ufs8996::REG_UTRL_DB) & 1u) == 0u) { break; }
  }
  v394Write32(base, Ufs8996::REG_IS, Ufs8996::IS_UTP_TRANSFER_COMP);
  {
    volatile uint8_t *ucv = ucd;
    g0245d_blk_sk = ucv[512 + 36] & 0x0fu;
    g0245d_blk_asc = ucv[512 + 46];
    g0245d_blk_ascq = ucv[512 + 47];
  }
}

/* g0245d v783: check-condition retry.  On SCSI CHECK CONDITION, read the
 * sense (clears UA / contingent allegiance), wait, re-issue.  Records the
 * attempt count for the board. */
static bool ufsblockCommandR(const uint8_t *cdb, uint32_t cdb_len,
                             uint32_t bytes, bool isWrite)
{
  unsigned att;
  unsigned delay;

  g0245d_blk_att = 0u;
  for (att = 1u; att <= 6u; att++) {
    g0245d_blk_att = att;
    if (ufsblockCommand(cdb, cdb_len, bytes, isWrite)) {
      return true;
    }
    if (g0245d_blk_st != 2u) { return false; }
    ufsblockReqSense();
    for (delay = 0; delay < 400000u; delay++) { __asm__ volatile("nop"); }
  }
  return false;
}"""
if "ufsblockReqSense" not in d:
    assert old_tail in d, "v782 tail missing"
    d = d.replace(old_tail, new_tail, 1)
    print("driver: IS clear + sense capture + retry installed")
else:
    print("driver: v783 already installed")

for old, new in [
    ("if (!ufsblockCommand(cdb, 10u, blocks * 512u, false)) { return false; }",
     "if (!ufsblockCommandR(cdb, 10u, blocks * 512u, false)) { return false; }"),
    ("return ufsblockCommand(cdb, 10u, blocks * 512u, true);",
     "return ufsblockCommandR(cdb, 10u, blocks * 512u, true);"),
    ("if (!ufsblockCommand(cdb, 10u, 8u, false)) { return 0; }",
     "if (!ufsblockCommandR(cdb, 10u, 8u, false)) { return 0; }"),
]:
    if old in d:
        d = d.replace(old, new, 1)
        print("driver: call site -> CommandR:", old[:44])
    elif new in d:
        print("driver: call site already R:", old[:44])
    else:
        sys.exit("driver: call-site anchor missing: " + old[:60])
write(UFS, d)

# ---------------------------------------------------------------- arm_init grid
s = read(ARM)
old_g = """			extern volatile unsigned int g0245d_blk_stage;
			extern volatile unsigned int g0245d_blk_ocs;
			extern volatile unsigned int g0245d_blk_st;
			extern volatile unsigned int g0245d_blk_lba;
			b[27] = (unsigned char)g0245d_blk_stage;
			b[28] = (unsigned char)g0245d_blk_ocs;
			b[29] = (unsigned char)g0245d_blk_st;
			b[30] = (unsigned char)(g0245d_blk_lba & 0xffu);
			b[31] = (unsigned char)((g0245d_blk_lba >> 8) & 0xffu);"""
new_g = """			extern volatile unsigned int g0245d_blk_stage;
			extern volatile unsigned int g0245d_blk_sk;
			extern volatile unsigned int g0245d_blk_asc;
			extern volatile unsigned int g0245d_blk_ascq;
			extern volatile unsigned int g0245d_blk_att;
			b[27] = (unsigned char)g0245d_blk_stage;
			b[28] = (unsigned char)g0245d_blk_sk;
			b[29] = (unsigned char)g0245d_blk_asc;
			b[30] = (unsigned char)g0245d_blk_ascq;
			b[31] = (unsigned char)g0245d_blk_att;"""
if new_g not in s:
    assert old_g in s, "grid v782 payload missing"
    s = s.replace(old_g, new_g, 1)
    print("arm_init.c: grid payload -> stage/sk/asc/ascq/att")
else:
    print("arm_init.c: grid payload already v783")
write(ARM, s)

# ---------------------------------------------------------------- BSD row 55
s = read(BSD)
old_b = """		extern volatile unsigned int g0245d_blk_stage;
		extern volatile unsigned int g0245d_blk_ocs;
		extern volatile unsigned int g0245d_blk_st;
		extern volatile unsigned int g0245d_blk_isreg;
		extern volatile unsigned int g0245d_blk_db;
		extern volatile unsigned int g0245d_blk_lba;
		extern volatile unsigned int g0245d_blk_bytes;
		snprintf(buf, sizeof(buf),
		    "782 sg%u oc%x st%x is%x db%x l%x by%x",
		    (unsigned int)g0245d_blk_stage,
		    (unsigned int)g0245d_blk_ocs,
		    (unsigned int)g0245d_blk_st,
		    (unsigned int)g0245d_blk_isreg,
		    (unsigned int)g0245d_blk_db,
		    (unsigned int)g0245d_blk_lba,
		    (unsigned int)g0245d_blk_bytes);"""
new_b = """		extern volatile unsigned int g0245d_blk_stage;
		extern volatile unsigned int g0245d_blk_ocs;
		extern volatile unsigned int g0245d_blk_st;
		extern volatile unsigned int g0245d_blk_isreg;
		extern volatile unsigned int g0245d_blk_db;
		extern volatile unsigned int g0245d_blk_lba;
		extern volatile unsigned int g0245d_blk_bytes;
		extern volatile unsigned int g0245d_blk_sk;
		extern volatile unsigned int g0245d_blk_asc;
		extern volatile unsigned int g0245d_blk_ascq;
		extern volatile unsigned int g0245d_blk_att;
		snprintf(buf, sizeof(buf),
		    "782 sg%u oc%x st%x sk%x as%02x aq%02x at%u is%x db%x l%x",
		    (unsigned int)g0245d_blk_stage,
		    (unsigned int)g0245d_blk_ocs,
		    (unsigned int)g0245d_blk_st,
		    (unsigned int)g0245d_blk_sk,
		    (unsigned int)g0245d_blk_asc,
		    (unsigned int)g0245d_blk_ascq,
		    (unsigned int)g0245d_blk_att,
		    (unsigned int)g0245d_blk_isreg,
		    (unsigned int)g0245d_blk_db,
		    (unsigned int)g0245d_blk_lba);"""
if new_b not in s:
    assert old_b in s, "row55 v782 block missing"
    s = s.replace(old_b, new_b, 1)
    print("IOKitBSDInit.cpp: row 55 -> sense fields")
else:
    print("IOKitBSDInit.cpp: row 55 already v783")
write(BSD, s)
print("v783 patch complete")
