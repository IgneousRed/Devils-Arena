#!/usr/bin/env python3
"""Run the selected standalone fuzz tool and verify only its safe setup/coverage summary."""
import argparse
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

if __package__:
    from . import dependencies, local_deps
else:
    import dependencies, local_deps


ROOT = Path(__file__).resolve().parent.parent
WORK = ROOT / '.work' / 'fuzz'
STORE = ROOT / '.local' / 'fuzz'


def locked_setup(sources=None):
    # Both the direct CLI and shell entry use the verified application compiler.
    # The selected tool builds its matching scanner, never an ambient override.
    sources = sources or {}
    environment = {key: os.environ[key] for key in ('HOME', 'TMPDIR', 'LANG') if key in os.environ}
    environment.update(dependencies.compiler(sources.get('odin-ui')))
    tool = (sources.get('odin-fuzz') or dependencies.package('odin-fuzz')) / 'odin-fuzz'
    if not tool.is_file(follow_symlinks=False):
        raise RuntimeError('Missing locked odin-fuzz entry point')
    llvm = '/opt/homebrew/opt/llvm/bin'
    lld = '/opt/homebrew/opt/lld/bin'
    environment.update(ODIN_FUZZ_LLVM_BIN=llvm, ODIN_FUZZ_LLD_BIN=lld,
                       ODIN_FUZZ_SCANNER_CACHE=str(dependencies.CACHE / 'scanner'),
                       PATH=os.pathsep.join([llvm, lld, environment['ODIN_ROOT'],
                                            '/usr/bin', '/bin', '/usr/sbin', '/sbin']))
    return str(tool), environment['ODIN'], environment


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--budget', type=float, default=30)
    parser.add_argument('--seed', type=int, default=1)
    parser.add_argument('--thread-count', type=int, default=os.environ.get('ODIN_THREAD_COUNT', '2'),
                        help='positive target compiler thread count (default: ODIN_THREAD_COUNT or 2)')
    args = parser.parse_args()
    if sys.platform != 'darwin':
        parser.error('odin-fuzz commit checks require macOS; this is not a skipped/pass result')
    if not math.isfinite(args.budget) or args.budget <= 0:
        parser.error('--budget must be positive')
    if args.thread_count <= 0:
        parser.error('--thread-count must be positive')
    sources = local_deps.select([])
    tool, odin, environment = locked_setup(sources)
    store = STORE / 'development' if sources else STORE
    if sources:
        print('Development campaign only. Official checks require published pins.', file=sys.stderr)
    WORK.mkdir(parents=True, exist_ok=True)
    command = [sys.executable, '-B', tool]
    # Generate seeds/configuration in a private copy. Never replace files used by
    # an active development session, and include uncommitted application changes.
    with tempfile.TemporaryDirectory(prefix='project-', dir=WORK) as temporary:
        if 'odin-fuzz' in sources:
            environment['ODIN_FUZZ_SCANNER_CACHE'] = str(Path(temporary) / 'scanner')
        subprocess.run([*command, 'doctor', '--odin', odin], check=True, env=environment)
        subprocess.run([sys.executable, str(ROOT / 'tool/prepare_dependencies.py')], check=True, env=environment)
        project = Path(temporary) / 'project'
        shutil.copytree(ROOT, project, symlinks=True, ignore=lambda _, names: [
            name for name in names if name.startswith('.') or name in ('binaries', '__pycache__', 'node_modules')])
        # Hidden dependency views are excluded by the upstream snapshotter.
        # Materialize the selected payload under an ordinary relative collection.
        ui = project / 'dependency/odin_ui'
        if ui.exists() or ui.is_symlink():
            if ui.is_symlink():
                ui.unlink()
            else:
                shutil.rmtree(ui)
        shutil.copytree(sources.get('odin-ui', ROOT / '.local/vendor/odin_ui'), ui)
        config = json.loads((project / 'odin-fuzz.json').read_text())
        config.setdefault('collections', {})['odin_ui'] = 'dependency/odin_ui'
        environment = dict(environment, ODIN_UI_SOURCE=str(ui))
        build = subprocess.check_output([
            sys.executable, str(project / 'tool/version.py'), odin, '-debug',
            *config.get('odin_flags', [])], text=True, env=environment).strip()
        config.setdefault('odin_flags', []).append(f'-define:APPLICATION_VERSION={build}')
        (project / 'odin-fuzz.json').write_text(json.dumps(config, indent=2) + '\n')
        generator = Path(temporary) / 'headless'
        subprocess.run([odin, 'build', str(project / 'app/headless'), '-debug',
                        f'-thread-count:{args.thread_count}',
                        *config['odin_flags'], f'-collection:odin_ui={ui}', f'-out:{generator}'], check=True, env=environment)
        seed = subprocess.check_output([str(generator), '--example-inputs'], env=environment)
        if len(seed) > 4096:
            raise RuntimeError('Valid replay seed exceeds the documented odin-fuzz input limit')
        seeds = project / 'fuzz'
        seeds.mkdir(exist_ok=True)
        (seeds / 'replay.json').write_bytes(seed)
        store.mkdir(parents=True, exist_ok=True)
        reports = Path(tempfile.mkdtemp(prefix='check-', dir=WORK))
        accepted = False
        try:
            setup = {
                'application_build': build, 'seed': args.seed, 'thread_count': args.thread_count,
                'odin': odin, 'tool': tool, 'source': dependencies.LOCK['odin-fuzz'],
                'compiler': dependencies.LOCK['odin']['revision'],
            }
            if sources:
                setup['local'] = {name: path.name for name, path in sources.items()}
                if 'odin-fuzz' in sources:
                    setup['source'] = {'local': sources['odin-fuzz'].name}
            (reports / 'setup.json').write_text(json.dumps(setup, indent=2) + '\n')
            status = subprocess.call([
                *command, 'explore', str(project), '--odin', odin,
                '--work-dir', str(reports), '--corpus-dir', str(store / 'corpus' / build),
                '--budget', str(args.budget), '--seed', str(args.seed),
                '--thread-count', str(args.thread_count)], env=environment)
            created = list(reports.glob('runs/*/summary.json'))
            if len(created) != 1:
                raise RuntimeError('Expected one safe odin-fuzz summary; check tool setup and supported output contract')
            summary_bytes = created.pop().read_bytes()
            summary = json.loads(summary_bytes)
            (store / 'latest-summary.json').write_bytes(summary_bytes)
            shutil.copyfile(reports / 'setup.json', store / 'latest-setup.json')
            if status == 1 or summary['finding_count'] > 0 or summary['status'] == 'findings':
                print(f"Fuzz check found {summary['finding_count']} confirmed findings. Stop for authorized triage.", file=sys.stderr)
                return 1
            if status != 0 or summary['status'] != 'ok':
                print('Fuzz check did not complete; inspect summary.json for setup and infrastructure checks.', file=sys.stderr)
                return 2
            applications = summary['applications']
            if len(applications) != 1 or applications[0]['path'] != 'app/headless':
                raise RuntimeError('Fuzz summary does not cover the configured application')
            app = applications[0]
            if (app['status'] != 'explored' or app['coverage_mode'] != 'llvm_sancov' or
                    app['executions'] < 1 or app['first_party_edges_hit'] < 1 or
                    app['ordinary_or_unclassified_exits'] >= app['executions'] or
                    app['timeouts'] or app['workspace_errors'] or app['unconfirmed_withheld']):
                raise RuntimeError('Fuzz check has failures, incomplete execution or missing coverage guidance; inspect summary.json for setup and infrastructure checks')
            print(f"Fuzz check passed: {app['executions']} cases, {app['first_party_edges_hit']} edges; "
                  f"loaded {app['corpus_loaded']} corpus cases. Coverage is limited to the headless combat application.")
            accepted = True
            return 0
        finally:
            if accepted:
                # No findings: source captures and binaries are disposable. Keep
                # reusable corpus and the latest safe setup/coverage summary only.
                shutil.rmtree(reports)
            else:
                # Keep opaque evidence with its own setup identity outside disposable scratch.
                triage = STORE / 'triage'
                triage.mkdir(exist_ok=True)
                shutil.move(reports, triage / reports.name)


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, RuntimeError, TypeError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(f'odin-fuzz check failed: {error}', file=sys.stderr)
        sys.exit(2)
