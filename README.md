# Devil's Arena

The application version is recorded in [VERSION](VERSION). Replay compatibility
uses the exact build identity, independently of this version.

An Odin/raylib battle prototype targeting WebAssembly. The current application
provides a Warlock-inspired practice battle. Pick spell items, enter a circular
arena, and fight a stationary dummy with aimed spells and knockback. The arena
shrinks over one minute; cumulative lava exposure increases damage outside it. A
battle ends on defeat or after one simulated minute, when the higher remaining HP wins.

Controls: **WASD** move, **mouse** aims, **Q** Fireball, **E** Lightning,
**R** Meteor, **F** Teleport, **Space** Swap. Hold several spell keys to cast
each independently whenever ready. Only picked items enable their spells. The
camera follows the player. Aiming exactly at the character targets the opponent.
Dodged Fireball and Swap projectiles keep flying. They attempt a hit only on entering
each character's collision volume; continuous overlap cannot reroll the dodge.
After separation, a later re-entry (including after a teleport) attempts another
hit. Successful hits consume the projectile; its original lifetime still applies.
There is no outer movement boundary: the shrinking safe circle determines lava,
not a wall. Teleport retains its 240-unit range and Lightning its existing beam
length; ground targets follow the cursor without square-world clamping.
Fireball, Lightning and Meteor knockback distances are 52, 68 and 84 units.
Knockback amounts are total displacement distances delivered over 0.5 simulated
seconds using normalized quarter-circle area increments. Different-age hits add
independently, and normal WASD movement remains additive. Criticals double distance,
not duration. Saves/recovery preserve the remaining portions of every knockback;
older residual velocities migrate to their equivalent remaining travel (`v * 0.2`)
over the new 0.5-second curve, retaining positions and other facts.
Every Battle starts all six stats at 100 and spells
on full cooldown; Speed changes cooldown progression, and Armor, critical, and
dodge affect incoming spells. Critical hits double damage and knockback; they do
not increase Teleport distance or Swap displacement.
Projectiles start at the caster center and ignore only that initial caster overlap.
The opponent can be hit immediately; after separation, either character can be hit,
including the caster. Meteor also damages anyone in its blast. A self-hitting Swap
always returns its caster to the cast point, without a dodge roll. Restart restores stats, positions, cooldowns, and
lava exposure while keeping items; Pick spells returns to the picker. Items are
free in this practice version; the Token economy and full match progression remain future work.

The **Menu** contains Save, Load and **Clear progress**; **F5/F9** also save/load
the complete battle. Clearing progress asks for confirmation and does not delete
the saved game. **Controls** keeps spell descriptions and key bindings available.
During battle the arena fills the available window, with health, remaining time
and a wrapping spell/cooldown bar. Spell hits show floating post-Armor HP damage
numbers; effective criticals end in `!`. Lava uses one updating total per
uninterrupted exposure rather than a stream of numbers. **Battle details** in the Menu reveals exact HP,
Armor, critical/dodge chances, cooldown rate and lava exposure. The development-only
**Inspect** panel contains the complete state inspector and simulation-speed
control. Utility panels close on reload; saved facts and existing recovery UI
fields are unchanged. Battle readouts show both players' HP and warn when the
player enters lava. Version-one through version-five
saves and development snapshots migrate automatically to version six. Development
recovery also retains the original snapshot under its source version. Battle state uses 100 Hz ticks.
Unfocused windows pause combat; long frame stalls cap catch-up to 0.1 seconds.
Legacy compatible stats, active spells, cooldowns, positions, and UI survive migration.
New Reflex and Mastery start at 100; Agility is removed and negative legacy stats
clamp to zero. A legacy seed and lava exposure start at zero because neither was
recorded. If combat encounters an undefined zero-stat ratio, it pauses and shows
a notice while retaining progress. Restarting restores the new base stats.
Power scaling and the zero-denominator rules remain deferred.

Run the debug web application from the project root:

```sh
./script/run.sh
```

Open the printed URL (normally `http://localhost:8001`). The server watches source
files, builds without optimization with debug symbols, and preserves the active
session across successful updates. Use `--port 8002` to choose another port.
The narrow status endpoint is `/__dev/status`.

## Setup

On Apple Silicon macOS, use Xcode Command Line Tools with SDK 27.2, Homebrew
LLVM and LLD 23.1.8, Python 3.13 or newer, Git, curl, tar and Make. Check
`brew info llvm lld` for compatible versions before installing. Linux x86-64
uses the official compiler binary instead. Full browser and release checks
target macOS 26 on Apple Silicon.
From a fresh checkout or extracted source archive, run:

```sh
./tool/setup-web.sh
./tool/build.sh debug
```

Setup verifies public downloads, prepares the compiler and Odin UI collection
and builds WebGL Raylib. For native-only setup on macOS run `./tool/odin-path`
instead. Ordinary macOS builds verify the retained compiler without downloading
it. Native builds fetch the UI on first use. Keep the [dependency caches](doc/dependencies.md)
to rebuild offline after removing generated output. No sibling checkout,
access token or global SDK installation is required.

Build deployable web files explicitly:

```sh
./tool/build.sh
```

Upload the contents of `.work/build/web/` to a static web host that serves `.wasm`
as `application/wasm`. No backend is required for the deployed game. Player saves
use this browser origin's `localStorage`; development recovery uses separate,
per-tab `sessionStorage`. The release build omits development inspection and
recovery exports. `./tool/build.sh debug` creates a standalone debug build;
`./tool/build.sh native` builds the optional desktop application.

## Verification

Choose checks for the changed behavior and its callers. Reuse passing results
when the relevant inputs and environment are unchanged.

1. Check affected documentation links and examples. For scripts, check syntax
   and the affected behavior. For Python tools, run the relevant module, for example
   `mkdir -p .work && ./tool/dev python3 -m unittest discover -s test -p dev_test.py`.
   For JavaScript recovery logic use `./tool/dev node --test test/web_test.mjs`.
2. For Odin changes select the [affected compiler and test targets](#shared-odin-linter).
   Include all consumers of shared changes. Use the full matrix when impact is unclear.
3. For web input, rendering, storage, reload or browser integration, build the
   release fixture with `WEB_OUTPUT=.work/build/release-check ./tool/build.sh`,
   then run `./script/browser.sh test/browser.mjs`. The suite builds its own
   debug fixture. For a focused run, append `--engine=webkit` or
   `--engine=chromium`; release checks still use Chromium.
4. For changes affecting the headless replay, simulation, engine commits, seed
   generation or fuzz tooling, run `./tool/fuzz.sh` on the final tree after the
   relevant regressions and compiler/lint checks. When releasing the same inputs
   in the same environment, use the release command below instead of a separate
   fuzz run. It runs the campaign last.

Use `./tool/check.sh` for the local compiler, lint, combat, replay, persistence,
development-server, Node and build checks. `./tool/check.sh browser` adds real
Chromium and WebKit input, HiDPI, scrolling, saves, source reload and recovery.
For quick in-memory host checks, run `./tool/dev node --test test/host_test.mjs test/web_test.mjs`.
These are not a substitute for the engines.

The launcher copies the test inputs to a private system temporary directory
outside the checkout. It uses the locked [browser tools](doc/dependencies.md)
and disposable headless profiles, never a personal browser session. Only
screenshots return to `.work/devils-arena-*/`. Test builds do not replace
`.work/build/web/`. Do not launch the browser module directly.

For a per-invocation compiler thread limit, set `ODIN_THREAD_COUNT` to a positive
decimal integer. The existing compiler entrypoint forwards it without replacing
the locked compiler or changing other flags; an explicit compiler argument wins.
The fuzz driver forwards the same count to both seed generation and the supported
upstream `--thread-count` option (or accepts that option directly). With neither
setting, the fuzz driver retains upstream's two-thread default.

For [Odin #7072](https://github.com/odin-lang/Odin/issues/7072), pass
`-thread-count:1` from the first invocation only when vetting is enabled.
Do not apply this workaround to plain builds, linter builds or fuzz campaigns.

The pre-commit hook runs `./tool/commit-check.sh` to check staged dependency
inputs and publication safety offline, ignoring unstaged pins and local overrides.
Run the affected checks separately. Use `./tool/commit-check.sh full` for the
full local checks followed by fuzzing. Every release requires dependency
verification, the full matrix, both isolated engines and final-tree fuzzing:

```sh
./tool/commit-check.sh browser
```

If safe browser launch is unavailable, report the missing coverage and stop
before release. Never retry in a headed browser.

### Headless fuzzing

The headless gate uses Odin Fuzz 0.8.1 with its own scanner and the verified
application compiler. It selects the matching Homebrew LLVM and LLD tools.
It requires Apple Silicon macOS and `/usr/bin/sandbox-exec`. Missing tools or
unsupported systems fail rather than skipping verification. Application builds
and ordinary tests do not install the campaign toolchain.
When consulting upstream, read only its
[GUIDE.md](https://github.com/IgneousRed/odin-fuzz/blob/c2bd6a8b0625e1b869c5de7d26e681f7a85f04ae/GUIDE.md),
never implementation source.

`odin-fuzz.json` selects the windowless combat application in `app/headless/`.
The wrapper copies the current project into private scratch, supplies its exact
build identity, and generates a valid replay below 4 KiB through `--example-inputs`. Seed
overrides enter through the application's `--seed` option. This exercises real
replay decoding, combat procedures and engine commits. Native window/input,
rendering, browser integration and player-storage/recovery I/O are outside this
fuzz target; retain their existing verification.

The default exploration budget is 30 seconds, excluding builds and confirmation;
use `./tool/fuzz.sh --budget 120 --seed 2` for a longer search. Necessary
unresolved evidence is retained under `.local/fuzz/triage/`; reusable
corpus cases are stored under `.local/fuzz/corpus/`, separated by build
identity because replay inputs require the matching build. The command requires
successful application execution with LLVM coverage guidance and rejects tool
failures, confirmed bugs, timeouts and withheld failures using `summary.json`
only. On failure, the wrapper retains the setup record and diagnostic files.
Clean campaigns remove their
temporary source captures and binaries from `.work/fuzz/`, retaining only corpus
and the latest safe summary/setup record in `.local/fuzz/`. Findings-free
exploration is bounded evidence, not a proof of correctness.

See [ARCHITECTURE.md](ARCHITECTURE.md) for data ownership, package boundaries, and
the transaction and recovery contracts. [Implemented gameplay](doc/gameplay.md) documents the
practice rules.

## Project storage

Generated native/web outputs use `.work/build/`, and package staging uses
`.work/package/`. Persistent reproducible dependency views use `.local/vendor/odin_ui/`,
verified against the locked UI release. Recipes, pins, checksums, licenses and
reference fixtures remain public; builds never modify pristine dependency sources.
`.local/vendor/` is excluded from source archives. Builds in `.work/` are disposable.

Native saves use `.local/data/save.json`; an existing `binaries/save.json` remains
readable if no new-location save exists. The next save writes atomically to the
new location without deleting the legacy original. Native application recordings
use `.local/recordings/`. Existing recordings may be moved there unchanged; replay
accepts an explicit file path and still requires its matching build. Do not delete
the only playback build if it cannot be reproduced. Browser localStorage and
sessionStorage keys, default localhost origin, schema and reload recovery are
unchanged; do not clear them when cleaning generated files.

Enable the local source-path guards with `git config core.hooksPath .githooks`.
New or unknown paths require review before publication.

Record and replay an application session:

Open **Menu**, then **Replay tools** at the lower right of the browser and choose **Download recording**.
Recording starts automatically when the application starts, including during item
picking. A `.jsonl` recording includes the initial state, every sampled frame input
(keys, pointer, viewport, pixel ratio, scroll, focus and elapsed time), Save/Load
results and exact returned bytes, and development-restore payloads. Inputs are
recorded before they are interpreted as commands, including ignored or failed actions.
It records game-facing system-call results, not an operating-system syscall trace.
Runtime/GPU handles are reconstructed from the same build's resources.

Choose a file under **Replay recording** to play it in an isolated instance of the
same build and compare its final facts, UI and notice with the recording. Playback
uses the recorded timing and storage results without reading or writing player
storage. Closing the replay returns to the unchanged live session.
Recordings from another build are rejected; there is no replay migration.
`tool/odin-ui.sh` stamps the sources, compiler, platform, behavior-changing build
flags and linked web raylib archive into the build identity. Keep the original
build to replay its recordings. Player-save and development-recovery migrations
remain supported separately.

Browser recording is held in memory in the current page, up to 64 MiB. Download
before refreshing, closing, or changing source; development reload starts a new
recording. Reaching the limit shows an incomplete-recording error rather than
silently discarding inputs or exporting a misleading complete replay.
Native launches write timestamped `.jsonl` files under `.local/recordings/`;
a normal window close appends the final-state check. Interrupted native traces can
replay their captured prefix with an explicit incomplete-recording notice, ignoring
a torn final record. An incomplete trace also withholds a final Frame without a
following storage result, since that response may have been lost. Native capture
stops with a warning before exceeding 64 MiB
and retains its incomplete prefix. Close the native replay window to cancel playback.
Use the same executable with
`--replay .local/recordings/<recording>.jsonl` for native playback.

Run combat without a window:

```sh
mkdir -p .work
./tool/headless.sh --example > .work/replay.json
./tool/headless.sh .work/replay.json > .work/result.json
./tool/headless.sh .work/replay.json --scale 7 --repeat 100 > .work/scaled-result.json
./tool/headless.sh .work/replay.json --trace-every 10 > .work/traced-result.json
```

The script builds `.work/build/headless`. Reuse that executable directly when running
many cases. It uses the same combat procedure and transaction constraints as the
application, with explicit inputs for both players. It does not train an NN.

The example emits replay `version` 3, a `build` identity, `initial` (a complete version-six player
save with an active Battle), and `steps`. The seed is stored once in
`initial.facts.battle.seed` as an unsigned 32-bit integer. Each step has a positive
`ticks` count and an `inputs` array ordered by player. Each input contains
`move_x`, `move_y`, `aim_x`, `aim_y`, and `casts`. Casts are a numeric bit mask:
Fireball=2, Lightning=4, Meteor=8, Teleport=16, Swap=32; add the values for held
spells, or use 0 for none. Movement and aim use arena coordinates. A step holds
its ground target fixed and its cast buttons pressed for all its Ticks.
Total requested Ticks cannot exceed 6000; simulation stops early when the Battle
ends. Replay JSON is limited to 4 MiB and rejects missing/unknown fields, partial
arrays, invalid cast bits, invalid initial state, and a different application build.
Older replay formats are rejected; replay conversion is intentionally unsupported.

For compact control-sequence tests, `--example-inputs` emits only `version`,
`build` and `steps`. Run it with `--inputs inputs.json`; the application supplies
exactly the existing example battle's initial state. This mode keeps fuzz seeds
under 4 KiB as saved-state arrays grow. Normal full-state replay and player
save/recovery formats are unchanged; both modes require the matching build.

`--scale` multiplies all six initial combat stats and starting HP by one positive
factor, leaving geometry, cooldown durations, time, and seed unchanged. `--repeat`
restarts from that same initial state and seed each time. Output contains the seed,
repetition count, total simulated Ticks, and `final`, a player save from the last
run. Its facts can be used as another replay's initial state if the Battle is
still active. Critical and dodge rolls are reconstructed from the saved seed and
Tick, so recovery and replay need no hidden RNG state. New practice Battles
increment the previous Battle's seed; returning to the picker retains it.
The example inventories are inspection fixtures, not a self-play inventory policy.

Use `--trace-every N` to inspect a trajectory at an interval of 1–6000 simulated
Ticks. The optional `trace` array contains complete player-save objects: the scaled
initial state, each N-Tick sample measured from that state, and the final state.
Early defeat always includes its final state, and an aligned final sample appears
only once. Each active snapshot can serve as another replay's `initial`, with
the corresponding remaining inputs and the same matching build. With `--repeat`,
only the last run is traced; sample storage does not grow with repetition count.
Without this option, output has its original shape and no snapshots are collected.
Traces explain state changes at the chosen interval; they are not an exact
per-effect event log or an NN policy.

Generate diagrams of the stored game data:

```sh
./tool/build-dbml.sh
```

Open `.work/build/schema/runtime.dbml` or `.work/build/schema/persistence.dbml` in VS Code
and run **DBML: Open Preview to the Side** using the dbdiagram extension. Runtime
shows the authoritative store; persistence shows player-save and development-reload
payloads. The script reads compiled Odin types, including fields, enum values and
array dimensions, so rerun it after changing state definitions. It uses the standard
compiler setup and works from any directory.

Boxes represent types and lines represent inline containment. The `__diagram_id`
fields exist only to connect boxes in DBML; they are never stored. Array positions
are the game's row keys. Notes explain index relationships and which values are
saved. Derived views, commands, engine bookkeeping and runtime resources are excluded.
Generated diagrams stay under the ignored `.work/build/` output directory.

The project's original source code is licensed under the
[PolyForm Noncommercial License 1.0.0](LICENSE), with a required copyright notice
crediting IgneousRed. The web build includes these terms as `LICENSE.txt`.

Third-party code and assets retain their respective licenses. Asset credits and
license notices are recorded in [asset/README.md](asset/README.md).

## Shared UI dependency

The generated `.local/vendor/odin_ui/` view contains unmodified Odin UI sources.
See [dependency provenance](doc/dependencies.md) for pins and licenses.
`tool/odin-ui.sh` registers the `odin_ui` collection; the application imports
`odin_ui:raylib`. Web output includes `ODIN-UI-LICENSE.txt`. For approved upgrades,
verify the new ZIP, update its lock, regenerate the view and run browser checks.

## Shared Odin linter

Pass one or more targets to `./tool/lint.sh`. The selected compiler checks and
tests must pass before the shared analyzer runs once over the full project.
For example, a headless-only change uses the first command below. The second
runs the full matrix.

```sh
./tool/lint.sh headless
./tool/lint.sh
```

Use `native` for the desktop entry point and `web` for both `js_wasm32`
configurations (`RAYLIB_WASM_LIB=env.o`, `WEB_DEVELOPMENT=true/false`).
`headless` and `schema` each check their entry point and run their tests.
`engine`, `test` and `storage` select engine, application and isolated native
storage tests respectively. The flags
are `-vet -vet-tabs -vet-using-param -vet-nil-deref -vet-uninitialized
-vet-atomic-access -strict-style -warnings-as-errors`, with explicit first-party
package scopes. Separate `-vet-unused-procedures` passes cover the closed native,
browser development/release, schema and headless entry points; attributed tests
retain every other check. The pinned compiler incorrectly reports `@(test)`
procedures as unused even under `odin test`. Only success invokes the locked analyzer:

```sh
./tool/dev odin-lint \
  --root . --source-root src --collection odin_ui=.local/vendor/odin_ui \
  src app/headless tool/schema test
```

Use `./tool/lint.sh` for the compiler precondition; the analyzer invocation alone
does not check or compile the application. All shared rules always run on
project-owned Odin, with the complete repository as consumer scope. Vendored
Odin UI is mapped for imports and excluded from lint selection. The project's
explicit dependency exceptions in [ARCHITECTURE.md](ARCHITECTURE.md#package-boundaries)
remain authoritative. The pinned linter supports the project's direct data,
pure validation and migration dependencies. Report any policy conflicts without
filtering diagnostics or refactoring the approved architecture.

All 27 active rules run. The linter checks source policy and
FRP state boundaries, including known effects, protected-state writes,
transactions and source-established publication preconditions. It does not check
general memory/allocator lifetimes or require every copy to be a destructive
transfer. `LINT003`/`LINT004` and `OWN003`/`OWN004` are retired upstream.
Missing semantic evidence is nonblocking; a clean result does not certify unknown
behavior. Public exports remain API boundaries regardless of saved local uses.
No consumer suppression or filtering is used.

Exit `0` is clean, `1` means lint findings, and `2` means shared setup/analysis
failed. Analyzer signals or unexpected exit statuses are reported as analysis
failures with exit `2`. Setup or analysis failures are never a pass. The full commands
`./tool/check.sh` and `./tool/check.sh browser` run their other checks and
builds before the same compiler/lint gate, preserving non-lint verification even
when shared policy findings remain. `SIMPLIFY001` is an imperative lint error;
review its eligibility and semantic safety before inlining. A retained finding
continues to fail verification.

The [locked public revision](odin-lint.lock.json) and matching runner digest
in [the dependency lock](tool/dependencies.json) select the analyzer. Its
upstream runner builds and caches the stamped CLI on first use. Review upstream
integration and rule changes before updating both pins together.

## Shared dependency management

`./tool/dev COMMAND` enters the compiler environment; use `--web` to include
the SDK. `script/browser.sh` selects the isolated `--browser` working copy.

```sh
./tool/check-deps --offline
./tool/check-deps --local odin-ui=/path/to/odin-ui --offline
./tool/dev check-deps
```

Both `./tool/check-deps` and `./tool/dev check-deps` report explicit local
inputs first, then validate the declared pins, download URLs, Odin bootstrap
and npm lock without installing anything. Offline checks validate digest
formats, not the contents of remote downloads. Omit `--offline` for maintenance
and releases to compare published release versions. A difference is not proof
of compatibility or recency. Failed lookups are reported separately and make
the check fail after the other lookups finish.

For LLVM and LLD, the audit compares each declared version and formula revision
with Homebrew's stable formula, not the installed tools. Even revision-only
changes require a coordinated Odin rebuild and instrumentation check.

For cross-project development, pass trusted checkouts before the command:

```sh
./tool/dev --local odin-ui=/path/to/odin-ui --local odin-lint=/path/to/odin-lint ./tool/lint.sh native
./tool/dev --local odin-fuzz=/path/to/odin-fuzz ./tool/fuzz.sh
```

CLI paths start at the invoking directory and override entries in the optional,
ignored `.local/deps.json`, for example `{"odin-ui":"../my-ui"}` (paths relative
to this project). Build commands snapshot the selected source files, including
uncommitted edits. Restart a running launcher to pick up later edits. See
[local inputs](doc/dependencies.md#local-inputs) for offline files and release rules.

## Releases

The pre-commit and pre-push hooks audit the index and outgoing revisions respectively.
Only if a check is not covered, run `./tool/commit-check.sh` before
commit or `./tool/dev check-publication --revision HEAD` for the outgoing commit
before publication (replace `HEAD` if needed). The checker validates
contributor guidance, license, storage exclusions, Git email settings
and source boundaries. The project-owned outgoing hook additionally restricts
refs and checks historically reclassified material. Existing data and recovery
captures remain untouched.

Public releases use `v<VERSION>` at the reviewed public `main` commit. Local
publication guards allow only `main` and a new tag matching that commit and
version. Publishing a release does not deploy the web application.
