#!/usr/bin/env python3
"""v774: get the fault triangle of the alignment abort onto a readable row.

Established from the v773 photo / video (mechanical, not guessed):
  * the stack-protector wall is gone -- the panic is now
    "Unaligned kernel data abort.", i.e. sleh.c:1912, the is_alignment_fault
    branch of handle_kernel_abort
  * the board rows that did print (u9 d1 o0 r0 / u st0 of0 h20c80) are
    perfectly legible, so the fixed board is the reliable channel
  * ufs8996_gpt_hdr = 0x20c80 decodes as entries_lba=2, num=128, size=128,
    so the GPT read succeeded and the driver reached step 9 (block device
    published).  The abort therefore sits in or right after the IOMedia
    probe, not in the UFS probe.

An alignment fault on ARM64 with SCTLR.A=0 can only come from Device memory
(or a misaligned atomic), which is exactly the pattern the upstream device
notes describe: "write-combined and RT mappings at or above 0x80000000 stay
Normal memory, not Device-GRE: the ADSP loader's unaligned copies aborted".

handle_kernel_abort already stashes pc/far/lr/esr into g0245d_abt_*, but
nothing paints them on the alignment path, and the panic message is clipped
to 24 columns by debug.c.  So: paint them.

Change 1 (arm_init.c): new g0245d_pin_val(idx, label, value) -- one labelled
64-bit hex value onto one board row, no stack protector.
Change 2 (sleh.c): call it for pc / far / lr / esr before the panic, with a
re-entrancy guard so a fault taken while painting cannot loop.
"""
import os as _os
BASE = _os.environ.get("G0245D_BASE", "/home/unixnu")

import pathlib
import sys

W = pathlib.Path(BASE + '/g0245d-clean/UniXNU-runtime/out/g0245d/'
                 'ios-16.5-20F66/g0245d/tree/.cache/xnu-work')
ARM = W / 'osfmk/arm/arm_init.c'
SLEH = W / 'osfmk/arm64/sleh.c'

MARK = 'g0245d v774'
fail = []


def sub_once(text, old, new, tag):
    n = text.count(old)
    if n != 1:
        fail.append('%s: expected 1 hit, got %d' % (tag, n))
        return text
    return text.replace(old, new)


# ---------------------------------------------------------------- arm_init.c
src = ARM.read_text()
if MARK not in src:
    anchor = '/* g0245d v730: the phase names the tree can emit, in tree order.'
    helper = '''/* g0245d v774: one labelled 64-bit value onto one fixed board row.
 *
 * The exception handlers cannot use the ring (a photo of the scrolling half
 * is unusable) and cannot use the panic message (debug.c clips it to 24
 * columns), but the board rows read cleanly off a photo.  Row index i paints
 * console row 1 + i*2.
 *
 * The static buffer keeps this frame off the stack: it runs with the fault
 * still pending, and a stack protector trip here would replace the abort we
 * are trying to describe.
 */
G0245D_NOSSP void
g0245d_pin_val(unsigned int idx, const char *label, unsigned long long v)
{
	static char buf[96];
	char *p = buf;
	unsigned int i;

	for (i = 0; label != 0 && label[i] != 0 && i < 8u; i++) {
		*p++ = label[i];
	}
	p = g0245d_pin_h(p, v);
	*p = 0;
	g0245d_pin_draw(idx, buf);
}

'''
    src = sub_once(src, anchor, helper + anchor, 'pin_val helper')
    ARM.write_text(src)
    print('patched %s' % ARM)
else:
    print('arm_init.c already at %s' % MARK)

# ------------------------------------------------------------------- sleh.c
src = SLEH.read_text()
if MARK not in src:
    old = ('\t\tpanic_with_thread_kernel_state('
           '"Unaligned kernel data abort.", state);')
    new = '''\t\t/* g0245d v774: leave the fault triangle on the board first.
\t\t * pc names the store, far names the region it went to, lr names
\t\t * the caller.  A fault taken while painting must not loop, hence
\t\t * the guard: the second entry skips painting and panics on. */
\t\t{
\t\t\textern void g0245d_pin_val(unsigned int, const char *,
\t\t\t    unsigned long long);
\t\t\tstatic unsigned int v774_busy;

\t\t\tif (v774_busy == 0u) {
\t\t\t\tv774_busy = 1u;
\t\t\t\tg0245d_pin_val(3, "774pc ",
\t\t\t\t    (unsigned long long)get_saved_state_pc(state));
\t\t\t\tg0245d_pin_val(4, "774fa ",
\t\t\t\t    (unsigned long long)fault_addr);
\t\t\t\tg0245d_pin_val(5, "774lr ",
\t\t\t\t    (unsigned long long)get_saved_state_lr(state));
\t\t\t\tg0245d_pin_val(6, "774es ",
\t\t\t\t    (unsigned long long)esr);
\t\t\t\tv774_busy = 0u;
\t\t\t}
\t\t}
\t\tpanic_with_thread_kernel_state("Unaligned kernel data abort.", state);'''
    src = sub_once(src, old, new, 'alignment paint')
    SLEH.write_text(src)
    print('patched %s' % SLEH)
else:
    print('sleh.c already at %s' % MARK)

if fail:
    print('\nFAILED substitutions:')
    for f in fail:
        print('  ' + f)
    sys.exit(1)
print('ok')
