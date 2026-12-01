# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

`uvcc` is a CLI that reads and writes USB Video Class (UVC) camera controls — brightness, zoom, white balance, etc. It is an ESM-only TypeScript package published to npm, upstream at `github:joelpurra/uvcc`, GPL-3.0.

## What this fork is for

**The camera hold is the primary goal of this checkout.** Upstream `uvcc` is a general-purpose UVC control CLI; this fork exists to keep a Logitech C925e's 2x pan/zoom preset actually visible in Teams, and the CLI is the means rather than the end. Treat the hold as the thing being maintained and `src/` as a dependency of it.

That work lives in untracked-upstream files at the repo root — `camhold.jxa`, `camhold-test.jxa`, `camhold-ctl.sh`, `camhold.swift`, `hold-camera.sh`, `toggle-hold-camera.sh`, `restart-hold-camera.sh`, `set-camera-defaults.sh`, `set-camera-defaults.jxa`, and `HOLD-CAMERA.md`, which is the reference for all of it and carries the maintenance notes. `camhold-python-design.md` records the design and the measurements behind `camhold.jxa`. `./hold-camera.sh` is the entry point, and the login agent runs it.

Two consequences for changes here:

- **A change to `src/` is judged by whether the hold still works,** not only by whether the CLI is correct in the abstract. Since 2026-12-01 `set-camera-defaults.sh` applies the preset through `set-camera-defaults.jxa` by default, which does not use the CLI at all. Under `CAMPRESET_IMPL=uvcc` it drives `uvcc set absolute_zoom` and `absolute_pan_tilt` through `dist/index.js`, and in that mode touching `CameraHelper`, the `set` handler, or device selection can break the preset without breaking anything a lint would notice.
- **Merging upstream is routine; diverging from it is not.** Prefer solving a problem in the root-level scripts over patching `src/`, so the fork stays mergeable. If `src/` genuinely has to change, say so explicitly rather than folding it into a scripts change.

The holder that runs by default is `camhold.jxa`, JavaScript for Automation run by `/usr/bin/osascript`; `hold-camera.sh` chooses it unless `CAMHOLD_IMPL` says `binary` (the compiled `camhold`) or `script` (`camhold.swift` in Swift's script mode). Nothing in the default arrangement is compiled, which is the point: ThreatLocker blocks executables by content hash, and on 2026-12-01 it was blocking the compiled `camhold`. The `.jxa` extension is deliberate, so that `lint:copyright` and `xo` do not treat these files as JavaScript sources; never name one `.js`.

`camhold.jxa`, `camhold.swift`, and the shell scripts are outside every gate in this file — `npm test` is lint only and sees none of them. `camhold-test.jxa` holds the unit tests for `camhold.jxa`'s hardware-free logic; run it with `/usr/bin/osascript -l JavaScript camhold-test.jxa`. Nothing else is tested automatically. `camhold.swift` is built only under `CAMHOLD_IMPL=binary`: build it with `swiftc -O`, or run `CAMHOLD_IMPL=binary ./hold-camera.sh`, which rebuilds when the source is newer than the binary.

Two failures here look like bugs in this repo and are not. Both are written up under **Things that will bite the next person** in `HOLD-CAMERA.md`; check there before debugging either.

- **`hold-camera.sh`'s rebuild guard is an mtime test (`-nt`), not a content check.** It applies only under `CAMHOLD_IMPL=binary`. A binary whose mtime is newer than a source it predates runs stale and silently, and the symptom is `camhold` rejecting a flag that `camhold.swift` plainly defines. Confirm with `strings camhold | grep usage` before concluding anything about the Swift source.
- **`dlopen` of `node_modules/usb` failing with `errno=1` is endpoint security, not a broken module.** The hold meets it only under `CAMPRESET_IMPL=uvcc`; the CLI meets it always. ThreatLocker allowlists by content hash, so any `npm install` that replaces the prebuilt `node.napi.node` can block it until re-approved. `errno=1` is `EPERM` on an intact, signed file. Do not re-sign it, thin it, or reinstall to "fix" it — those appear to work in a scratch copy and resolve nothing.

## Commands

Node >= 22 is required. In a non-interactive agent shell `node` may not be on `PATH` even though it is installed; source nvm first:

```bash
export NVM_DIR="$HOME/.nvm"; . "$NVM_DIR/nvm.sh"
```

```bash
npm install                 # installs uvc-control from a git ref (github:joelpurra/node-uvc-control#v2)
npm run rebuild             # clean + tsc; do this before running anything, the bin is ./dist/index.js
npm run build:watch

npm test                    # NOTE: this is lint only — there is no test suite (see "Testing")
npm run lint                # xo + prettier + copyright-header check
npm run lint:fix            # xo --fix + prettier --write
npm run lint:copyright      # greps every .js/.ts for the "This file is part of uvcc" header

node ./dist/index.js devices        # exercise a local build
node ./dist/index.js export
npm run debug:run:break -- export   # node --inspect-brk; `--` separates npm args from uvcc args
```

`lint:prettier` only checks formatting, and only for `*.json` and `*.md`. `lint:xo` covers `*.ts`/`*.js` **and** applies content rules to `*.md` — a fenced code block with no language tag fails `markdown/fenced-code-language`, so Markdown edits have to satisfy both.

Husky `pre-commit` and `pre-push` hooks both run `npm test`.

Branching follows git-flow (git-flow-avh); `develop` is the working branch.

## Architecture

Layers, outermost first:

```text
index.ts (composition root)
  → runtime-configurator.ts   argv/env/config-file → RuntimeConfiguration
  → CommandManager            camera lifecycle, argument injection, JSON output
  → CommandHandlers           name → Command lookup
  → command-handlers/*.ts     one class per CLI verb
  → CameraHelper              gettable/settable/ranged enforcement, bulk get/set
  → CameraControlHelper       classifies the camera's supported controls
  → uvc-control (git dep) → usb / libusb
```

**`src/index.ts` is the only wiring.** Dependency injection is manual and constructor-based — no container, no decorators in practice. Every class asserts `arguments.length` and the type of each constructor argument, so adding or reordering a constructor parameter means updating those asserts too.

**Adding a CLI command** touches three places: a new `command-handlers/<name>.ts` implementing `Command`, an entry in the `commands` object in `index.ts`, and a `.command()` declaration in `runtime-configurator.ts` (yargs runs in `.strict()` mode, so an unregistered flag is a hard error).

**Argument passing is name-based, not positional.** A handler's `getArguments()` returns `RuntimeConfiguration` key names; `CommandManager` looks each one up in the runtime config and spreads them into `execute(...args)` in that order. The string `"cameraHelper"` (`CommandHandlerArgumentCameraHelper`) is a magic sentinel, not a config key: when present, `CommandManager` opens the camera, builds a `CameraHelper`, and `unshift`s it as the first argument. Handlers receive `...args: readonly unknown[]` and cast — the type system does not check this wiring, so the asserts in each handler are the guard.

**`CommandManager` owns the camera connection** — it is the only code that opens and closes it, including on the error path. Handlers never construct or close a camera.

**Output discipline:** `CommandManager` `JSON.stringify`s whatever `execute()` returns onto stdout; returning `undefined` means "no output". `Output.normal` goes to stdout, while `verbose`/`warning`/`error` go to **stderr** — this is deliberate, so `uvcc export > file.json` stays valid JSON. Do not `console.log` diagnostics.

**Control capability classification** lives in `CameraControlHelper`, which reads `uvc-control` internals (`control.requests` / `control.optional_requests` against `UvcControl.REQUEST.GET_CUR|GET_MIN|GET_MAX|SET_CUR`) to derive `isGettable` / `isRanged` / `isSettable`. `CameraHelper` refuses any operation on a control that lacks the matching flag. The comments marking `NOTE: relies on uvc-control internals` are load-bearing — that coupling breaks on uvc-control upgrades.

**`export` intentionally emits only settable controls,** because `import` hard-fails if the incoming JSON names a non-settable control. Bulk reads (`getRanges`, `getSettableControls`) swallow per-control errors to `verbose` output rather than aborting, since real cameras stall on individual controls; `setControls` instead validates _all_ names up front before setting any.

**Configuration precedence** (`runtime-configurator.ts`): passing `--config` disables implicit config-file loading entirely. Otherwise `.uvccrc` / `.uvccrc.json` is searched upward from cwd, then upward from `$HOME`. Env vars use the `UVCC_` prefix. A loaded config file may not itself set `config`.

**`uvc-control` ships no types.** They are hand-written as an ambient module declaration in `src/types/uvc-control.d.ts`; using a new API from that library means extending that file first.

## Conventions

- **Every `.js`/`.ts` file must carry the GPL copyright header** (`This file is part of uvcc …`) as its first block — `lint:copyright` fails the build otherwise. Copy it verbatim from any existing source file.
- Tabs for indentation in TS/JS; two spaces in JSON/Markdown (`.editorconfig`).
- ESM only: relative imports carry the `.js` extension even in TypeScript sources.
- `import type` / inline `type` qualifiers are used consistently; most parameters are wrapped in `ReadonlyDeep<T>`.
- Object keys are sorted (`sort-keys` lint rule); deliberate exceptions carry an `eslint-disable-next-line sort-keys` with a reason.

## Testing

There is no automated test suite — `npm test` only lints, and "Add tests" is an open item in `DEVELOP.md`. Verification is manual against real USB hardware (`node ./dist/index.js controls|ranges|export|get|set`). Say so plainly rather than implying a test run covered a change.

`examples/<vendor-model>/<vendorId>-<productId>/` holds captured `controls.json`, `devices.json`, `export.json`, `ranges.json`, and `metadata.json` per camera, regenerated by running `examples/update-example.sh` from inside that directory (needs `jq` and a connected camera). Ids in the directory name are decimal, unpadded. These are the closest thing to fixtures and are useful for reasoning about real control sets; `.prettierignore` excludes them from formatting.
