#!/usr/bin/env python3
"""v761: the hand-off build.

Two changes, both for whoever picks this up next:

1. Stage markers in the memory-disk / dyld path.  The last read gave
   pc = __bcopyout+0x1c and a garbage lr, so "who called it" cannot be read
   off the board.  Instead each step writes its own number into exec_stage,
   which the matrix already carries as b[24]: 201 before the 1.4 MB copy into
   the permanent pool, 202 after it, 203 before set_root_image, 204 before
   mdevadd, 205 after.  A photograph then names the step, not just the fault.

2. Six cells per tick instead of twelve.  Each cell is 82x42 = 3.4k device
   writes on an uncached framebuffer; twelve was ~41k per tick plus the frame
   strips, close enough to the 0.3 s refresh period to risk overrunning it.

Layout stays as v760: text y32..640, 152 px of black, frame at 792, matrix
800..1808.
"""
import sys

root = sys.argv[1]
DONE = []


def patch(path, old, new, tag, count=1):
    p = root + "/" + path
    s = open(p).read()
    if s.count(old) != count:
        print("ANCHOR_%s_COUNT_%d" % (tag, s.count(old)))
        sys.exit(1)
    open(p, "w").write(s.replace(old, new, count))
    DONE.append(tag)


A = "osfmk/arm/arm_init.c"
B = "iokit/bsddev/IOKitBSDInit.cpp"

patch(A, "#define G0245D_GRID_VER    34",
      "#define G0245D_GRID_VER    35", "GRID_VER7")
patch(A, "unsigned int chunk = g0245d_grid_at + 12u;",
      "unsigned int chunk = g0245d_grid_at + 6u;", "CHUNK7")

MARK = ("{ extern unsigned int g0245d_exec_stage; "
        "g0245d_exec_stage = %du; }")

# 201: about to copy the 1.4 MB image into the permanent pool
patch(B,
      "\t\t\t\tmemcpy((void *)(uintptr_t)g0245d_va,\n"
      "\t\t\t\t    g0245d_v376_root, 1466368);",
      "\t\t\t\t{ extern unsigned int g0245d_exec_stage;\n"
      "\t\t\t\t  g0245d_exec_stage = 201u; }\n"
      "\t\t\t\tmemcpy((void *)(uintptr_t)g0245d_va,\n"
      "\t\t\t\t    g0245d_v376_root, 1466368);\n"
      "\t\t\t\t{ extern unsigned int g0245d_exec_stage;\n"
      "\t\t\t\t  g0245d_exec_stage = 202u; }", "STAGE_201")

# 203: about to publish the canonical image to mockfs
patch(B,
      "\t\t\t\tg0245d_set_root_image((const void *)g0245d_v376_root,\n"
      "\t\t\t\t    1455392);",
      "\t\t\t\t{ extern unsigned int g0245d_exec_stage;\n"
      "\t\t\t\t  g0245d_exec_stage = 203u; }\n"
      "\t\t\t\tg0245d_set_root_image((const void *)g0245d_v376_root,\n"
      "\t\t\t\t    1455392);\n"
      "\t\t\t\t{ extern unsigned int g0245d_exec_stage;\n"
      "\t\t\t\t  g0245d_exec_stage = 204u; }", "STAGE_203")

# 205: after the memory device exists
patch(B,
      "\t\t\t\t\tg0245d_trace_u(\"v289 memdisk\",\n"
      "\t\t\t\t\t    (unsigned int)g0245d_dev);",
      "\t\t\t\t\t{ extern unsigned int g0245d_exec_stage;\n"
      "\t\t\t\t\t  g0245d_exec_stage = 205u; }\n"
      "\t\t\t\t\tg0245d_trace_u(\"v289 memdisk\",\n"
      "\t\t\t\t\t    (unsigned int)g0245d_dev);", "STAGE_205")

print("v761 edits ok: " + ",".join(DONE))
