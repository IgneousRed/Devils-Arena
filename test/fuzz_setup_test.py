import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tool import run_odin_fuzz as runner


class FuzzSetupTest(unittest.TestCase):
    def test_direct_setup_selects_locked_toolchain_and_ignores_substitutes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tool = root / 'odin-fuzz'
            tool.touch()
            compiler = {'ODIN': '/chosen/odin', 'ODIN_ROOT': '/chosen', 'ODIN_UI_SOURCE': '/chosen/ui'}
            overrides = {'ODIN': '/other/compiler', 'ODIN_FUZZ_SCANNER': '/other/scanner',
                         'PATH': '/untrusted', 'ODIN_FUZZ_LLVM_BIN': '/other/llvm',
                         'ODIN_FUZZ_SCANNER_CACHE': '/other/cache', 'SDKROOT': '/other/sdk'}
            with patch.dict(os.environ, overrides), patch.object(runner.dependencies, 'compiler', return_value=compiler), \
                    patch.object(runner.dependencies, 'package', return_value=root) as package:
                selected, odin, env = runner.locked_setup()
                package.assert_called_once_with('odin-fuzz')
                self.assertEqual(selected, str(tool))
                self.assertEqual(odin, compiler['ODIN'])
                self.assertEqual(env['ODIN_ROOT'], compiler['ODIN_ROOT'])
                self.assertNotIn('ODIN_FUZZ_SCANNER', env)
                self.assertNotIn('SDKROOT', env)
                self.assertNotIn('/untrusted', env['PATH'])
                self.assertNotIn('/other', env['ODIN_FUZZ_SCANNER_CACHE'])
                self.assertEqual(env['PATH'].split(os.pathsep)[:2],
                                 [env['ODIN_FUZZ_LLVM_BIN'], env['ODIN_FUZZ_LLD_BIN']])
                tool.unlink()
                with self.assertRaisesRegex(RuntimeError, 'Missing locked'):
                    runner.locked_setup()

    def test_unavailable_compiler_stops_before_tool_setup(self):
        with patch.object(runner.dependencies, 'compiler', side_effect=RuntimeError('not installed')), \
                patch.object(runner.dependencies, 'package') as package:
            with self.assertRaisesRegex(RuntimeError, 'not installed'):
                runner.locked_setup()
            package.assert_not_called()


class FuzzStorageTest(unittest.TestCase):
    def campaign(self, status, local=False):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        ui = root / '.local/vendor/odin_ui'
        ui.mkdir(parents=True)
        (ui / 'LICENSE').write_text('synthetic fixture')
        (root / 'odin-fuzz.json').write_text('{"applications":[]}')
        (root / '.private').mkdir()
        (root / '.private' / 'do-not-copy.txt').write_text('synthetic private marker')
        (root / 'AGENTS.md').write_text('synthetic public instructions')
        work, store = root / '.work/fuzz', root / '.local/fuzz'
        environment = {}
        sources = {'odin-fuzz': root / 'local-tool'} if local else {}

        def explore(args, env):
            if local:
                self.assertTrue(Path(env['ODIN_FUZZ_SCANNER_CACHE']).is_relative_to(work))
            self.assertEqual(args[args.index('--thread-count') + 1], '1')
            self.assertEqual(args[:4], [runner.sys.executable, '-B', '/synthetic/tool', 'explore'])
            project = Path(args[4])
            self.assertFalse((project / '.private').exists())
            self.assertTrue((project / 'AGENTS.md').is_file())
            corpus = Path(args[args.index('--corpus-dir') + 1])
            self.assertTrue(corpus.is_relative_to(store))
            corpus.mkdir(parents=True)
            (corpus / 'synthetic-case').write_bytes(b'synthetic fixture')
            reports = Path(args[args.index('--work-dir') + 1])
            run = reports / 'runs/synthetic-run'
            run.mkdir(parents=True)
            (run / 'summary.json').write_text(json.dumps({
                'status': 'ok' if status == 0 else 'error', 'finding_count': 0,
                'applications': [{'path': 'app/headless', 'status': 'explored',
                                  'coverage_mode': 'llvm_sancov', 'executions': 2,
                                  'first_party_edges_hit': 1, 'corpus_loaded': 0,
                                  'ordinary_or_unclassified_exits': 0, 'timeouts': 0,
                                  'workspace_errors': 0, 'unconfirmed_withheld': 0}],
            }))
            (run / 'synthetic-staging').write_text('disposable on success')
            return status

        with patch.multiple(runner, ROOT=root, WORK=work, STORE=store), \
                patch.object(runner.local_deps, 'select', return_value=sources), \
                patch.object(runner, 'locked_setup', return_value=('/synthetic/tool', '/synthetic/odin', environment)), \
                patch.object(runner.sys, 'platform', 'darwin'), \
                patch.object(runner.sys, 'argv', ['fuzz-check', '--thread-count', '1']), \
                patch.object(runner.subprocess, 'run') as run, \
                patch.object(runner.subprocess, 'check_output', side_effect=['synthetic-build', b'{}']) as output, \
                patch.object(runner.subprocess, 'call', side_effect=explore):
            self.assertEqual(runner.main(), status)
        generator_calls = [c.args[0] for c in run.call_args_list if len(c.args[0]) > 1 and c.args[0][1] == 'build']
        self.assertEqual(output.call_args.args[0][-1], '--example-inputs')
        self.assertEqual(len(generator_calls), 1)
        self.assertIn('-thread-count:1', generator_calls[0])
        self.assertEqual(list(work.iterdir()), [])
        if local:
            self.assertFalse((store / 'latest-summary.json').exists())
            store /= 'development'
        self.assertTrue((store / 'latest-summary.json').is_file())
        self.assertEqual(next((store / 'corpus').rglob('synthetic-case')).read_bytes(), b'synthetic fixture')
        return store

    def test_local_scanner_and_evidence_are_separate_from_published_checks(self):
        store = self.campaign(0, local=True)
        setup = json.loads((store / 'latest-setup.json').read_text())
        self.assertEqual(setup['source'], {'local': 'local-tool'})

    def test_clean_campaign_keeps_corpus_not_staging(self):
        store = self.campaign(0)
        self.assertFalse((store / 'triage').exists())
        self.assertFalse(list(store.rglob('synthetic-staging')))

    def test_unsuccessful_campaign_preserves_restricted_evidence_outside_work(self):
        store = self.campaign(2)
        retained = next((store / 'triage').iterdir())
        self.assertTrue((retained / 'runs/synthetic-run/synthetic-staging').is_file())
        self.assertEqual(json.loads((retained / 'setup.json').read_text())['source'],
                         runner.dependencies.LOCK['odin-fuzz'])
