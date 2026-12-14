#!/usr/bin/env python3
"""v782: capture WHY the block reads fail, on rows the bit grid cannot cover.

v781 showed:  rd0 wr0 rf4 wf0 bl14530560  -- capacity reads fine (8 bytes),
but every 4 KiB READ(10) fails, so no IOMedia, so no root.  The md line was
hidden under the bit grid (G0245D_GRID_Y=800 covers fb y 800..1816, i.e.
console rows 25..56).

v782 changes:
  1. arm_init.c: move the bit grid up (Y 800 -> 496) so rows 47..57 are free.
  2. arm_init.c: grid payload bytes 27..31 carry the storage failure record
     (stage, ocs, scsi status, lba low 16).
  3. driver: record the failure -- stage (1 cmd fail / 2 read-path
     writeBytes / 3 write-path readBytes / 4 bad args), ocs, scsi status,
     failed lba, last IS snapshot, UTRL_DB snapshot.
  4. rootdiag: keep md/rd/dict on 47/49/51, add row 55 with the raw
     IS/DB/lba/bytes of the last failed command.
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


# ---------------------------------------------------------------- 1+2. arm_init
s = read(ARM)

old_y = "#define G0245D_GRID_Y      800u"
new_y = "#define G0245D_GRID_Y      496u   /* v782: was 800 -- covered rows 25..56, hid the md line */"
if old_y in s:
    s = s.replace(old_y, new_y, 1)
    print("arm_init.c: grid Y 800 -> 496")
elif "G0245D_GRID_Y      496u" in s:
    print("arm_init.c: grid Y already 496")
else:
    sys.exit("arm_init.c: G0245D_GRID_Y anchor missing")

old_fill = """		for (i = 27; i < 32; i++) {
			b[i] = 0u;
		}"""
new_fill = """		{
			/* g0245d v782: storage failure record.  Not CRC
			 * covered (crc stops at b24); the row-55 text line
			 * carries the same values, the grid is the backup. */
			extern volatile unsigned int g0245d_blk_stage;
			extern volatile unsigned int g0245d_blk_ocs;
			extern volatile unsigned int g0245d_blk_st;
			extern volatile unsigned int g0245d_blk_lba;
			b[27] = (unsigned char)g0245d_blk_stage;
			b[28] = (unsigned char)g0245d_blk_ocs;
			b[29] = (unsigned char)g0245d_blk_st;
			b[30] = (unsigned char)(g0245d_blk_lba & 0xffu);
			b[31] = (unsigned char)((g0245d_blk_lba >> 8) & 0xffu);
		}"""
if old_fill in s:
    s = s.replace(old_fill, new_fill, 1)
    print("arm_init.c: grid payload extended")
elif "g0245d_blk_stage" in s:
    print("arm_init.c: grid payload already extended")
else:
    sys.exit("arm_init.c: grid fill anchor missing")
write(ARM, s)

# ---------------------------------------------------------------- 3. driver
d = read(UFS)

anchor_decl = """#define ufsblock_blocks         g0245d_blk_blocks
static volatile uint32_t ufsblock_ready;"""
new_decl = """#define ufsblock_blocks         g0245d_blk_blocks

/* g0245d v782: the failure record.  Stage tells which step failed:
 *   1  ufsblockCommand returned false (ocs != 0, SCSI status != 0, or the
 *      transfer never completed)
 *   2  read path: buffer->writeBytes failed after a good command
 *   3  write path: buffer->readBytes failed before a good command
 *   4  ufsblockCommand guard rejected the request
 * isreg/db are the IS / UTRL_DB register snapshots taken when the command
 * was declared dead. */
extern "C" {
extern volatile uint32_t g0245d_blk_stage;
extern volatile uint32_t g0245d_blk_ocs;
extern volatile uint32_t g0245d_blk_st;
extern volatile uint32_t g0245d_blk_lba;
extern volatile uint32_t g0245d_blk_isreg;
extern volatile uint32_t g0245d_blk_db;
extern volatile uint32_t g0245d_blk_bytes;
}
volatile uint32_t g0245d_blk_stage;
volatile uint32_t g0245d_blk_ocs;
volatile uint32_t g0245d_blk_st;
volatile uint32_t g0245d_blk_lba;
volatile uint32_t g0245d_blk_isreg;
volatile uint32_t g0245d_blk_db;
volatile uint32_t g0245d_blk_bytes;
static volatile uint32_t ufsblock_ready;"""
if "g0245d_blk_stage" not in d:
    assert anchor_decl in d, "driver decl anchor missing"
    d = d.replace(anchor_decl, new_decl, 1)
    print("driver: failure record added")
else:
    print("driver: failure record already present")

old_guard = """  if (!base || !utrd || !ucd || !bytes || bytes > 4096u) { return false; }"""
new_guard = """  if (!base || !utrd || !ucd || !bytes || bytes > 4096u) {
    g0245d_blk_stage = 4u;
    g0245d_blk_bytes = bytes;
    return false;
  }"""
if new_guard not in d:
    assert old_guard in d, "driver guard anchor missing"
    d = d.replace(old_guard, new_guard, 1)
    print("driver: guard records stage 4")
else:
    print("driver: guard already patched")

old_wait = """  bool complete = false;
  for (w = 0; w < 1000000u; w++) {
    if (v394Read32(base, Ufs8996::REG_IS) & Ufs8996::IS_UTP_TRANSFER_COMP) {
      complete = true;
      break;
    }
  }
  for (w = 0; w < 200000u; w++) {
    if ((v394Read32(base, Ufs8996::REG_UTRL_DB) & 1u) == 0u) { break; }
  }

  ufsblock_ocs = utrd32[2] & 0xfu;
  // g0245d v776: the LBA assembly below is four byte loads the compiler is
  // free to merge into one 32-bit big-endian load -- and it did:
  //   ldur w11, [x22, #0x12]   (v775 board, pc 0xfffffff0079cd374)
  // The UCD lives in device-typed memory, where an access must be aligned to
  // its own width no matter what SCTLR.A says, and 0x12 is 2 mod 4, so the
  // merged load aborted on every single command.  Volatile byte reads cannot
  // be merged -- the same rule v395/v397 already applied to the query path.
  {
    volatile uint8_t *ucv = ucd;
    ufsblock_status = ucv[512 + 7];
    ufsblock_last_lba =
        ((uint32_t)ucv[16 + 2] << 24) | ((uint32_t)ucv[16 + 3] << 16) |
        ((uint32_t)ucv[16 + 4] << 8) | (uint32_t)ucv[16 + 5];
  }
  return complete && ufsblock_ocs == 0u && ufsblock_status == 0u;
}"""
new_wait = """  bool complete = false;
  unsigned int isv = 0;
  unsigned int dbv = 0xffffffffu;
  for (w = 0; w < 1000000u; w++) {
    isv = v394Read32(base, Ufs8996::REG_IS);
    if (isv & Ufs8996::IS_UTP_TRANSFER_COMP) {
      complete = true;
      break;
    }
  }
  for (w = 0; w < 200000u; w++) {
    dbv = v394Read32(base, Ufs8996::REG_UTRL_DB);
    if ((dbv & 1u) == 0u) { break; }
  }

  ufsblock_ocs = utrd32[2] & 0xfu;
  // g0245d v776: the LBA assembly below is four byte loads the compiler is
  // free to merge into one 32-bit big-endian load -- and it did:
  //   ldur w11, [x22, #0x12]   (v775 board, pc 0xfffffff0079cd374)
  // The UCD lives in device-typed memory, where an access must be aligned to
  // its own width no matter what SCTLR.A says, and 0x12 is 2 mod 4, so the
  // merged load aborted on every single command.  Volatile byte reads cannot
  // be merged -- the same rule v395/v397 already applied to the query path.
  {
    volatile uint8_t *ucv = ucd;
    ufsblock_status = ucv[512 + 7];
    ufsblock_last_lba =
        ((uint32_t)ucv[16 + 2] << 24) | ((uint32_t)ucv[16 + 3] << 16) |
        ((uint32_t)ucv[16 + 4] << 8) | (uint32_t)ucv[16 + 5];
  }
  const bool ok = complete && ufsblock_ocs == 0u && ufsblock_status == 0u;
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
if "g0245d_blk_isreg = isv;" not in d:
    assert old_wait in d, "driver completion anchor missing"
    d = d.replace(old_wait, new_wait, 1)
    print("driver: completion records IS/DB/ocs/st")
else:
    print("driver: completion already patched")

old_read = """    } else {
      if (!ufsblockRead((uint32_t)(block + done / 512u), scale,
                        g0245d_ufs_data_va) ||
          buffer->writeBytes(done, g0245d_ufs_data_va, bytes) != bytes) {
        result = kIOReturnIOError;
        ufsblock_failures++;
        break;
      }
      ufsblock_reads++;
    }"""
new_read = """    } else {
      /* g0245d v782: split "command failed" from "copy into the request
       * buffer failed" -- the v781 board could not tell them apart. */
      const uint32_t lba32 = (uint32_t)(block + done / 512u);
      g0245d_blk_lba = lba32;
      if (!ufsblockRead(lba32, scale, g0245d_ufs_data_va)) {
        result = kIOReturnIOError;
        ufsblock_failures++;
        break;
      }
      if (buffer->writeBytes(done, g0245d_ufs_data_va, bytes) != bytes) {
        g0245d_blk_stage = 2u;
        g0245d_blk_bytes = bytes;
        result = kIOReturnIOError;
        ufsblock_failures++;
        break;
      }
      ufsblock_reads++;
    }"""
if "g0245d_blk_stage = 2u;" not in d:
    assert old_read in d, "driver read-path anchor missing"
    d = d.replace(old_read, new_read, 1)
    print("driver: read path split")
else:
    print("driver: read path already split")

old_write = """    if (isWrite) {
      if (buffer->readBytes(done, g0245d_ufs_data_va, bytes) != bytes ||
          !ufsblockWrite((uint32_t)(block + done / 512u), scale,
                         g0245d_ufs_data_va)) {
        result = kIOReturnIOError;
        ufsblock_write_failures++;
        break;
      }
      ufsblock_writes++;
    }"""
new_write = """    if (isWrite) {
      /* g0245d v782: same split for the write direction. */
      const uint32_t lba32 = (uint32_t)(block + done / 512u);
      g0245d_blk_lba = lba32;
      if (buffer->readBytes(done, g0245d_ufs_data_va, bytes) != bytes) {
        g0245d_blk_stage = 3u;
        g0245d_blk_bytes = bytes;
        result = kIOReturnIOError;
        ufsblock_write_failures++;
        break;
      }
      if (!ufsblockWrite(lba32, scale, g0245d_ufs_data_va)) {
        result = kIOReturnIOError;
        ufsblock_write_failures++;
        break;
      }
      ufsblock_writes++;
    }"""
if "g0245d_blk_stage = 3u;" not in d:
    assert old_write in d, "driver write-path anchor missing"
    d = d.replace(old_write, new_write, 1)
    print("driver: write path split")
else:
    print("driver: write path already split")
write(UFS, d)

# ---------------------------------------------------------------- 4. BSD init
s = read(BSD)

old_rd = """	snprintf(buf, sizeof(buf), "781 rd%u wr%u rf%u wf%u bl%u",
	    (unsigned int)g0245d_blk_reads, (unsigned int)g0245d_blk_writes,
	    (unsigned int)g0245d_blk_rdfail, (unsigned int)g0245d_blk_wrfail,
	    (unsigned int)g0245d_blk_blocks);
	g0245d_pin_text(24, buf);"""
new_rd = """	snprintf(buf, sizeof(buf), "782 rd%u wr%u rf%u wf%u bl%u",
	    (unsigned int)g0245d_blk_reads, (unsigned int)g0245d_blk_writes,
	    (unsigned int)g0245d_blk_rdfail, (unsigned int)g0245d_blk_wrfail,
	    (unsigned int)g0245d_blk_blocks);
	g0245d_pin_text(24, buf);

	{
		extern volatile unsigned int g0245d_blk_stage;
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
		    (unsigned int)g0245d_blk_bytes);
		g0245d_pin_text(27, buf);
	}"""
if "782 sg%u" not in s:
    assert old_rd in s, "rootdiag rd anchor missing"
    s = s.replace(old_rd, new_rd, 1)
    print("IOKitBSDInit.cpp: row 55 failure line added")
else:
    print("IOKitBSDInit.cpp: row 55 already present")

s = s.replace('"781 md%d bd%d dr%d gs%d vo%d"', '"782 md%d bd%d dr%d gs%d vo%d"', 1)
s = s.replace('g0245d_pin_text(23, buf);', 'g0245d_pin_text(23, buf);  /* v782: grid moved, row 47 visible */', 1)
write(BSD, s)
print("IOKitBSDInit.cpp: markers -> 782")
