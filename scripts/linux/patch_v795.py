import io, re, sys, pathlib

import os as _os
X = pathlib.Path(_os.environ.get("G0245D_XNU_WORK", "/nonexistent/xnu-work"))
if not (X / "bsd/vfs/vfs_cache.c").exists():
    raise SystemExit("set G0245D_XNU_WORK to the patched xnu-work tree")
V = X / 'bsd/vfs/vfs_cache.c'
s = V.read_text()

# ---- 1. globals: add static fallback buffer + flag
a1 = """static LIST_HEAD(stringhead, string_t) * string_ref_table;
static u_long   string_table_mask;
static uint32_t filled_buckets = 0;
"""
b1 = """static LIST_HEAD(stringhead, string_t) * string_ref_table;
static u_long   string_table_mask;
static uint32_t filled_buckets = 0;

/*
 * g0245d v795: hashinit(M_CACHE) fails while the kernel is still bringing the
 * page/zone machinery up (the namecache hash already needed a static fallback
 * in v257).  On failure hashinit leaves the out-param untouched, so we end up
 * with string_ref_table == NULL and string_table_mask == 0; the first
 * add_name_internal() then does head = &string_ref_table[0] == NULL and reads
 * head->lh_first at address 0 -> data abort far=0x0 esr=0x96000005 inside
 * cache_enter during mountroot.  Point at a static table instead.
 */
#define G0245D_STR_STATIC_BUCKETS 256
static struct stringhead g0245d_str_static_buf[G0245D_STR_STATIC_BUCKETS];
static int               g0245d_str_is_static = 0;
"""
assert s.count(a1) == 1, ('A1', s.count(a1))
s = s.replace(a1, b1)

# ---- 2. resize: never destroy/grow a static table
a2 = """	if (4 * filled_buckets < ((string_table_mask + 1) * 3)) {
		lck_rw_done(&strtable_rw_lock);
		return;
	}
	assert(string_table_mask < INT32_MAX);
"""
b2 = """	if (4 * filled_buckets < ((string_table_mask + 1) * 3)) {
		lck_rw_done(&strtable_rw_lock);
		return;
	}
	if (g0245d_str_is_static) {          /* g0245d v795 */
		g0245d_trace("v795 str noresize");
		lck_rw_done(&strtable_rw_lock);
		return;
	}
	assert(string_table_mask < INT32_MAX);
"""
assert s.count(a2) == 1, ('A2', s.count(a2))
s = s.replace(a2, b2)

# ---- 3. init_string_table: fallback + traces
a3 = """static void
init_string_table(void)
{
	string_ref_table = hashinit(CONFIG_VFS_NAMES, M_CACHE, &string_table_mask);
}
"""
b3 = """static void
init_string_table(void)
{
	string_ref_table = hashinit(CONFIG_VFS_NAMES, M_CACHE, &string_table_mask);
	if (string_ref_table == NULL) {       /* g0245d v795 */
		bzero(g0245d_str_static_buf, sizeof(g0245d_str_static_buf));
		string_ref_table  = g0245d_str_static_buf;
		string_table_mask = G0245D_STR_STATIC_BUCKETS - 1;
		g0245d_str_is_static = 1;
		g0245d_trace("v795 str static fb");
	} else {
		g0245d_trace("v795 str hashinit io");
	}
	g0245d_trace_u("v795 str mask", (unsigned int)string_table_mask);
}
"""
assert s.count(a3) == 1, ('A3', s.count(a3))
s = s.replace(a3, b3)

V.write_text(s)
print('vfs_cache.c patched, len=%d' % len(s))
for k in ('v795 str static fb', 'v795 str noresize', 'g0245d_str_is_static', 'G0245D_STR_STATIC_BUCKETS'):
    print(' check %-24s %d' % (k, s.count(k)))
