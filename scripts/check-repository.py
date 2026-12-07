#!/usr/bin/env python3
"""Offline repository checks with an explicitly pinned checker and component catalog.

The official record checker is paired with the tested midopix fork catalog, so
board-local MSM8996 components do not depend on upstream main. Use --base REV to
also check that every changed non-document file has an owning area in porting.toml.

Usage: python3 scripts/check-repository.py [--base REV]
"""
from __future__ import annotations

import argparse
import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIP_DIRS = {'.git', 'build', 'out', 'dist', '__pycache__', '.cache', 'artifacts'}
SENSITIVE = (
    re.compile(r'\bghp_[A-Za-z0-9]{20,}\b'),
    re.compile(r'\bgithub_pat_[A-Za-z0-9_]{20,}\b'),
    re.compile(r'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----'),
)


def need(ok, message):
    if not ok:
        raise ValueError(message)


def sha(blob):
    return hashlib.sha256(blob).hexdigest()


def load(name):
    return tomllib.loads((ROOT / name).read_text(encoding='utf-8'))


def verify():
    board, record = load('board.toml'), load('porting.toml')
    need(board.get('schema_version') == 2, 'board.toml must be schema version 2')
    need(record.get('schema_version') == 1, 'porting.toml must be schema version 1')
    for key in ('name', 'soc', 'os_profile'):
        need(board['board'][key] == record['device'][key], f'identity mismatch: {key}')
        need(str(board['board'][key]).strip(), f'empty identity field: {key}')
    need(board['board']['soc'] == 'msm8996', 'unexpected SoC for this board catalog')

    pins = load('ci/pins.toml')
    for name, digest in pins['sha256'].items():
        need(sha((ROOT / name).read_bytes()) == digest, f'pinned input changed: {name}')

    fork = {item['id']: item for item in load('ci/fork/components.toml')['component']}
    upstream = {item['id'] for item in load('ci/upstream/components.toml')['component']}
    selected = set(board['components']['include'])
    pending = list(selected)
    while pending:
        current = pending.pop()
        need(current in fork, f'unknown component in pinned fork catalog: {current}')
        for dependency in fork[current].get('dependencies', []):
            if dependency not in selected:
                selected.add(dependency)
                pending.append(dependency)
    covered = {component for area in record['area'] for component in area.get('components', [])}
    need(selected <= covered, f'components without an area: {sorted(selected - covered)}')

    credential_hits = []
    for path in sorted(ROOT.rglob('*')):
        if not path.is_file() or set(path.relative_to(ROOT).parts) & SKIP_DIRS:
            continue
        if path.stat().st_size > 8 * 1024 * 1024:
            continue
        text = path.read_bytes().decode('utf-8', 'replace')
        if any(pattern.search(text) for pattern in SENSITIVE):
            credential_hits.append(path.relative_to(ROOT).as_posix())
    need(not credential_hits, f'credential pattern in published files: {credential_hits}')

    print(f'PASS: {len(record["area"])} areas cover {len(selected)} components including dependencies')
    print('PASS: pinned checker, catalogs and packaging input match recorded hashes')
    print('COMPATIBILITY: strict upstream catalog lacks ' + ', '.join(sorted(set(fork) - upstream)))
    return selected


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base', help='committed base revision for the changed-area check')
    args = parser.parse_args()
    try:
        verify()
        with tempfile.TemporaryDirectory(prefix='g0245d-record-') as temporary:
            root = Path(temporary)
            (root / 'scripts').mkdir()
            shutil.copyfile(ROOT / 'ci/upstream/scripts/porting-record.py',
                            root / 'scripts/porting-record.py')
            shutil.copyfile(ROOT / 'ci/fork/components.toml', root / 'components.toml')
            command = [sys.executable, '-X', 'utf8', str(root / 'scripts/porting-record.py'),
                       'check', '--device', str(ROOT)]
            if args.base:
                command += ['--base', args.base]
            subprocess.run(command, check=True)
        print('PASS: official record-schema check with pinned fork catalog')
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print(f'FAIL: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
