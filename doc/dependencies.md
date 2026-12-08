# Dependency provenance

The exact source revisions and NAR hashes live in `flake.lock`. The shared catalog
and launcher use `nix-deps` 0.2.1 (`0d2b4c7d450a71fed63451317389c0278f60bd01`);
`nixpkgs` follows that input. Only the two first-party bootstrap files are copied
under `tool/`, authenticated offline by `nix-project-dev.lock.json`. Their MIT
license is retained at [license/nix-deps-LICENSE](license/nix-deps-LICENSE).

1. Odin Lint 0.8.1: `7f25135cc9c686f70200f26e63a104dd25ff836b`. Its canonical Nix
   recipe is imported from that same input; `odin-lint.lock.json` must agree.
2. Odin Fuzz 0.7.1: `3dcac262fd40b90ff08cc287472c6eab8d379311`. The canonical
   patch-free Nix package owns its compiler/scanner boundary; it is lazy outside
   the optional fuzz profile. Consult its published GUIDE, not implementation.
3. Odin UI 0.2.16: `cf938c1af20c3f38e508967b8297ca851b430cbb`. The consumer ZIP is
   [odin_ui-v0.2.16.zip](https://github.com/IgneousRed/odin-ui/releases/download/v0.2.16/odin_ui-v0.2.16.zip),
   SHA-256 `dce67b2bb676f8e51682b6c5e5da89e69e02721d6d8d42a37dd31701b6c1e2cb`.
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
