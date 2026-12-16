"""Select the project's verified tools without modifying system installations."""
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / 'tool'
LOCK = json.loads((TOOL / 'dependencies.json').read_text())
SYSTEM = {'Darwin-arm64': 'darwin-arm64', 'Linux-x86_64': 'linux-x64'}.get(
    platform.system() + '-' + platform.machine())
CACHE = Path.home() / ('Library/Caches' if sys.platform == 'darwin' else '.cache') / 'devils-arena'
ARCHIVES = Path.home() / '.local/share/devils-arena/archives'
LOCAL = ROOT / '.local'


def fetch(url, digest, destination):
    subprocess.run(['curl', '-q', '--fail', '--silent', '--show-error', '--location',
                    '--proto', '=https', '--retry', '2', '--speed-limit', '1024', '--speed-time', '40', '-o', str(destination), url], check=True)
    with destination.open('rb') as stream:
        if hashlib.file_digest(stream, 'sha256').hexdigest() != digest:
            raise RuntimeError(f'Invalid SHA-256 for {url}')


def package(name):
    pin = LOCK[name]
    if 'archives' in pin:
        if SYSTEM not in pin['archives']:
            raise RuntimeError('Use Apple Silicon macOS or x86-64 Linux')
        pin = pin['archives'][SYSTEM]
    target = CACHE / (name + '-' + pin['sha256'])
    if not target.is_dir():
        CACHE.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=CACHE) as work:
            stage = Path(work) / 'unpacked'
            ARCHIVES.mkdir(parents=True, exist_ok=True)
            archive = ARCHIVES / pin['sha256']
            if archive.exists():
                with archive.open('rb') as stream:
                    if hashlib.file_digest(stream, 'sha256').hexdigest() != pin['sha256']:
                        archive.unlink()
            if not archive.exists():
                with tempfile.TemporaryDirectory(dir=ARCHIVES) as incoming:
                    download = Path(incoming) / 'download'
                    fetch(pin['url'], pin['sha256'], download)
                    download.replace(archive)
            stage.mkdir()
            if pin['url'].endswith('.zip'):
                with zipfile.ZipFile(archive) as z:
                    z.extractall(stage)
                stage = stage / 'odin_ui'
            else:
                subprocess.run(['tar', '-xf', archive, '-C', stage, '--strip-components=1'], check=True)
            try:
                stage.rename(target)
            except OSError:
                if not target.is_dir():
                    raise
    return target


def compiler():
    if SYSTEM == 'darwin-arm64':
        path = Path(subprocess.check_output([TOOL / 'odin-path', '--offline'], text=True).strip())
    else:
        path = package('odin') / 'odin'
    os.environ.pop('ODIN_ROOT', None)
    version = subprocess.check_output([path, 'version'], text=True).split()[-1]
    pin = LOCK['odin']
    if version.split(':')[-1] not in (pin['revision'][:7], pin['revision'][:9]):
        raise RuntimeError(f'Unexpected Odin version: {version}')
    return {'ODIN': str(path), 'ODIN_ROOT': str(path.parent), 'ODIN_UI_SOURCE': str(package('odin-ui'))}


def node():
    installed = shutil.which('node')
    if installed and not Path(installed).resolve().is_relative_to('/nix/store'):
        result = subprocess.run([installed, '-p', 'JSON.stringify([process.versions.node, process.execPath])'],
                                capture_output=True, text=True)
        if result.returncode == 0:
            version, path = json.loads(result.stdout)
            if version == LOCK['node']['version'] and not Path(path).resolve().is_relative_to('/nix/store'):
                return Path(path)
    return package('node') / 'bin/node'


def linter():
    lock = json.loads((ROOT / 'odin-lint.lock.json').read_text())
    revision = lock['revision']
    digest = LOCK['odin-lint']['runner_sha256']
    directory = Path.home() / '.local/share/devils-arena'
    path = directory / ('run-odin-lint-' + digest + '.py')
    if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        url = f"https://raw.githubusercontent.com/{lock['repository']}/{revision}/tool/run-odin-lint.py"
        directory.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=directory) as work:
            source = Path(work) / 'runner.py'
            fetch(url, digest, source)
            source.replace(path)
    return path


def web():
    sdk, raylib, runtime = package('emscripten'), package('raylib'), node()
    if (sdk / 'emscripten/emscripten-version.txt').read_text().strip() != LOCK['emscripten']['version']:
        raise RuntimeError('Unexpected Emscripten SDK version')
    key = hashlib.sha256((sdk.name + raylib.name + LOCK['node']['version']).encode()).hexdigest()
    build = LOCAL / 'web' / key
    build.mkdir(parents=True, exist_ok=True)
    config = build / 'emscripten.config'
    if not config.exists():
        config.touch()
    emcc = sdk / 'emscripten/emcc'
    archive = build / 'libraylib.web.a'
    env = {
        'EMCC': str(emcc), 'NODE': str(runtime), 'EM_CONFIG': str(config),
        'EM_CACHE': str(build / 'cache'), 'EM_NODE_JS': str(runtime),
        'EM_LLVM_ROOT': str(sdk / 'bin'), 'EM_BINARYEN_ROOT': str(sdk),
        'RAYLIB_WEB_LIB': str(archive), 'RAYLIB_WEB_LICENSE': str(raylib / 'LICENSE'),
        'PATH': os.pathsep.join([str(emcc.parent), str(runtime.parent), os.environ['PATH']]),
    }
    if not archive.is_file():
        with tempfile.TemporaryDirectory(dir=build) as tmp:
            src = Path(tmp) / 'src'
            shutil.copytree(raylib / 'src', src)
            subprocess.run(['make', '-s', 'PLATFORM=PLATFORM_WEB', 'RAYLIB_LIBTYPE=STATIC',
                            'GRAPHICS=GRAPHICS_API_OPENGL_ES2'], cwd=src, check=True,
                           env={**os.environ, **env})
            (src / archive.name).replace(archive)
    return env


def browser():
    lock = TOOL / 'package-lock.json'
    folder = LOCAL / 'browser' / hashlib.sha256(lock.read_bytes()).hexdigest()
    module = folder / 'node_modules/playwright'
    if not (module / 'index.mjs').is_file():
        folder.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=folder.parent) as temp:
            stage = Path(temp) / 'modules'
            stage.mkdir()
            for name in ('package.json', 'package-lock.json'):
                shutil.copyfile(TOOL / name, stage / name)
            subprocess.run(['npm', 'ci', '--include=dev', '--ignore-scripts', '--no-audit', '--no-fund'],
                           cwd=stage, check=True)
            try:
                stage.rename(folder)
            except OSError:
                if not (module / 'index.mjs').is_file():
                    raise
    # Playwright owns its shared OS cache. Never install a browser in a test fixture.
    os.environ.pop('PLAYWRIGHT_BROWSERS_PATH', None)
    os.environ['PLAYWRIGHT_SKIP_BROWSER_GC'] = '1'
    subprocess.run([os.environ['NODE'], module / 'cli.js', 'install', '--only-shell', 'chromium', 'webkit'],
                   check=True)
    return {'PLAYWRIGHT_MODULE': str(module / 'index.mjs')}
