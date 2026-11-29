# Dependency provenance

## nix-deps launcher (nix-project-dev)

`scripts/dev` and `scripts/environment-exec.py` are unmodified vendored runtime
files from [`nix-deps`](https://github.com/IgneousRed/nix-deps) 0.1.1, commit
`9c5fa45ce0e713b14e0b8bcde6bec9c666f67478`. Their hashes are recorded in
[`nix-project-dev.lock.json`](../nix-project-dev.lock.json) and checked offline by
the project tests. The owner is not needed for activation. Its MIT license is
retained in [`nix-project-dev/LICENSE`](nix-project-dev/LICENSE).

## Odin UI

The application consumes the unmodified source package declared in
[`nix/odin-ui.nix`](../nix/odin-ui.nix), through generated `.vendor/odin_ui/`.
The canonical source-package recipe verifies the selected version and retains
upstream files/licenses; `tools/prepare_dependencies.py` publishes the ordinary-file
view atomically. Selected payload provenance:

1. Version: 0.2.13
2. Repository: https://github.com/IgneousRed/odin-ui
3. Immutable revision: `dedc26bb6653048bdb49877c846bcd782b384a3c`
4. ZIP: https://github.com/IgneousRed/odin-ui/releases/download/v0.2.13/odin_ui-v0.2.13.zip
5. ZIP SHA-256: `2f22356d1c5c453dc115e4a6a56f419685d24c8501728e8b08242f54fcde035e`
6. Published checksums: https://github.com/IgneousRed/odin-ui/releases/download/v0.2.13/SHA256SUMS.txt
7. License: MIT; retained as `.vendor/odin_ui/LICENSE` and web `ODIN-UI-LICENSE.txt`.

Tracked `vendor/odin_ui/` retains upstream metadata and notices only; the active
library source comes from the generated locked view above.

Application-specific UI remains outside this package; the retained compatibility
API remains in use.

## Native and WebAssembly dependencies

`flake.lock` and the canonical expressions under `nix/` select Odin, matching
native Raylib, the WebAssembly Raylib recipe, SDK, Node and browser tools. No
installed Homebrew version or project-local source resolver selects runtime
dependencies. See [setup and dependency management](../README.md#shared-dependency-management).
