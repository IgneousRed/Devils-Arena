"""Explicit development inputs. Nested launchers reuse the same content snapshots."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

if __package__:
    from . import dependencies as deps
else:
    import dependencies as deps


SELECTION = 'DEVILS_ARENA_LOCAL'
NAMES = ('odin-ui', 'odin-lint', 'odin-fuzz')


def payload(name, root):
    # Match odin-ui's tool/package.sh, not the entire checkout.
    files = {'LICENSE': 'LICENSE', 'VERSION': 'VERSION'}
    if name == 'odin-ui':
        files.update({'MIGRATING.md': 'MIGRATING.md', 'README.md': 'VENDORING.md'})
        for package in ('layout', 'text', 'input', 'raylib'):
            path = f'{package}/{package}.odin'
            files[path] = 'src/' + path
    else:
        files['src/main.odin'] = 'src/main.odin'
        for path in (root / 'src').rglob('*'):
            relative = path.relative_to(root)
            if any(part.startswith('.') for part in relative.parts):
                continue
            if path.is_symlink():
                raise ValueError(f'Linked source: {path}')
            if path.suffix == '.odin':
                files[str(relative)] = str(relative)
        if name == 'odin-lint':
            files['src/effects/cli.odin'] = 'src/effects/cli.odin'
        else:
            for path in ('odin-fuzz', 'tool/odin_fuzz.py', 'toolchain.lock.json'):
                files[path] = path
    data = {target: read(root, source) for target, source in files.items()}
    if name == 'odin-fuzz' and json.loads(data['toolchain.lock.json'])['odin']['commit'] != deps.LOCK['odin']['revision']:
        raise ValueError('Local odin-fuzz requires a different Odin compiler')
    return data


def read(root, relative):
    path = root / relative
    if path.resolve(strict=True) != path or not path.is_file():
        raise ValueError(f'Expected ordinary file: {path}')
    return path.read_bytes()


def fingerprint(files):
    digest = hashlib.sha256()
    for path, content in sorted(files.items()):
        digest.update(path.encode() + b'\0' + hashlib.sha256(content).digest())
    return digest.hexdigest()


def snapshot(name, files):
    parent = deps.LOCAL / 'vendor' / name
    parent.mkdir(parents=True, exist_ok=True)
    target = parent / fingerprint(files)
    if not target.exists():
        with tempfile.TemporaryDirectory(dir=parent) as tmp:
            stage = Path(tmp) / 'source'
            for relative, data in files.items():
                path = stage / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
            try:
                stage.rename(target)
            except OSError:
                if not target.is_dir():
                    raise
    return target.name


def pinned_file(name, path, *, audit):
    pin = deps.LOCK[name]
    digest = pin['runner_sha256'] if name == 'odin-lint' else pin['sha256']
    target = (deps.ARCHIVES.parent / f'run-odin-lint-{digest}.py' if name == 'odin-lint'
              else deps.ARCHIVES / digest)
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f'{name}: file does not match the published SHA-256')
    if audit:
        print(f'{name}: local file matches pinned SHA-256 {digest}')
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    if not target.is_file() or hashlib.sha256(target.read_bytes()).hexdigest() != digest:
        with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
            stage = Path(tmp) / 'verified'
            stage.write_bytes(data)
            stage.replace(target)
    print(f'{name}: local pinned file {digest}', file=sys.stderr)


def select(args, *, audit=False):
    inherited = os.environ.get(SELECTION)
    keys = json.loads(inherited) if inherited else {}
    config = deps.LOCAL / 'deps.json'
    paths = {}
    if not inherited and os.path.lexists(config):
        paths = json.loads(read(deps.LOCAL, 'deps.json'))
        if not isinstance(paths, dict):
            raise ValueError(f'{config} must be a JSON object')
    while args[:1] == ['--local']:
        if len(args) < 2 or '=' not in args[1]:
            raise ValueError('Expected --local NAME=PATH')
        name, path = args[1].split('=', 1)
        paths[name] = str(Path.cwd() / path) if path else ''
        del args[:2]
    if not isinstance(keys, dict):
        raise ValueError('Invalid inherited local dependency selection')
    unknown = (keys.keys() | paths.keys()) - set(NAMES)
    if unknown:
        raise ValueError(f'Unknown local dependency: {", ".join(sorted(unknown))}')
    for name, value in paths.items():
        if not isinstance(value, str) or not value:
            raise ValueError(f'{name}: expected a nonempty path')
        path = deps.ROOT / value
        if path.is_symlink():
            raise ValueError(f'{name}: expected an ordinary file or checkout, not a link')
        path = path.resolve(strict=True)
        if path.is_file():
            pinned_file(name, path, audit=audit)
            keys.pop(name, None)
        elif path.is_dir():
            files = payload(name, path)
            keys[name] = fingerprint(files) if audit else snapshot(name, files)
            if audit:
                version = files['VERSION'].partition(b'\n')[0].decode().strip()
                print(f'{name}: local checkout {version!a}, payload SHA-256 {keys[name]} (not release-verified)')
        else:
            raise ValueError(f'{name}: expected a file or checkout')
    if keys and os.environ.get('DEVILS_ARENA_PUBLISHED'):
        raise ValueError('Official checks require published pins. Remove local checkout overrides')
    sources = {}
    for name, key in keys.items():
        if audit and name in paths:
            continue
        if not re.fullmatch('[0-9a-f]{64}', key):
            raise ValueError(f'{name}: invalid snapshot key')
        root = deps.LOCAL / 'vendor' / name / key
        files = {str(p.relative_to(root)): read(root, p.relative_to(root))
                 for p in root.rglob('*') if p.is_symlink() or not p.is_dir()}
        if fingerprint(files) != key or not files:
            raise ValueError(f'{name}: missing or modified snapshot {root}')
        sources[name] = root
        if audit:
            print(f'{name}: local snapshot SHA-256 {key} (development, not a release)')
        elif not inherited or name in paths:
            print(f'{name}: local checkout {key}', file=sys.stderr)
    if not audit and (sources or paths):
        os.environ[SELECTION] = json.dumps(keys, sort_keys=True)
    return sources


def lint_binary(source):
    compiler = deps.compiler_path()
    threads = os.environ.get('ODIN_LINT_THREAD_COUNT', '2')
    if not re.fullmatch('[1-9][0-9]*', threads):
        raise ValueError('ODIN_LINT_THREAD_COUNT must be a positive integer')
    flags = ['-debug', '-o:speed', '-thread-count:' + threads, '-define:ODIN_LINT_REVISION=local-' + source.name]
    with compiler.open('rb') as stream:
        key = hashlib.file_digest(stream, 'sha256')
    key.update(json.dumps([deps.SYSTEM, *flags]).encode())
    cache = deps.CACHE / 'local-lint'
    cache.mkdir(parents=True, exist_ok=True)
    binary = cache / key.hexdigest()
    if not binary.is_file(follow_symlinks=False):
        with tempfile.TemporaryDirectory(dir=cache) as tmp:
            output = Path(tmp) / 'odin-lint'
            subprocess.run([compiler, 'build', 'src', *flags, f'-out:{output}'], cwd=source, check=True)
            output.replace(binary)
    return binary
