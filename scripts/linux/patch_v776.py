import os as _os
BASE = _os.environ.get("G0245D_BASE", "/home/unixnu")

import sys

P = BASE + "/dev-v668/drivers/NativeUfs8996/NativeUfs8996.cpp"
s = open(P, encoding="utf-8").read()

old = """  ufsblock_ocs = utrd32[2] & 0xfu;
  ufsblock_status = ucd[512 + 7];
  ufsblock_last_lba = ((uint32_t)ucd[16 + 2] << 24) | ((uint32_t)ucd[16 + 3] << 16) |
                      ((uint32_t)ucd[16 + 4] << 8) | (uint32_t)ucd[16 + 5];
"""

new = """  ufsblock_ocs = utrd32[2] & 0xfu;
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
"""

assert s.count(old) == 1, s.count(old)
s = s.replace(old, new)

# ufsblockCapacity: same four-byte merge, but offset 0 is naturally aligned;
# make it volatile anyway so a future field move cannot reintroduce the fault.
old2 = """  const uint8_t *d = g0245d_ufs_data_va;
  const uint32_t last = ((uint32_t)d[0] << 24) | ((uint32_t)d[1] << 16) |
                        ((uint32_t)d[2] << 8) | (uint32_t)d[3];
"""
new2 = """  // g0245d v776: same no-merge rule.  Offset 0 is aligned today, but the
  // data page is device-typed too, so keep the loads byte-sized.
  volatile const uint8_t *d = g0245d_ufs_data_va;
  const uint32_t last = ((uint32_t)d[0] << 24) | ((uint32_t)d[1] << 16) |
                        ((uint32_t)d[2] << 8) | (uint32_t)d[3];
"""
assert s.count(old2) == 1, s.count(old2)
s = s.replace(old2, new2)

open(P, "w", encoding="utf-8").write(s)
print("patched NativeUfs8996.cpp ok")
