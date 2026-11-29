#!/usr/bin/env python3
"""Reject unknown or reserved paths in this game's public source tree."""
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys


FILES = {
    'AGENTS.md', 'ARCHITECTURE.md', 'README.md', 'LICENSE', 'VERSION',
    '.gitignore', '.gitattributes', 'flake.nix', 'flake.lock', 'ols.json',
    'odin-fuzz.json', 'odin-lint.lock.json', 'nix-project-dev.lock.json',
}
DIRECTORIES = {'src', 'apps', 'assets', 'web', 'tests', 'scripts', 'tools',
               'nix', 'vendor', 'docs', '.githooks'}
RESERVED = {'.private', '.local', '.vendor', '.work', '.tmp', '.deps', 'binaries',
            '.git', '__pycache__', 'node_modules'}


def allowed(path):
    parts = PurePosixPath(path).parts
    return (bool(parts) and not RESERVED.intersection(parts) and
            'AGENTS.md' not in parts[1:] and not any(p.startswith('.') and p.endswith('-tmp') for p in parts) and
            (path in FILES or len(parts) > 1 and parts[0] in DIRECTORIES))


def lowered_visibility(path):
    parts = PurePosixPath(path).parts
    return (bool({'.private', '.local'}.intersection(parts)) or 'AGENTS.md' in parts[1:] or
            any(p.startswith('.') and p.endswith('-tmp') for p in parts) or
            path in {'GameDocument.md', 'TODO.md', 'REWORKS.md', 'docs/compiler-investigation.md'} or
            path.startswith(('design/', '.tmp/visualizations/', 'docs/evidence/compiler/')))


def main():
    outgoing = []
    if sys.argv[1:] == ['--push']:
        for line in sys.stdin:
            local_ref, local_oid, remote_ref, remote_oid = line.split()
            approved = (local_ref == remote_ref == 'refs/heads/main' and
                        set(local_oid) != {'0'})
            if (local_ref == remote_ref and local_ref.startswith('refs/tags/v') and
                    set(remote_oid) == {'0'}):
                try:
                    main = subprocess.check_output(['git', 'rev-parse', 'refs/heads/main'],
                                                   stderr=subprocess.DEVNULL).decode().strip()
                    version = subprocess.check_output(['git', 'show', main + ':VERSION'],
                                                      stderr=subprocess.DEVNULL).decode().strip()
                    target = subprocess.check_output(['git', 'rev-parse', local_oid + '^{commit}'],
                                                     stderr=subprocess.DEVNULL).decode().strip()
                    approved = (bool(re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version)) and
                                local_ref == 'refs/tags/v' + version and target == main)
                except subprocess.CalledProcessError:
                    approved = False
            if not approved:
                raise SystemExit('Only the approved outgoing main or new current-version tag at main is permitted; never push recovery/backup refs.')
            outgoing.append(local_oid)
        commands = [['git', 'ls-tree', '-rz', oid] for oid in outgoing]
    elif sys.argv[1:] == ['--committed']:
        commands = [['git', 'ls-tree', '-rz', 'HEAD']]
    elif not sys.argv[1:]:
        commands = [['git', 'ls-files', '--stage', '-z']]
    else:
        raise SystemExit('Usage: scripts/check-publication.py [--committed|--push]')
    rejected = []
    for command in commands:
        for record in subprocess.check_output(command).split(b'\0'):
            if not record:
                continue
            metadata, path = record.split(b'\t', 1)
            name = path.decode('utf-8')
            if metadata.split()[0] not in (b'100644', b'100755') or not allowed(name):
                rejected.append(name)
    if rejected:
        raise SystemExit('Public publication blocked; review these paths: ' + repr(rejected))
    # App-owned undo/recovery refs are machine-only and must remain untouched.
    # Publication inspects only the approved outgoing ancestry, never --all.
    if not sys.argv[1:]:
        print('Public index contains only reviewed source/documentation roots.')
        return
    if sys.argv[1:] == ['--committed']:
        outgoing = ['HEAD']
    audit = Path(__file__).with_name('publication-denylist.json')
    forbidden = set(json.loads(audit.read_text())['fingerprints'])
    revisions = subprocess.check_output(['git', 'rev-list', *outgoing]).decode().splitlines() if outgoing else []
    for revision in revisions:
        # rev-list's object names are hints, not a complete path inventory:
        # identical blobs can have different paths in different historical trees.
        for record in subprocess.check_output(['git', 'ls-tree', '-rz', revision]).split(b'\0'):
            if record:
                metadata, path = record.split(b'\t', 1)
                if (hashlib.sha256(metadata.split()[2].lower()).hexdigest() in forbidden or lowered_visibility(path.decode())
                        or RESERVED.intersection(PurePosixPath(path.decode()).parts)):
                    raise SystemExit('Public outgoing history contains reclassified material; sanitize the owned branch before publication.')
    print('Public source paths contain only reviewed source/documentation roots.')


if __name__ == '__main__':
    main()
