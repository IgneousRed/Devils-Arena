#!/usr/bin/env python3
"""Project-owned outgoing-ref and reclassified-history policy; shared tool checks tips."""
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys


def check(outgoing):
    for oid in outgoing:
        subprocess.run([str(Path(__file__).with_name('check-publication')), '--revision', oid], check=True)
    # Public one-way fingerprints keep this safeguard portable without
    # publishing private bytes, raw old object IDs or machine-local recovery.
    audit = Path(__file__).with_name('publication-denylist.json')
    forbidden = set(json.loads(audit.read_text())['fingerprints'])
    revisions = subprocess.check_output(['git', 'rev-list', *outgoing]).decode().splitlines() if outgoing else []
    for revision in revisions:
        for record in subprocess.check_output(['git', 'ls-tree', '-rz', revision]).split(b'\0'):
            if not record:
                continue
            metadata, raw_path = record.split(b'\t', 1)
            path = raw_path.decode()
            private = (bool({'.private', '.local', '.work', '.vendor', '.tmp', '.deps'}.intersection(PurePosixPath(path).parts))
                       or path in {'GameDocument.md', 'TODO.md', 'REWORKS.md', 'docs/compiler-investigation.md'}
                       or path.startswith(('design/', 'todo/', 'rework/', 'reworks/', 'experiment/', 'experiments/', 'docs/evidence/compiler/')))
            if hashlib.sha256(metadata.split()[2].lower()).hexdigest() in forbidden or private:
                raise SystemExit('Public outgoing history contains reclassified material; sanitize the owned branch before publication.')


def main():
    outgoing = []
    for line in sys.stdin:
        local, oid, remote, previous = line.split()
        approved = local == remote == 'refs/heads/main' and set(oid) != {'0'}
        if local == remote and local.startswith('refs/tags/v') and set(previous) == {'0'}:
            version = subprocess.check_output(['git', 'show', 'refs/heads/main:VERSION']).decode().strip()
            main = subprocess.check_output(['git', 'rev-parse', 'refs/heads/main']).decode().strip()
            target = subprocess.check_output(['git', 'rev-parse', oid + '^{commit}']).decode().strip()
            approved = bool(re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version)) and local == 'refs/tags/v' + version and target == main
        if not approved:
            raise SystemExit('Only approved outgoing main or new matching current-version tag is permitted.')
        outgoing.append(oid)
    check(outgoing)


if __name__ == '__main__':
    main()
