# Devil's Arena maintenance

## Architecture and state

Read [ARCHITECTURE.md](ARCHITECTURE.md) and [implemented gameplay](doc/gameplay.md)
before changing behavior. The primary target is browser WebAssembly with Odin and
raylib; native and windowless `app/headless/` targets remain supported.

1. Keep the functional relational graph acyclic: effects use
   procedures/engine/functions/views/state; procedures use
   engine/functions/views/state/catalog; functions use
   views/state/catalog/migrations; engine uses state/catalog; views and migrations
   use state/catalog; state uses catalog. Catalog has no project dependencies.
2. Only engine owns the live store. Prepare private transaction data, validate
   automatically and publish atomically. Functions do not mutate shared state,
   advance RNG or perform I/O. Views/state are definitions, not renderers.
3. Record new game-facing inputs and external results before consumption at the
   frame/effect boundary. Playback uses recorded results, not player-storage I/O.
   Replays require their matching source/toolchain/build; do not add cross-version
   replay conversion.
4. Preserve native saves/recordings and browser storage keys, origin and active
   reload behavior. Schema/meaning changes need explicit pure versioned migrations
   under `src/migrations/`, validation before publication and retention of original
   snapshots. Keep player saves, reload recovery and replay compatibility separate.
   Retire migration source only after deliberately dropping that source version.
5. `script/run.sh` always launches debug builds. Never replace a working dev build
   after a failed build/restore or silently reset active progress. The dev server's
   `/__dev/status` endpoint permits a narrow project-session check when needed.

## Tools and verification

Nix is the one-time prerequisite. Use `tool/dev` and the pinned `nix-deps` catalog,
not ambient tools or a parallel bootstrap. `nix/source-files` limits evaluation
inputs; use `tool/dev --eval ATTRIBUTE` instead of a populated-project `path:`
reference. The two hash-locked launcher files are the narrow first-party bootstrap
copy exception. All other dependency sources/recipes come from immutable inputs;
Odin UI is a generated ordinary-file view at `.local/vendor/odin_ui/`.

1. After code edits run `ODIN_THREAD_COUNT=1 ODIN_LINT_THREAD_COUNT=1 ./tool/lint.sh`.
   It checks native, browser development/release, headless and schema targets, plus
   Odin tests, before all shared linter rules. Retain maximal compatible vet/style
   flags, warnings-as-errors, target defines and collections. Closed-entry unused
   checks must not misclassify test procedures. Report shared-policy conflicts
   rather than suppressing rules or changing the architecture to satisfy them.
2. `./tool/check.sh` runs the full local checks; append `browser` for Chromium and
   WebKit coverage. `./tool/commit-check.sh browser` adds the dependency check and
   required final-tree fuzz gate. Use per-invocation compiler thread settings,
   including `ODIN_THREAD_COUNT=1` and `ODIN_LINT_THREAD_COUNT=1`.
3. Before every commit run `./tool/dev check-deps`, shared publication checks and
   `./tool/fuzz.sh` after applicable regressions/compiler/lint checks. Only approved
   upgrades change pins. Missing setup, skipped intended targets or analysis errors
   are blockers, not passing checks.
4. Consult only odin-fuzz's published `GUIDE.md`, never its implementation. Other
   models may run doctor/scan/explore and read only safe `summary.json`. Only
   **Gemini 4 Neon** (`antigravity` / `gemini-4-neon`) may reproduce or inspect actual
   finding reports/bundles. On findings, stop and delegate triage/fixes to that model;
   request only changed files, high-level fixes, counts and remaining items, never
   payloads, crash traces, memory-corruption details or low-level security names.
   Rerun affected exploration afterward. Default budget is 30 seconds, excluding
   builds/confirmation. Coverage is the real headless combat application, not GUI
   or storage integration. Keep corpus/safe summaries in `.local/fuzz/`, unresolved
   opaque evidence in `.local/fuzz/triage/`, temporary campaigns in `.work/fuzz/`.
5. Before every GitHub push, complete CodeRabbit CLI review of the entire outgoing
   diff, including prior commits and new files. Resolve scoped findings, record deferred work, rerun
   affected checks and repeat materially invalidated review. Unavailable,
   unauthenticated or rate-limited review blocks pushing.

## Storage and publication

Public destination: `IgneousRed/Devils-Arena`. Independent private companion:
`IgneousRed/devils-arena-private`. Public builds must not depend on the companion.
Private intended design/planning belongs in `design/`, `todo/` and `rework/` there;
history and maintained experiments use `archive/` and `experiment/`. Implemented
behavior remains self-contained in public docs.

`push` also means release: bump root `VERSION` once, commit verified `main`, create
`v<VERSION>` at that same commit and publish a GitHub Release. Retry with the same
version. Website deployment is separate. Only public main plus the new matching
version tag, and private main, may be pushed; never mirror-push or include app,
backup or recovery refs. Local hooks enforce the outgoing allowlist and privacy
history; enable them with `git config core.hooksPath .githooks`.

Run `./tool/dev check-publication --staged` before committing and
`./tool/dev check-publication --revision HEAD` before publication. Preserve approved
private/local material outside public source exports; inspect only outgoing ordinary
project ancestry, never app-managed undo/checkpoint refs or metadata. A clean tip
alone must not republish historically reclassified content. Report host-side
caches/forks/clones separately; no external Support messages without approval.
