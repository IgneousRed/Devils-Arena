"""Consumer wiring for the shared guard and this project's outgoing-ref policy."""
import hashlib
import json
import os
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


GUARD = Path(__file__).resolve().parents[1] / 'tool/check-outgoing.py'


class PublicationTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.environment = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
        self.git('init', '-q', '-b', 'main')
        for path, content in {
            'AGENTS.md': 'Portable public maintenance fixture\n',
            'LICENSE': 'Synthetic license fixture\n', 'VERSION': '0.1.1\n',
            '.gitignore': '.private/\n.local/\n.work/\n',
            '.gitattributes': '.private export-ignore\n.local export-ignore\n.work export-ignore\n',
        }.items():
            self.write(path, content)
        self.commit()

    def git(self, *args):
        return subprocess.check_output(['git', '-c', 'core.hooksPath=/dev/null',
            '-c', 'user.name=Synthetic fixture', '-c', 'user.email=fixture@example.invalid', *args],
            cwd=self.root, env=self.environment, text=True).strip()

    def write(self, path, content):
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content)

    def commit(self):
        self.git('add', '-f', '.')
        self.git('commit', '-q', '-m', 'synthetic fixture')
        return self.git('rev-parse', 'HEAD')

    def outgoing(self, local='refs/heads/main', oid=None, remote=None, previous=None):
        line = f'{local} {oid or self.git("rev-parse", "HEAD")} {remote or local} {previous or "0" * 40}\n'
        return subprocess.run([sys.executable, str(GUARD)], input=line, cwd=self.root,
            env=self.environment, text=True, capture_output=True)

    def test_shared_guard_uses_index_and_allows_public_instructions(self):
        accepted = subprocess.run([str(GUARD.with_name('check-publication')), '--staged'], cwd=self.root,
            env=self.environment, capture_output=True, text=True)
        self.assertEqual(accepted.returncode, 0, accepted.stderr)
        self.write('design/draft.md', 'synthetic private fixture')
        self.git('add', 'design')
        self.write('.local/data/private.txt', 'synthetic local fixture')
        self.git('add', '-f', '.local')
        (self.root / '.local/data/private.txt').unlink()
        rejected = subprocess.run([str(GUARD.with_name('check-publication')), '--staged'], cwd=self.root,
            env=self.environment, capture_output=True, text=True)
        self.assertNotEqual(rejected.returncode, 0)
        self.assertIn('design/draft.md: reserved/private/local', rejected.stderr)
        self.assertIn('.local/data/private.txt: reserved/private/local', rejected.stderr)

    def test_only_portable_examples_and_public_files_pass(self):
        self.write('README.md', 'Use /home/example/project or /Users/shared/project.\n')
        self.commit()
        self.assertEqual(self.outgoing().returncode, 0)
        for path, content, category in [
            ('unexpected.txt', 'fixture', 'unclassified'),
            ('doc/notes.md', 'fixture', 'unclassified'),
            ('README.md', '/Users/' + 'fixture/project', 'personal machine'),
            ('README.md', 'ghp_' + 'a' * 36, 'possible secret'),
            ('README.md', '`' + '.private' + '/` is a hidden folder', 'private guidance'),
            ('AGENTS.md', 'Read ' + '/'.join(('.private', 'AGENTS.md')), 'private guidance'),
            ('AGENTS.md', ' '.join(('Delegate', 'to the selected model')), 'workflow'),
        ]:
            with self.subTest(path=path, category=category):
                self.write(path, content)
                self.git('add', path)
                result = subprocess.run([str(GUARD.with_name('check-publication')), '--staged'],
                    cwd=self.root, env=self.environment, capture_output=True, text=True)
                self.assertEqual(result.returncode, 1)
                self.assertIn(category, result.stderr)
                self.assertNotIn(content, result.stderr)
                self.git('reset', '-q', 'HEAD', '--', path)

    def test_removed_guidance_and_tag_messages_are_checked(self):
        pointer = '/'.join(('.private', 'AGENTS.md'))
        self.git('tag', '-a', 'v0.1.1', '-m', pointer)
        result = self.outgoing(local='refs/tags/v0.1.1', oid=self.git('rev-parse', 'v0.1.1'))
        self.assertIn('tag: private guidance', result.stderr)
        self.write('README.md', pointer)
        self.commit()
        self.git('rm', 'README.md')
        self.commit()
        result = self.outgoing()
        self.assertIn('README.md: private guidance', result.stderr)

    def test_historical_private_path_is_rejected_after_tip_removal(self):
        clean = self.git('rev-parse', 'HEAD')
        for folder in ['design', 'todo', 'rework']:
            with self.subTest(folder=folder):
                self.write(folder + '/draft.md', 'synthetic private fixture')
                self.commit()
                (self.root / folder / 'draft.md').unlink()
                self.commit()
                result = self.outgoing()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(folder + '/draft.md: reserved/private/local', result.stderr)
                self.git('reset', '--hard', clean)

    def test_reclassified_blob_cannot_return_under_public_name(self):
        self.write('doc/gameplay.md', 'synthetic previously reclassified fixture')
        self.commit()
        oid = self.git('rev-parse', 'HEAD:doc/gameplay.md')
        # An isolated test-owned guard uses a synthetic portable denylist.
        self.write('guard/check-outgoing.py', GUARD.read_text())
        shutil.copy(GUARD.with_name('check-publication'), self.root / 'guard')
        self.write('guard/publication-denylist.json', json.dumps({'fingerprints': [hashlib.sha256(oid.encode()).hexdigest()]}))
        with patch(__name__ + '.GUARD', self.root / 'guard/check-outgoing.py'):
            result = self.outgoing()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('history contains reclassified', result.stderr)

    def test_unapproved_refs_are_rejected_without_resolution(self):
        for name in ['refs/session/not-publishable', 'refs/undo/not-publishable', 'refs/original/backup', 'refs/heads/topic']:
            result = self.outgoing(local=name)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('approved outgoing', result.stderr)

    def test_release_tag_is_new_and_matches_main_and_version(self):
        main = self.git('rev-parse', 'HEAD')
        self.git('tag', '-a', 'v0.1.1', '-m', 'Synthetic release')
        tag = self.git('rev-parse', 'refs/tags/v0.1.1')
        accepted = self.outgoing(local='refs/tags/v0.1.1', oid=tag)
        self.assertEqual(accepted.returncode, 0, accepted.stderr)
        self.assertEqual(self.outgoing().returncode, 0)
        for name, oid, previous in [('refs/tags/v9.9.9', main, None), ('refs/tags/v0.1.1', tag, tag)]:
            result = self.outgoing(local=name, oid=oid, previous=previous)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('approved outgoing', result.stderr)
