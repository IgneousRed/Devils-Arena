"""Public setup must authenticate inputs and retain them across clean builds."""
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from tool import dependencies, local_deps


class LocalInputsTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.local = self.root / '.local'
        self.local.mkdir()
        self.enterContext(patch.multiple(dependencies, ROOT=self.root, LOCAL=self.local,
                                         ARCHIVES=self.root / 'archives', CACHE=self.root / 'cache'))
        self.enterContext(patch.dict(os.environ, {local_deps.SELECTION: '', 'DEVILS_ARENA_PUBLISHED': ''}))

    def test_selection_freezes_only_package_files_and_rejects_development_releases(self):
        source = self.root / 'ui'
        for package in ('layout', 'text', 'input', 'raylib'):
            folder = source / 'src' / package
            folder.mkdir(parents=True)
            (folder / f'{package}.odin').write_text(package)
        for name in ('LICENSE', 'VERSION', 'MIGRATING.md', 'VENDORING.md', 'src/input/private.odin'):
            (source / name).write_text(name)
        (self.local / 'deps.json').write_text('{"odin-ui":"ui","odin-lint":"missing"}')
        lint = self.root / 'lint'
        (lint / 'src/effects').mkdir(parents=True)
        for name in ('LICENSE', 'VERSION', 'src/main.odin', 'src/effects/cli.odin'):
            (lint / name).write_text(name)
        args = ['--local', 'odin-lint=' + os.path.relpath(lint), 'command', '--local']
        with patch('sys.stdout', new_callable=io.StringIO) as report:
            local_deps.select(args.copy(), audit=True)
        self.assertFalse((self.local / 'vendor').exists())
        self.assertFalse(os.environ[local_deps.SELECTION])
        ui = local_deps.select(args)['odin-ui']
        self.assertIn(ui.name, report.getvalue())
        self.assertIn('odin-lint: local checkout', report.getvalue())
        self.assertEqual(args, ['command', '--local'])
        self.assertEqual((ui / 'README.md').read_text(), 'VENDORING.md')
        self.assertEqual(len(list(ui.rglob('*.odin'))), 4)
        code = source / 'src/input/input.odin'
        code.write_text('uncommitted')
        self.assertEqual(local_deps.select([])['odin-ui'], ui)
        self.assertEqual((ui / 'input/input.odin').read_text(), 'input')
        self.assertNotEqual(local_deps.select(['--local', f'odin-ui={source}'])['odin-ui'], ui)
        with patch.dict(os.environ, DEVILS_ARENA_PUBLISHED='1'):
            with self.assertRaisesRegex(ValueError, 'published pins'):
                local_deps.select([])
        code.unlink()
        code.symlink_to(source / 'VERSION')
        with self.assertRaisesRegex(ValueError, 'ordinary file'):
            local_deps.select(['--local', f'odin-ui={source}'])

    def test_pinned_file_is_verified_even_with_warm_cache(self):
        archive = self.root / 'input.zip'
        with zipfile.ZipFile(archive, 'w') as package:
            package.writestr('odin_ui/LICENSE', b'fixture')
        pin = dict(url='https://example.invalid/input.zip', sha256=hashlib.sha256(archive.read_bytes()).hexdigest())
        with patch.dict(dependencies.LOCK, {'odin-ui': pin}), \
                patch.object(dependencies, 'fetch', side_effect=AssertionError('unexpected download')):
            local_deps.select(['--local', f'odin-ui={archive}'], audit=True)
            self.assertFalse(dependencies.ARCHIVES.exists())
            self.assertEqual(local_deps.select(['--local', f'odin-ui={archive}']), {})
            self.assertTrue((dependencies.package('odin-ui') / 'LICENSE').is_file())
            archive.write_bytes(b'wrong')
            with self.assertRaisesRegex(ValueError, 'SHA-256'):
                local_deps.select(['--local', f'odin-ui={archive}'])

    def test_archive_audit_and_staged_pins_are_independent(self):
        (self.root / 'tool').mkdir()
        for name in ('AGENTS.md', 'LICENSE', '.gitignore', '.gitattributes', 'odin-lint.lock.json',
                     'tool/dev', 'tool/check-deps', 'tool/dependencies.py', 'tool/local_deps.py',
                     'tool/check-publication', 'tool/commit-check.sh', 'tool/odin-path',
                     'tool/dependencies.json', 'tool/package.json', 'tool/package-lock.json'):
            shutil.copy(dependencies.TOOL.parent / name, self.root / name)
        env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
        env.update(HOME=str(self.root), GIT_CONFIG_NOSYSTEM='1')

        def run(*args, check=True):
            return subprocess.run(args, cwd=self.root, env=env, check=check, text=True, capture_output=True)

        before = set(self.root.rglob('*'))
        self.assertIn('playwright: pinned', run('./tool/dev', 'check-deps', '--offline').stdout)
        self.assertEqual(set(self.root.rglob('*')), before)
        run('git', 'init', '-q', '--template=')
        run('git', 'add', '.')
        (self.local / 'deps.json').write_text('{"odin-lint":"missing"}')
        (self.root / 'tool/dependencies.json').write_text('{')
        run('./tool/commit-check.sh')
        lock = self.root / 'tool/package-lock.json'
        original = lock.read_bytes()
        lock.write_bytes(original.replace(b'sha512-', b'bad-'))
        run('git', 'add', 'tool/package-lock.json')
        lock.write_bytes(original)
        result = run('./tool/commit-check.sh', check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('integrity', result.stderr)


class DependencyTest(unittest.TestCase):
    def test_signed_chromium_needs_no_matching_playwright_install(self):
        with tempfile.TemporaryDirectory() as directory:
            lane = Path(directory).resolve()
            shell = lane / 'chrome-headless-shell'
            receipt = lane / 'receipt.json'
            self.assertIsNone(dependencies.signed_chromium(shell))
            shell.write_bytes(b'signed')
            shell.chmod(0o700)
            record = dict(version='999.0.0.1', archiveSha256='a' * 64, sourceSha256='b' * 64,
                          signedSha256=hashlib.sha256(b'signed').hexdigest())
            for text in ('{', 'null', '{}', json.dumps(dict(record, version='invalid')),
                         json.dumps(dict(record, sourceSha256='bad'))):
                receipt.write_text(text)
                self.assertIsNone(dependencies.signed_chromium(shell))
            receipt.write_text(json.dumps(record))
            self.assertIsNone(dependencies.signed_chromium(Path(os.path.relpath(shell))))
            self.assertEqual(dependencies.signed_chromium(shell), shell)
            for path in (receipt, shell):
                saved = path.rename(lane / 'saved')
                path.symlink_to(saved)
                self.assertIsNone(dependencies.signed_chromium(shell))
                path.unlink()
                saved.rename(path)
            shell.chmod(0o600)
            self.assertIsNone(dependencies.signed_chromium(shell))
            shell.chmod(0o700)
            shell.write_bytes(b'changed')
            self.assertIsNone(dependencies.signed_chromium(shell))

    def test_browser_runner_isolates_launch_and_cleans_up_after_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve() / 'Documents' / 'game'
            release = root / '.work/build/release-check'
            release.mkdir(parents=True)
            for name in ('src', 'app', 'tool', 'script', 'web', 'asset', 'test', '.private'):
                (root / name).mkdir()
            for name in ('LICENSE', 'AGENTS.md', 'VERSION', 'odin-lint.lock.json', 'test/browser.mjs'):
                (root / name).touch()
            for name in ('index.html', 'game.js', 'game.wasm', 'odin.js', 'recording.js'):
                (release / name).touch()

            def launch(command, *, check, cwd=None, env=None):
                if command[0] == '/usr/bin/codesign':
                    return
                self.assertEqual(cwd.parent, Path('/tmp').resolve())
                self.assertEqual(Path(env['TMPDIR']), cwd)
                self.assertNotIn('PWDEBUG', env)
                self.assertNotIn('PROJECT_CHROME_HEADLESS_SHELL', env)
                self.assertEqual(env.get('SIGNED_CHROMIUM'), os.environ.get('PROJECT_CHROME_HEADLESS_SHELL'))
                self.assertNotIn(str(root), str(env))
                self.assertFalse((cwd / '.private').exists())
                self.assertTrue((cwd / '.work/build/release-check/game.wasm').is_file())
                self.assertTrue(check)
                raise subprocess.CalledProcessError(2, command)

            overrides = dict(PWDEBUG='1', TMPDIR=str(root), PLAYWRIGHT_BROWSERS_PATH=str(root),
                             SIGNED_CHROMIUM=str(root / 'untrusted'))
            with patch.dict(os.environ, overrides), patch.object(dependencies, 'ROOT', root), \
                    patch.object(dependencies, 'SYSTEM', 'darwin-arm64'), \
                    patch.object(dependencies, 'signed_chromium', return_value=None) as verify, \
                    patch.object(dependencies, 'node', return_value=Path('/example/bin/node')), \
                    patch.object(dependencies, 'playwright', return_value='/example/index.mjs'), \
                    patch.object(subprocess, 'run', side_effect=launch) as run:
                os.environ.pop('PROJECT_CHROME_HEADLESS_SHELL', None)
                with self.assertRaises(subprocess.CalledProcessError):
                    dependencies.browser(['node', 'test/browser.mjs'])
                verify.assert_not_called()
                self.assertFalse(run.call_args.kwargs['cwd'].exists())
                os.environ['PROJECT_CHROME_HEADLESS_SHELL'] = '/example/shell'
                with self.assertRaisesRegex(RuntimeError, 'PROJECT_CHROME_HEADLESS_SHELL'):
                    dependencies.browser(['node', 'test/browser.mjs'])
                verify.assert_called_once_with(Path('/example/shell'))
                verify.return_value = Path('/example/shell')
                with self.assertRaises(subprocess.CalledProcessError):
                    dependencies.browser(['node', 'test/browser.mjs'])
                run.assert_any_call(['/usr/bin/codesign', '--verify', '--strict', verify.return_value], check=True)

    def test_wrong_download_never_becomes_a_package(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            pin = dict(url='https://example.invalid/wrong.tar.gz', sha256='0' * 64)

            def download(command, check):
                output = Path(command[command.index('-o') + 1])
                self.assertTrue(output.is_relative_to(root / 'archives'))
                output.write_bytes(b'incomplete')

            with patch.multiple(dependencies, CACHE=root / 'cache', ARCHIVES=root / 'archives', LOCK={'bad': pin}), \
                    patch.object(dependencies.subprocess, 'run', side_effect=download):
                with self.assertRaisesRegex(RuntimeError, 'SHA-256'):
                    dependencies.package('bad')
            self.assertEqual(list((root / 'archives').iterdir()), [])
            self.assertEqual(list((root / 'cache').iterdir()), [])

    def test_cached_archive_recreates_view_without_network(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / 'fixture.zip'
            with zipfile.ZipFile(source, 'w') as archive:
                archive.writestr('odin_ui/LICENSE', b'fixture')
            digest = hashlib.sha256(source.read_bytes()).hexdigest()
            source.rename(root / digest)
            pin = dict(url='https://example.invalid/ui.zip', sha256=digest)
            with patch.multiple(dependencies, CACHE=root, ARCHIVES=root, LOCK={'odin-ui': pin}), \
                    patch.object(dependencies, 'fetch', side_effect=AssertionError('unexpected download')):
                target = dependencies.package('odin-ui')
                shutil.rmtree(target)
                self.assertEqual((dependencies.package('odin-ui') / 'LICENSE').read_bytes(), b'fixture')
