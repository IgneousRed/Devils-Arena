# Dependency provenance

The exact source revisions and NAR hashes live in `flake.lock`. The shared catalog
and launcher use `nix-deps` 0.2.0 (`edc0d5056a495abe2a5600940b1be4be203a5431`);
`nixpkgs` follows that input. Only the two first-party bootstrap files are copied
under `tool/`, authenticated offline by `nix-project-dev.lock.json`. Their MIT
license is retained at [license/nix-deps-LICENSE](license/nix-deps-LICENSE).

1. Odin Lint 0.8.0: `7869b3670bb2209c8525852f7941e5f9dd4422cd`. Its canonical Nix
   recipe is imported from that same input; `odin-lint.lock.json` must agree.
2. Odin Fuzz 0.7.0: `c76c31cda00c32c5bc3a5b39a79408be718c163f`. The canonical
   patch-free Nix package owns its compiler/scanner boundary; it is lazy outside
   the optional fuzz profile. Consult its published GUIDE, not implementation.
3. Odin UI 0.2.15: `675efdc870e494af9719567e758088f7aa615bf5`. The consumer ZIP is
   [odin_ui-v0.2.15.zip](https://github.com/IgneousRed/odin-ui/releases/download/v0.2.15/odin_ui-v0.2.15.zip),
   SHA-256 `21bf8f5a8d44451bb7dfe01ca3412cc708b1224d8ad97d99762c470c324e5802`.
   `nix/odin-ui.nix` uses the same immutable source's canonical package recipe.
   `tool/prepare_dependencies.py` atomically creates `.local/vendor/odin_ui/` as
   ordinary, unmodified files. The MIT license remains there and in web output
   as `ODIN-UI-LICENSE.txt`; builds do not modify the pristine Nix payload.

SDK, WebAssembly Raylib and browser recipes come from that same locked UI source;
native Odin/LLVM/Python/Git and the package catalog come from `nix-deps`. Sources
and all license/provenance declarations are reproducible from a fresh checkout or
source archive, with Nix as the one-time prerequisite. There are no tracked vendor
copies, required sibling checkouts, personal skills, ambient tool discovery or
separate dependency bootstrap/cache. Platform and application contracts are in
[the setup guide](../README.md#shared-dependency-management).
