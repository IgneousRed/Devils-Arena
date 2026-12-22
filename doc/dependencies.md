# Build inputs

Run [setup](../README.md#setup) from this source tree. The
[download lock](../tool/dependencies.json) records HTTPS URLs and SHA-256
digests. Only archives for the current platform and requested target are used.

- **Odin**: [dev-2026-12](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12)
  at `709b1cf510c95f4890976aae2f57e06e2efde230`, including native Raylib.
  On Apple Silicon, [odin-path](../tool/odin-path) verifies the public source archive
  and builds against Homebrew LLVM and LLD 23.1.8 (both formula revision 0)
  and Command Line Tools 27.2 (Apple Clang 21.0.0, `clang-2100.4.1.1`). It validates the installed compiler and
  libraries against a known tree digest. Keep the retained source archive and
  toolchain under `~/.local/share/dev-pool/odin/` intact. A mismatched installation
  stops setup rather than selecting another compiler. Linux x86-64 uses the
  SHA-256-locked upstream release archive for the same revision.
- **Web**: Emscripten 7.0.5's official SDK (including LLVM and Binaryen), Node
  26.15.1 and Raylib 6.2. A matching installed Node is reused; otherwise setup
  downloads the official binary. Web output includes Raylib's license.
- **Odin UI**: [0.2.20](https://github.com/IgneousRed/odin-ui/releases/tag/v0.2.20).
  Setup copies the verified release ZIP contents, including its license, into
  the generated collection. It never modifies the source package.
- **Lint**: the [source lock](../odin-lint.lock.json) selects the exact public
  [Odin Lint 0.9.0](https://github.com/IgneousRed/odin-lint/blob/4b21678bc0c414f544dd4db9e0fd41f74e8fa732/doc/integration.md)
  commit. The matching runner is verified by SHA-256 and retained in
  `~/.local/share/devils-arena/`. It retains the exact source objects and
  compiler-specific executable under `~/.local/share/dev-pool/odin-lint/`
  for offline rebuilds. The compiler bootstrap and standalone publication
  checker are distributed under [the MIT license](license/bootstrap-LICENSE).
- **Headless campaign**: the locked Odin Fuzz 0.8.1 public archive supplies
  the Python entry point. It builds its scanner on demand with the verified
  Odin compiler. Use the same Homebrew LLVM and LLD as the compiler setup.
  The [consumer guide](https://github.com/IgneousRed/odin-fuzz/blob/v0.8.1/GUIDE.md)
  describes the build and coverage requirements.
- **Browser checks**: npm installs the [locked modules](../tool/package-lock.json)
  in the per-user `devils-arena/browser/` cache keyed by lock digest. Playwright
  installs its pinned Chromium headless shell and WebKit by default. Chromium
  runs with its sandbox enabled. An existing Node installation must include npm.
  On Apple Silicon macOS, set `PROJECT_CHROME_HEADLESS_SHELL` to the absolute
  path of a trusted, signed Chrome Headless Shell to replace Chromium only.
  The launcher checks the signature and the executable's SHA-256 against
  `signedSha256` in the adjacent `receipt.json`, which must also contain a
  four-part `version`, `archiveSha256` and `sourceSha256`. Invalid overrides
  stop setup. Unset the variable to use the pinned shell.

## Local inputs

The [launcher](../README.md#shared-dependency-management) accepts explicit
`odin-ui`, `odin-lint` and `odin-fuzz` paths. Without them it uses the published
pins. A missing, linked or invalid input fails setup rather than selecting another
source. Only use trusted checkouts: local tools run code from them.

To inspect the same selection without executing it, use `./tool/check-deps --offline`
with the same `--local NAME=PATH` options or ignored configuration. The check
hashes the public payload, including uncommitted edits, without creating
snapshots or seeding caches. Checkout hashes identify content, not release order.

- A directory selects a development snapshot under `.local/vendor/<name>/<sha256>/`.
  The launcher prints its content hash and nested commands reuse that snapshot.
  UI uses the four release packages, license, version and migration and vendoring
  docs. The pinned `.local/vendor/odin_ui/` view stays separate. The linter builds
  from local Odin sources with the project compiler in a separate binary cache.
  Local Odin Fuzz must target the same compiler and builds its scanner from source.
- A file must match the published SHA-256: the UI release ZIP, the pinned Fuzz
  source tarball or the locked Lint Python runner. This seeds the ordinary
  verified cache. The runner still needs its pinned Git objects or cached binary
  to work offline.

Checkout campaigns write to `.local/fuzz/development/`, never the pinned results.
They do not satisfy required fuzz or release checks. Remove checkout overrides
and start outside any local development shell for `tool/commit-check.sh full`
or `tool/commit-check.sh browser`. Both reject development inputs.

## Offline builds

Setup retains verified archives under `~/.local/share/devils-arena/archives/`.
Tools can be unpacked again without downloading them if their copies are removed from
`~/Library/Caches/devils-arena/` on macOS or `~/.cache/devils-arena/` on Linux.
Keep project-specific SDK caches and WebGL libraries in `.local/web/`.
Once setup has finished for a target, removing `.work/build/` and running
`./tool/build.sh native`, `./tool/build.sh debug` or `./tool/build.sh`
does not require network access. Deleting the dependency caches, changing
pins or adding a target can require setup again. Browser installation,
online update checks, review and publication are separate from game builds.
