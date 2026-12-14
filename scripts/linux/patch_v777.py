import os as _os
BASE = _os.environ.get("G0245D_BASE", "/home/unixnu")

import sys

P = BASE + "/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/.cache/xnu-work/osfmk/arm64/sleh.c"
s = open(P, encoding="utf-8", errors="surrogateescape").read()

old = """		} else {
			panic("Undefined kernel instruction: pc=%p instr=%x", (void*)get_saved_state_pc(state), instr);
		}
"""
new = """		} else {
			/* g0245d v777: debug.c clips the panic message to 24
			 * columns, so "instr=%x" never reached a photo.  Paint
			 * the pc and the raw word on the two board rows the
			 * ring never touches (47/49), then panic as before.
			 * The word names the instruction outright: an opcode
			 * the core does not implement, a system register that
			 * does not exist, or garbage because we jumped into
			 * data rather than text.
			 */
			{
				extern void g0245d_pin_val2(unsigned int,
				    const char *, unsigned long long,
				    const char *, unsigned long long);
				static unsigned int v777_busy;

				if (v777_busy == 0u) {
					v777_busy = 1u;
					g0245d_pin_val2(23, "777pc",
					    (unsigned long long)
					        get_saved_state_pc(state),
					    "in", (unsigned long long)instr);
					g0245d_pin_val2(24, "777lr",
					    (unsigned long long)
					        get_saved_state_lr(state),
					    "cs",
					    (unsigned long long)
					        get_saved_state_cpsr(state));
				}
			}
			panic("Undefined kernel instruction: pc=%p instr=%x", (void*)get_saved_state_pc(state), instr);
		}
"""

assert s.count(old) == 1, s.count(old)
s = s.replace(old, new)
open(P, "w", encoding="utf-8", errors="surrogateescape").write(s)
print("patched sleh.c for v777")
