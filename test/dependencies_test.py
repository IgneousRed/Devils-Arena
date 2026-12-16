"""Public setup must authenticate inputs and retain them across clean builds."""
import hashlib
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from tool import dependencies


class DependencyTest(unittest.TestCase):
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
