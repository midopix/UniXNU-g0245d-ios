import os as _os
BASE = _os.environ.get("G0245D_BASE", "/home/unixnu")

import sys

PATHS = [
    BASE + "/g0245d-clean/UniXNU-runtime/out/g0245d/ios-16.5-20F66/g0245d/tree/scripts/build-storage-bindings.py",
    BASE + "/dev-v668/scripts/build-storage-bindings.py",
]

OLD = """def prelink_slide() -> int:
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
"""

NEW = """def project_roots() -> list[Path]:
    \"\"\"Directories that may hold board.toml and profiles/.

    The build tree copies components in as symlinks back to the project that
    owns them, so resolving one of those links names the project root.
    \"\"\"
    roots = [ROOT, Path.cwd()]
    for name in ('kits', 'drivers', 'refer', 'package'):
        directory = ROOT / name
        if not directory.is_dir():
            continue
        for child in directory.iterdir():
            if child.is_symlink():
                roots.append(child.resolve().parents[1])
    unique = []
    for root in roots:
        if root not in unique:
            unique.append(root)
    return unique


def profile_slide(profile: Path) -> int | None:
    try:
        spec = tomllib.loads(profile.read_text()).get('kernel', {}).get('prelink', {})
    except (tomllib.TOMLDecodeError, OSError):
        return None
    if 'slide' not in spec:
        return None
    value = spec['slide']
    return int(value, 0) if isinstance(value, str) else int(value)


def prelink_slide() -> int:
    \"\"\"The slide the prelink will apply, read from the same profile it does.\"\"\"
    override = os.environ.get('UNIXNU_PRELINK_SLIDE')
    if override:
        return int(override, 0)
    for base in project_roots():
        profiles = base / 'profiles/os'
        if not profiles.is_dir():
            continue
        board = base / 'board.toml'
        if board.is_file():
            match = re.search(r'^\\s*os_profile\\s*=\\s*"([^"]+)"',
                              board.read_text(), re.M)
            if match:
                slide = profile_slide(profiles / match.group(1) / 'profile.toml')
                if slide is not None:
                    return slide
        found = [profile_slide(p) for p in sorted(profiles.glob('*/profile.toml'))]
        found = [slide for slide in found if slide is not None]
        if len(found) == 1:
            return found[0]
    fail('cannot determine the prelink slide; set UNIXNU_PRELINK_SLIDE')
"""

for path in PATHS:
    text = open(path, encoding="utf-8").read()
    if text.count(OLD) != 1:
        sys.exit(f"{path}: anchor matched {text.count(OLD)} times")
    open(path, "w", encoding="utf-8").write(text.replace(OLD, NEW))
    print(f"{path}: slide detection replaced")
