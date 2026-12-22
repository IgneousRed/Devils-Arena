"""Select the project's verified tools without modifying system installations."""
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import stat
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


def compiler_path():
    if SYSTEM == 'darwin-arm64':
        path = Path(subprocess.check_output([TOOL / 'odin-path', '--offline'], text=True).strip())
    else:
        path = package('odin') / 'odin'
    os.environ.pop('ODIN_ROOT', None)
    version = subprocess.check_output([path, 'version'], text=True).split()[-1]
    pin = LOCK['odin']
    if version.split(':')[-1] not in (pin['revision'][:7], pin['revision'][:9]):
        raise RuntimeError(f'Unexpected Odin version: {version}')
    return path


def compiler(ui=None):
    path = compiler_path()
    # A development snapshot is already an ordinary-file collection. Do not
    # replace the published view underneath a concurrent build or debug server.
    collection = ui.relative_to(ROOT) if ui else '.local/vendor/odin_ui'
    return {'ODIN': str(path), 'ODIN_ROOT': str(path.parent),
            'ODIN_UI_SOURCE': str(ui or package('odin-ui')), 'ODIN_UI_COLLECTION': str(collection)}


def node(*, cwd=None, env=None):
    installed = shutil.which('node', path=env['PATH'] if env else None)
    if installed and not Path(installed).resolve().is_relative_to('/nix/store'):
        result = subprocess.run([installed, '-p', 'JSON.stringify([process.versions.node, process.execPath])'],
                                capture_output=True, text=True, cwd=cwd, env=env)
        if result.returncode == 0:
            version, path = json.loads(result.stdout)
            if version == LOCK['node']['version'] and not Path(path).resolve().is_relative_to('/nix/store'):
                return Path(path)
    return package('node') / 'bin/node'


def linter():
    lock = json.loads((ROOT / 'odin-lint.lock.json').read_text())
    revision = lock['revision']
    digest = LOCK['odin-lint']['runner_sha256']
    directory = ARCHIVES.parent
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


def signed_chromium(shell):
    if not shell.is_absolute():
        return None
    receipt = shell.parent / 'receipt.json'
    try:
        for path in (receipt, shell):
            info = path.lstat()
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or not info.st_size:
                return None
        if shell.resolve(strict=True) != shell or not os.access(shell, os.X_OK):
            return None
        record = json.loads(receipt.read_text(encoding='utf-8'))
        if not re.fullmatch(r'[0-9]+(?:\.[0-9]+){3}', record['version']):
            return None
        for key in ('archiveSha256', 'sourceSha256', 'signedSha256'):
            if not re.fullmatch('[0-9a-f]{64}', record[key]):
                return None
        with shell.open('rb') as stream:
            if hashlib.file_digest(stream, 'sha256').hexdigest() == record['signedSha256']:
                return shell
    except (OSError, ValueError, TypeError, KeyError, RecursionError):
        pass
    return None


def playwright(work, env):
    lock = TOOL / 'package-lock.json'
    folder = CACHE / 'browser' / hashlib.sha256(lock.read_bytes()).hexdigest()
    module = folder / 'node_modules/playwright'
    if module.resolve() != module:
        raise RuntimeError('Playwright must be installed in the unredirected tool cache')
    if not (module / 'index.mjs').is_file():
        folder.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=folder.parent) as temp:
            stage = Path(temp) / 'modules'
            stage.mkdir()
            for name in ('package.json', 'package-lock.json'):
                shutil.copyfile(TOOL / name, stage / name)
            subprocess.run(['npm', 'ci', '--prefer-offline', '--include=dev', '--ignore-scripts', '--no-audit', '--no-fund'],
                           cwd=stage, env=env, check=True)
            try:
                stage.rename(folder)
            except OSError:
                if not (module / 'index.mjs').is_file():
                    raise
    engines = ['webkit'] if 'SIGNED_CHROMIUM' in env else ['--only-shell', 'chromium', 'webkit']
    subprocess.run([env['NODE'], module / 'cli.js', 'install', *engines],
                   cwd=work, env=env, check=True)
    return str(module / 'index.mjs')


def browser(args, sources=None):
    # The browser, its driver and the watched project must not inherit a protected
    # checkout or task TMPDIR. Only the parent copies inputs and returns screenshots.
    if not args:
        raise RuntimeError('Expected a browser command; see script/browser.sh')
    engines = CACHE.parent / 'ms-playwright'
    shell = None
    if sys.platform == 'darwin':
        import pwd
        account = Path(pwd.getpwuid(os.getuid()).pw_dir)
        if Path.home() != account:
            raise RuntimeError('Browser setup requires the standard macOS user cache')
    override = os.environ.get('PROJECT_CHROME_HEADLESS_SHELL')
    if override is not None:
        if SYSTEM != 'darwin-arm64':
            raise RuntimeError('PROJECT_CHROME_HEADLESS_SHELL requires Apple Silicon macOS')
        shell = signed_chromium(Path(override))
        if shell is None:
            raise RuntimeError('Check the absolute PROJECT_CHROME_HEADLESS_SHELL path and adjacent receipt.json')
        subprocess.run(['/usr/bin/codesign', '--verify', '--strict', shell], check=True)
    if CACHE.resolve() != CACHE or engines.resolve() != engines:
        raise RuntimeError('Browser caches must not be redirected through symlinks')
    with tempfile.TemporaryDirectory(prefix='devils-arena-', dir='/tmp') as directory:
        work = Path(directory).resolve()
        for name in ('src', 'app', 'tool', 'script', 'web', 'asset'):
            shutil.copytree(ROOT / name, work / name,
                            ignore=shutil.ignore_patterns('.*', '__pycache__', 'node_modules'))
        (work / 'test').mkdir()
        for name in ('LICENSE', 'AGENTS.md', 'VERSION', 'odin-lint.lock.json', 'test/browser.mjs'):
            shutil.copyfile(ROOT / name, work / name)
        release = Path('.work/build/release-check')
        (work / release).mkdir(parents=True)
        for name in ('index.html', 'game.js', 'game.wasm', 'odin.js', 'recording.js'):
            shutil.copyfile(ROOT / release / name, work / release / name)

        # No PWDEBUG, Inspector, user profile, shell startup or display overrides.
        env = {key: os.environ[key] for key in ('LANG', 'ODIN_THREAD_COUNT', 'EMCC_CORES', 'MAKEFLAGS')
               if key in os.environ}
        env.update(PATH=os.pathsep.join([str(Path(sys.executable).parent), '/opt/homebrew/bin',
                                         '/usr/local/bin', os.defpath]),
                   HOME=str(Path.home()), TMPDIR=str(work), TMP=str(work), TEMP=str(work),
                   PLAYWRIGHT_BROWSERS_PATH=str(engines), PLAYWRIGHT_SKIP_BROWSER_GC='1')
        runtime = node(cwd=work, env=env)
        env.update(NODE=str(runtime), PATH=str(runtime.parent) + os.pathsep + env['PATH'])
        # Forward only the selected public UI payload, never checkout or config paths.
        if sources and 'odin-ui' in sources:
            ui = sources['odin-ui']
            shutil.copytree(ui, work / '.local/vendor/odin-ui' / ui.name)
            env['DEVILS_ARENA_LOCAL'] = json.dumps({'odin-ui': ui.name})
        if shell:
            env['SIGNED_CHROMIUM'] = str(shell)
        env['PLAYWRIGHT_MODULE'] = playwright(work, env)
        try:
            subprocess.run(['./tool/dev', '--web', *args], cwd=work, env=env, check=True)
        finally:
            images = [p for p in work.glob('*.png') if p.is_file(follow_symlinks=False)]
            if images:
                destination = ROOT / '.work' / work.name
                destination.mkdir(parents=True)
                for image in images:
                    shutil.copyfile(image, destination / image.name)
                print(f'Browser screenshots: {destination}')
