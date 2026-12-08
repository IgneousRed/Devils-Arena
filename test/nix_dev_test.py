"""Offline vendored-launcher identity and consumer-specific storage/privacy contracts."""
import hashlib
import json
import os
from pathlib import Path
import stat
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class LauncherContractTests(unittest.TestCase):
    def test_vendored_launcher_matches_lock(self):
        lock = json.loads((ROOT / 'nix-project-dev.lock.json').read_text())
        self.assertEqual(lock['source'], 'nix-project-dev')
        self.assertRegex(lock['revision'], r'\A[0-9a-f]{40}\Z')
        self.assertEqual(set(lock['sha256']), {'tool/dev', 'tool/environment-exec.py'})
        for relative, expected in lock['sha256'].items():
            with self.subTest(path=relative):
                path = ROOT / relative
                self.assertFalse(path.is_symlink())
                self.assertTrue(path.stat().st_mode & stat.S_IXUSR)
                self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(), expected)

    def test_reserved_sources_are_rejected_before_nix(self):
        with tempfile.TemporaryDirectory(prefix='launcher-privacy-') as temporary:
            project = Path(temporary) / 'source archive with spaces'
            (project / 'tool').mkdir(parents=True)
            (project / 'nix').mkdir()
            (project / 'code').mkdir()
            launcher = project / 'tool/dev'
            launcher.write_bytes((ROOT / 'tool/dev').read_bytes())
            launcher.chmod(0o755)
            for name in ('flake.nix', 'flake.lock'):
                (project / name).write_text('{}\n')
            for relative in ('.local/private.txt', 'code/.local/private.txt'):
                (project / relative).parent.mkdir(parents=True, exist_ok=True)
                (project / relative).write_text('synthetic local fixture\n')
            tools = Path(temporary) / 'tool'
            tools.mkdir()
            nix = tools / 'nix'
            nix.write_text('#!/bin/sh\n: > "$TEST_NIX_CALLED"\nexit 99\n')
            nix.chmod(0o755)
            called = Path(temporary) / 'nix-called'
            environment = os.environ | {
                'PATH': str(tools) + os.pathsep + '/usr/bin:/bin:/usr/sbin:/sbin',
                'TEST_NIX_CALLED': str(called),
            }
            for entry in ('.local', 'code'):
                with self.subTest(entry=entry):
                    (project / 'nix/source-files').write_text(entry + '\n')
                    result = subprocess.run([str(launcher), '--eval', 'fixture', '--raw'],
                        env=environment, text=True, capture_output=True, timeout=10)
                    self.assertEqual(result.returncode, 2, result.stderr)
                    self.assertFalse(called.exists())
                    self.assertEqual(list((project / '.work/nix').glob('stage.*')), [])

    def test_new_capture_registers_indirect_root_without_replacing_existing_root(self):
        with tempfile.TemporaryDirectory(prefix='capture-root-') as temporary:
            directory = Path(temporary).resolve()
            environment = directory / 'immutable environment'
            (environment / 'share').mkdir(parents=True)
            (environment / 'share/project-environment.json').write_text('{}\n')
            tools = directory / 'tool'
            tools.mkdir()
            nix_store = tools / 'nix-store'
            nix_store.write_text('#!/bin/sh\nset -eu\n'
                'printf \'%s\\n\' "$@" > "$TEST_NIX_STORE_ARGUMENTS"\n'
                'ln -s "$5" "$2"\n')
            nix_store.chmod(0o755)
            arguments = directory / 'arguments'
            capture = directory / 'new capture'
            capture.mkdir()
            link = capture / 'nix-environment'
            command = [str(ROOT / 'tool/retain-nix-environment'), str(link)]
            exported = os.environ | {
                'PATH': str(tools) + os.pathsep + '/usr/bin:/bin:/usr/sbin:/sbin',
                'PROJECT_NIX_ENVIRONMENT': str(environment),
                'TEST_NIX_STORE_ARGUMENTS': str(arguments),
            }
            result = subprocess.run(command, env=exported, text=True,
                                    capture_output=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(link.resolve(), environment)
            recorded = arguments.read_bytes()
            self.assertEqual(recorded.decode().splitlines(),
                ['--add-root', str(link), '--indirect', '--realise', str(environment)])
            result = subprocess.run(command, env=exported, text=True,
                                    capture_output=True, timeout=10)
            self.assertEqual(result.returncode, 2, result.stderr)
            self.assertEqual(link.resolve(), environment)
            self.assertEqual(arguments.read_bytes(), recorded)


if __name__ == '__main__':
    unittest.main()
