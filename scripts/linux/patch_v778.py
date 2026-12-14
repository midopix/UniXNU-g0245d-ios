import os as _os
BASE = _os.environ.get("G0245D_BASE", "/home/unixnu")

import sys

PATHS = [
    BASE + "/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/scripts/build-storage-bindings.py",
    BASE + "/dev-v668/scripts/build-storage-bindings.py",
]

OLD_IMPORTS = """import argparse
import hashlib
import json
from pathlib import Path
import struct
import subprocess
"""
NEW_IMPORTS = """import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import tomllib
"""

OLD_FAIL = """def fail(message):
    raise SystemExit('build-storage-bindings: ' + message)
"""
NEW_FAIL = """def fail(message):
    raise SystemExit('build-storage-bindings: ' + message)


# The prelink does not copy the kext closure verbatim: `unixnu kernel` passes
# --slide from the OS profile (profiles/os/ios-16.5-20F66/profile.toml has
# "slide" = "-0x1000000"), and emit_prelink.py applies it to every kext segment
# it appends.  The pin below is measured out of the *unslid* kernelcache, so
# every address it records that lives in that closure has to move by the same
# amount.  v777 proved what happens otherwise: the driver's `bl` to
# IOBlockStorageDevice's constructor stayed at the unslid 0xfffffff0055e1d98
# while the code had moved to 0xfffffff0045e1d98, so the CPU fetched the zero
# fill, took an undefined-instruction exception, and panicked.
#
# The four ranges are the closure's segments in the 20F66 kernelcache, whose
# sha256 the pin itself records; they are asserted against the pin below so a
# different kernelcache fails loudly instead of binding into a hole.
KEXT_SEGMENTS = (
    (0xfffffff004dd0000, 0x7c4000),   # __PRELINK_TEXT
    (0xfffffff005594000, 0x16cc000),   # __PLK_TEXT_EXEC
    (0xfffffff006c60000, 0x3a4000),    # __PLK_DATA_CONST
    (0xfffffff007a04000, 0x1b4000),    # __PRELINK_DATA
)


def prelink_slide() -> int:
    \"\"\"The slide the prelink will apply, read from the same profile it does.\"\"\"
    override = os.environ.get('UNIXNU_PRELINK_SLIDE')
    if override:
        return int(override, 0)
    bases = [ROOT]
    for name in ('kits', 'drivers', 'refer', 'package'):
        candidate = ROOT / name
        if candidate.exists():
            bases.append(candidate.resolve().parent)
    for base in bases:
        board, profiles = base / 'board.toml', base / 'profiles/os'
        if not board.is_file() or not profiles.is_dir():
            continue
        match = re.search(r'^\\s*os_profile\\s*=\\s*"([^"]+)"', board.read_text(), re.M)
        if not match:
            continue
        profile = profiles / match.group(1) / 'profile.toml'
        if not profile.is_file():
            continue
        try:
            spec = tomllib.loads(profile.read_text()).get('kernel', {}).get('prelink', {})
        except tomllib.TOMLDecodeError:
            continue
        if 'slide' in spec:
            value = spec['slide']
            return int(value, 0) if isinstance(value, str) else int(value)
    fail('cannot determine the prelink slide; set UNIXNU_PRELINK_SLIDE')


def relocate(pin: dict, slide: int) -> dict:
    \"\"\"Return a copy of the pin with its kext-closure addresses slid.\"\"\"
    def move(value):
        address = int(value, 16) if isinstance(value, str) else int(value)
        for base, size in KEXT_SEGMENTS:
            if base <= address < base + size:
                return address + slide
        return address

    text_va = int(pin['kext_text']['va'], 16)
    const_va = int(pin['kext_const']['va'], 16)
    if not any(base <= text_va < base + size for base, size in KEXT_SEGMENTS):
        fail('the pin kext_text does not fall in a prelinked-kext segment')
    if not any(base <= const_va < base + size for base, size in KEXT_SEGMENTS):
        fail('the pin kext_const does not fall in a prelinked-kext segment')
    if slide == 0:
        return pin
    moved = json.loads(json.dumps(pin))
    moved['slots'] = [f'{move(value):#x}' for value in moved['slots']]
    for key in ('vtable', 'metaclass', 'metaclass_pointer', 'base_destructor',
                'protected_constructor'):
        if key in moved:
            moved[key] = f'{move(moved[key]):#x}'
    for key in ('kext_text', 'kext_const'):
        if key in moved and 'va' in moved[key]:
            moved[key]['va'] = f'{move(moved[key]["va"]):#x}'
    return moved
"""

OLD_USE = """    pin = json.loads(PIN.read_text())
    if pin.get('slot_count') != SLOTS:
        fail(f'the pin records {pin.get("slot_count")} slots, expected {SLOTS}')
"""
NEW_USE = """    pin = json.loads(PIN.read_text())
    if pin.get('slot_count') != SLOTS:
        fail(f'the pin records {pin.get("slot_count")} slots, expected {SLOTS}')
    pin = relocate(pin, prelink_slide())
"""

for path in PATHS:
    text = open(path, encoding="utf-8").read()
    if "prelink_slide" in text:
        print(f"{path}: already patched")
        continue
    for old, new, label in ((OLD_IMPORTS, NEW_IMPORTS, "imports"),
                            (OLD_FAIL, NEW_FAIL, "fail/helpers"),
                            (OLD_USE, NEW_USE, "main use")):
        if text.count(old) != 1:
            sys.exit(f"{path}: anchor {label} matched {text.count(old)} times")
        text = text.replace(old, new)
    open(path, "w", encoding="utf-8").write(text)
    print(f"{path}: patched")
