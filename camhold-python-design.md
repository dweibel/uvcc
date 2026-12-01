# Design: running camhold without introducing a content hash

Status: path J implemented in the repository and running under the login agent (revision 7)
Date: 2026-12-01
Supersedes: revision 1 of 2026-11-30, "porting camhold from Swift to Python"

The file keeps its original name so that `camhold-python-design-review.md` still
points at it. The Python port it was named for is no longer the plan; see
[Change history](#change-history).

## Change history

**Revision 7 (2026-12-01)** moves the prototype into the repository and cuts
the login agent over to it. `camhold.jxa`, `camhold-test.jxa`, and
`camhold-ctl.sh` are new; `hold-camera.sh` gains the `CAMHOLD_IMPL` selector;
`restart-hold-camera.sh` gets the anchored pattern; and
`toggle-hold-camera.sh`, which this plan said would not change, now reports a
refused start. `camhold.swift` is untouched, so command-line control for the
Swift holder is deferred. See
[Implementation and cutover](#implementation-and-cutover).

**Revision 6 (2026-12-01)** records a failed sleep/wake step and three owner
decisions that came out of it: a start that does not work is reported as
`failed`, the holder recovers from a wake or a re-attach without a restart, and
only one holder runs at a time (P10). All three are built in the prototype and
were run against the camera. See
[Finding: the holder does not survive sleep](#finding-the-holder-does-not-survive-sleep).

**Revision 5 (2026-12-01)** records the owner's decision on the preset and what
was built from it. `set-camera-defaults.sh` now chooses its implementation with
`CAMPRESET_IMPL`, and the default no longer loads a native module. This is the
first change this plan has made to the repository's scripts; the holder is
still a prototype outside the repository. See
[The preset selector](#the-preset-selector).

**Revision 4 (2026-12-01)** records the owner's choice of path J and the
confirmed defaults, and the first gate J run. See
[Gate J results so far](#gate-j-results-so-far). The prototype changed three
things in the path J design: how the delegate is declared, how integers come
back from the bridge, and what the glitch figures are compared against.

**Revision 3 (2026-12-01)** records four owner decisions and one finding.

- A manual camera grant is no longer acceptable, so the camera-grant steps
  become pass/fail and run first in each gate.
- The hold must be controllable from the command line. That adds
  [`camhold-ctl.sh`](#control-from-the-command-line) and rewrites the headless
  contract: without a menu, the login agent stays and the command line switches
  the hold.
- Fail-fast on internal errors and the denial-at-login behavior are confirmed.
- The compiled `camhold` binary is blocked today, so the fallback this plan
  relies on is not currently working. See
  [Keeping camhold.swift](#keeping-camholdswift).

**Revision 2 (2026-12-01)** responds to `camhold-python-design-review.md`.

Finding B2 showed that `/usr/bin/python3` is not part of base macOS. It is a shim
into the Command Line Tools tree, which Apple replaces on its own schedule. That
removes the Python port in both possible worlds:

- If ThreatLocker's approval of Command Line Tools survives Apple's updates, the
  existing `camhold.swift` can be run in Swift's script mode from the same tree,
  with no port at all.
- If it does not survive, Python has the same exposure as the Swift toolchain,
  and the only Apple runtime outside that tree that can reach AVFoundation is
  JavaScript for Automation under `/usr/bin/osascript`.

So this revision replaces the Python port with a decision step and two paths,
and applies the review's other findings to both.

| Finding | Disposition                                                                              |
| ------- | ---------------------------------------------------------------------------------------- |
| B1      | Edited-source step in both gates (S2, J1).                                               |
| B2      | [Step 0](#step-0-which-path); Python removed; interpreter facts restated under Measured. |
| B3      | [Headless contract](#headless-contract-path-j-only).                                     |
| B4      | Constraints (camera permission); gate steps S7 and J8; default P5.                       |
| B5      | `CAMHOLD_IMPL` selector in `hold-camera.sh`; default P4.                                 |
| B6      | Anchored process patterns; spike kept outside the repo.                                  |
| B7      | `CLAUDE.md` added to the documentation updates.                                          |
| B8      | Sleep/wake steps S8 and J10.                                                             |
| B9      | Path J signals and Quit; exit-143 mapping in `hold-camera.sh`; gate J6.                  |
| B10     | Path J error policy (exit 5); gate J7; default P3.                                       |
| B11     | Closed by removal: no rubicon-objc, nothing vendored.                                    |
| B12     | Path J pinned-object list; soak steps S9 and J9.                                         |
| B13     | Closed by design on path J: every callback runs on the main thread.                      |
| B14     | Numeric glitch criteria (S5, J4).                                                        |
| B15     | Path J drift core is hardware-free and unit-tested (J0); monotonic clock.                |
| B16     | Path J error out-parameter rule; gate J2 and J7.                                         |
| B17     | [Behavior contract](#behavior-contract): four exit codes listed, hand-loop parser.       |
| B18     | Path J C-call list, including the struct return.                                         |
| B19     | Closed by removal: no interpreter search path; absolute runtime paths in the script.     |
| B20     | [Behavior contract](#behavior-contract): log lines that must match byte for byte.        |

**Revision 1 (2026-11-30)** proposed a pure-Python port on `/usr/bin/python3`
with vendored rubicon-objc.

## Intent and why

`camhold` is the Swift half of the camera hold: it holds the C925e open at
1024×576 so the camera honors its pan/tilt/zoom crop, re-takes the macOS-shared
stream format whenever another client (Teams, Photo Booth) steals it, and
presents a menu bar item to switch the hold off and on, re-apply the preset, and
quit. It is 538 lines against AVFoundation and AppKit. `set-camera-defaults.sh`
(the uvcc/USB half) is unaffected by this work.

The reason for the work is narrow: **ThreatLocker allowlists by content hash, so
every `swiftc` rebuild produces a new binary that can be killed (exit 137) until
it is re-approved.** HOLD-CAMERA.md documents this and the parallel
`node_modules/usb` case. The goal is a camhold that this repo can change without
producing a new executable hash.

## Measured on this machine (2026-12-01)

Everything below was run, not recalled. Nothing here opened the camera: no
capture session was started and no format was written, so every claim about
streaming remains for the gates.

| Fact                                               | Result                                                                                                                |
| -------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| Where `/usr/bin/python3` and `/usr/bin/swift` lead | Both are shims into `/Library/Developer/CommandLineTools`, last replaced by Apple on 2026-11-02.                      |
| Whether that tree runs today                       | Yes. Its `Python` and `swift-frontend` both ran on 2026-12-01 with no kill.                                           |
| Where `/usr/bin/osascript` lives                   | Base macOS (platform binary, dated 2026-11-06). The existing scripts already call it for notifications.               |
| Swift script mode process shape                    | One process, `swift-frontend -frontend -interpret <path>`, with the PID bash reports in `$!`.                         |
| Swift script mode arguments                        | Flags after the file reach the script; `CommandLine.arguments[0]` is the script path.                                 |
| Swift script mode on `kill -TERM`                  | The script's own handler ran and the process exited 0.                                                                |
| Swift script mode resident memory                  | About 438 MB idle, for a script importing AppKit and AVFoundation.                                                    |
| Swift script mode startup                          | 0.76 s to first line when warm; type-checking `camhold.swift` took 5.6 s on a first run.                              |
| osascript process shape                            | `osascript -l JavaScript <path> <args>`, same PID as `$!`, about 26 MB idle in a run loop.                            |
| osascript script extension                         | A file named `.jxa` runs with `-l JavaScript`.                                                                        |
| osascript arguments                                | `run(argv)` receives the flags; `NSProcessInfo.arguments[3]` is the script path.                                      |
| osascript on `kill -TERM` in a run loop            | Exit status 143 (default terminate). No handler is needed or installed.                                               |
| osascript exit from a callback                     | C `exit(0)` called inside a timer callback gives status 0.                                                            |
| osascript uncaught error in a timer callback       | The script stops, osascript prints `execution error`, and the status is 1.                                            |
| osascript error out-parameters                     | Reading an `NSError` through `Ref()` crashes osascript (exit 139). Passing `null` and checking the return works.      |
| osascript AVFoundation classes                     | `$.AVCaptureDevice` is undefined; `NSClassFromString` after loading the framework bundle works.                       |
| osascript camera discovery                         | Finds "Logitech Webcam C925e" with 33 formats. Two are 1024×576; the first in order is `420v` at 30 fps.              |
| osascript `CMVideoFormatDescriptionGetDimensions`  | Returns a struct with usable `width` and `height`.                                                                    |
| osascript delegate class                           | `ObjC.registerSubclass` with the sample-buffer delegate protocol registers and its methods are callable.              |
| osascript main dispatch queue                      | `NSOperationQueue.mainQueue.underlyingQueue` returns the main queue.                                                  |
| osascript timers, subprocess, blocks               | `NSTimer` target/selector fires; `NSTask` launches and reports status; a function passes as a block in a simple case. |
| osascript test loading                             | A second script can read a `.jxa` file and `eval` it to reach its functions without running its `run`.                |
| Signing identities                                 | None on this machine; the current `camhold` binary is ad-hoc signed.                                                  |

Added in revision 3:

| Fact                                              | Result                                                                                                                            |
| ------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| Compiled `camhold` today                          | Killed with status 137 before reaching any of its own code, even with an unknown flag. The binary is unchanged since 2026-10-14.  |
| `camhold.swift` in script mode, same unknown flag | Printed its usage line and exited 1. The source runs where its compiled form is blocked.                                          |
| Login agent today                                 | About 740 consecutive kills in `~/Library/Logs/hold-camera.log` since the last successful hold; launchd reports last exit 137.    |
| osascript command channel                         | One osascript process received distributed notifications posted by another, on its main thread, while inside `NSApplication.run`. |
| osascript on `kill -TERM` in `NSApplication.run`  | Exit status 143, as in a plain run loop.                                                                                          |

## Goals

- A camhold with behavior equivalent to today's: hold at a chosen format, detect
  drift, re-take the format, menu bar item with the four states (holding ●,
  drifted ○, starting ◐, off ◌), toggle, re-apply preset, quit.
- The same control from the command line: on, off, re-apply preset, quit, and a
  status query, whether or not the menu bar item is present.
- The same CLI surface: `--name`, `--size`, `--settle`, `--retry`, `--start-off`,
  `--verbose`, and the log lines listed under [Behavior contract](#behavior-contract).
- Drop-in for the existing scripts and LaunchAgent.
- **No executable hash that this repo introduces or changes.** Hashes that Apple
  changes are a separate exposure, and [Step 0](#step-0-which-path) decides how
  much of it is acceptable.

## Non-goals

- Changing the preset's values, its order (zoom, a pause, then pan and tilt),
  or the `uvcc` code path. Revision 1 put the whole of
  `set-camera-defaults.sh` out of scope; revision 5 gave it a second
  implementation, for the reason in
  [the preset finding](#finding-the-preset-half-is-blocked-so-a-working-hold-shows-no-change).
- Changing the glitch timing design (the settle/retry split, the measured
  constants).
- Improving on the ~400 ms glitch.
- Touching anything under `src/`. This work is entirely in the root-level hold
  files.

## Anti-goals (what would make this a failure even if it ran)

- **Anything that reintroduces a blockable hash from this repo.** A compiled
  bridge, a native module, a helper binary.
- **A holder that cannot re-take the format when Teams steals it.** A hold that
  opens the camera but does not correct drift holds the camera light on and does
  nothing. The hold and drift correction are the irreducible core; the menu bar
  item is not.
- **A holder that fails silently.** A process that stays alive with the camera
  open while its drift logic is throwing errors is the same failure, and launchd
  cannot rescue it because nothing exits.
- **Silently wider behavior.** Camera permission moving to a shared system
  runtime is a real consequence and is stated under Constraints.

## Constraints

- **Camera permission (TCC) is granted to the responsible process, not to the
  holder by name.** This repo's own notes show it: Terminal is prompted for a
  Desktop launch and Shortcuts for a shortcut. Under the LaunchAgent the job's
  program is `/bin/bash`, so the subject may be bash, the runtime
  (`swift-frontend` or `osascript`), or something else; the gates record what
  System Settings actually lists. Whatever it is, other scripts run through the
  same runtime in the same launch context inherit camera access. That is
  inherent to running under a shared runtime and is accepted.
- **There is no manual camera grant.** Access must come from a grant that
  already exists or from the automatic prompt, in every launch context that is
  used: a terminal, the LaunchAgent, and the Desktop file or Shortcut if those
  stay in use. A path that cannot get access that way under the LaunchAgent
  fails its gate.
- **Access is requested at launch, before `--start-off` is consulted**
  (`camhold.swift:89-93`). Under the LaunchAgent that means at login. A denial
  exits 3, and `KeepAlive` relaunches the job every 60 seconds for the session.
  The owner has confirmed that behavior stays.
- **launchd's environment is minimal** and its `PATH` puts Homebrew first, so
  `hold-camera.sh` calls runtimes by absolute path (`/usr/bin/swift`,
  `/usr/bin/osascript`).
- **The drift detector needs the real stream dimensions.** The Swift version
  reads width and height from each delivered frame. Whether
  `device.activeFormat` also reflects another client's steal is unknown and is
  recorded in the gates; frame reading stays the primary signal.
- **Path J only: osascript's Objective-C bridge is no longer developed by
  Apple.** It still ships and the probes above pass, but its quirks are
  permanent. The ones found so far are written into the design as rules.

## Approaches considered

| Approach                                                           | Outcome                                                                                                                           |
| ------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------- |
| Python on `/usr/bin/python3` with rubicon-objc (revision 1)        | Dropped. Same Command Line Tools exposure as Swift script mode, plus a full port and a vendored bridge.                           |
| Python with hand-rolled ctypes                                     | Dropped for the same reason.                                                                                                      |
| PyObjC                                                             | Rejected in revision 1: it ships compiled extensions.                                                                             |
| **Swift script mode** (`/usr/bin/swift camhold.swift`)             | **Path S.** No port and no artifact. Depends on Command Line Tools.                                                               |
| **JavaScript for Automation** (`/usr/bin/osascript -l JavaScript`) | **Path J.** A port, but independent of Command Line Tools.                                                                        |
| Stable signing identity for the compiled binary                    | Not chosen. It needs an IT rule that approves by signer, and it does not remove the hash. It would stop TCC resetting on rebuild. |
| `/usr/bin/perl`, `/usr/bin/ruby`                                   | Both exist. Neither is believed to ship an Objective-C bridge; not tested.                                                        |
| Camera extension                                                   | Rejected: needs a Developer ID and notarization, and adds hashes.                                                                 |

## Decisions

### Made by the owner

- **Menu-bar fallback: ship headless** (2026-11-30). If the hold works but the
  menu bar item cannot be made reliable, ship without it instead of shipping a
  degraded menu or abandoning the work. Revision 2 applied this floor to any
  menu bar failure under osascript, not only to thread marshaling, which path J
  no longer has.
- **Keep `camhold.swift`** (2026-11-30). Retained as the fallback.
- **No manual camera grant** (2026-12-01). This withdraws the 2026-11-30
  decision that a one-time manual grant was acceptable. See Constraints.
- **The hold is controllable from the command line, and optionally through the
  toggle script** (2026-12-01). This replaces revision 2's proposal that
  headless meant no login agent. See
  [Control from the command line](#control-from-the-command-line).
- **Internal errors fail fast** (2026-12-01). On path J, an error inside any
  callback logs one line and exits 5, so launchd restarts the login agent and a
  toggle-started holder stops visibly.
- **A camera denial at login keeps today's behavior** (2026-12-01): exit 3 and
  a relaunch every 60 seconds, the same for every implementation. With no
  manual grant, a denial under the LaunchAgent means the path failed its gate,
  so a shipped holder should never be in this loop.

- **Path J** (2026-12-01). The holder is ported to JavaScript for Automation.
  Path S stays in this document as the road not taken.
- **The fallback is a selector, not an edit** (2026-12-01, was P4).
  `CAMHOLD_IMPL` in `hold-camera.sh` chooses the implementation.
- **In script mode the launch-path preset waits for readiness** (2026-12-01,
  was P7). It only matters if `CAMHOLD_IMPL=script` is ever used.
- **Command-line control is built on both paths** (2026-12-01, was P8).
- **`camhold-ctl.sh` controls a running holder and does not start one**
  (2026-12-01, was P9).
- **The preset is a selector, with the hash-free implementation as the
  default** (2026-12-01). `CAMPRESET_IMPL` in `set-camera-defaults.sh` is `jxa`
  unless set, and `uvcc` keeps the previous code path as the way back.

- **A start that does not work says so** (2026-12-01). The hold ends in a
  `failed` state with a reason, the camera is released, and
  `camhold-ctl.sh on` exits 2. A failed preset counts as a failed start.
- **The holder recovers from sleep by itself** (2026-12-01). After a wake or a
  re-attach it looks the camera up again, builds a new session, and restores
  the hold if it was wanted. This goes beyond what `camhold.swift` does.
- **One holder at a time** (2026-12-01, was P10). A holder that finds a live
  holder recorded in the state file logs that and exits 6 instead of starting.
  The control notification reaches every holder, and the state file has one
  writer, so two holders would both obey each command and overwrite each
  other's state. That happened during the gate run, by accident. Two
  consequences:
  - The toggle can no longer start a second holder beside the login agent's;
    that start is refused. The toggle is useful only when the agent is not
    loaded.
  - Under the real LaunchAgent, exit 6 is an unsuccessful exit, so an agent
    that finds a toggle-started holder is relaunched every 60 seconds until
    that holder quits, and then takes over.

P6, the memory cost of path S, no longer needs an answer. No proposed default
is waiting.

## Step 0: which path

No code. One question decides the path: **does ThreatLocker's approval of the
Command Line Tools tree survive an Apple update without anyone acting?**

Two sources answer it:

1. **The owner's own record.** Apple replaced the tree on 2026-11-02. If no
   approval was requested between then and now for `git`, `swiftc`, or
   `python3`, the approval survived one update. The 2026-12-01 observations
   above are consistent with that but cannot show whether someone approved it.
2. **The ThreatLocker portal or IT.** The audit entry for one of those
   executions names the policy that allowed it: an Apple built-in or signer
   rule, or a per-file hash. The same lookup should say whether script files
   run by an allowed interpreter are themselves hashed or ringfenced.

The block on the compiled `camhold` does not answer this question. It shows that
an approval for this repo's own binary did not hold, which is the problem being
solved; it says nothing about how Apple's tree is approved.

| Answer                                               | Path                                           |
| ---------------------------------------------------- | ---------------------------------------------- |
| Approved by signer or built-in; no action was needed | **S**, falling back to J if gate S fails.      |
| Approved by hash; each update needs a new approval   | **J**.                                         |
| Cannot be determined                                 | **J**, because it does not depend on the tree. |

The answer is recorded in HOLD-CAMERA.md with its date and source.

**Outcome (2026-12-01): the owner chose path J.**

## Path S: run `camhold.swift` in script mode

`camhold.swift` is top-level code, so `/usr/bin/swift camhold.swift <flags>`
runs it as written. The menu, the threading, the signal handlers, the exit
codes, and the log lines are the existing ones. Nothing is compiled to disk, so
an edit produces no new hash. Its only change is the command-line control
described under [Control from the command line](#control-from-the-command-line).

What is different from the compiled binary, and therefore what the gate tests:

- **Startup is slow and variable.** The file is compiled in memory on every
  launch. `hold-camera.sh` currently sleeps a fixed 2 seconds before applying
  the preset, on the assumption that the holder has taken the format by then.
  With a multi-second compile the preset would run before the crop exists,
  which breaks the load-bearing ordering. Hence P7.
- **Memory.** The process is the Swift compiler front end, not a 150 KB binary.
- **Optimization.** Script mode is unoptimized by default. The per-frame work is
  small, so the gate checks the `wait` term instead of assuming.
- **TCC subject.** A different process holds the camera.
- **Exposure.** The holder stops working whenever Command Line Tools is absent,
  blocked, or redirected by `xcode-select`. That is the exposure Step 0
  accepted.

### Gate S

A run against the real C925e through `hold-camera.sh` with `CAMHOLD_IMPL=script`.
Stop at the first failure and take path J. **Run S7 first:** with no manual
grant it can end this path in minutes.

- **S1. No kill.** Reaches steady state from a terminal and from the LaunchAgent
  with no exit 137.
- **S2. Edited source.** Change a log string in `camhold.swift`, run again from
  both launch paths, confirm the new string appears and nothing is blocked, then
  revert. This is the event the whole effort exists to survive.
- **S3. Startup and readiness.** Time from launch to the `holding … at` line,
  once warm and once cold (after a reboot). The readiness wait in
  `hold-camera.sh` must cover both, and the preset must land after the format.
- **S4. Memory.** Record resident size while holding. The owner accepts it or
  the gate fails (P6).
- **S5. Glitch numbers.** At least five real steals. In each, `wait` ≤ 80 ms,
  and `write` and `camera` within 20 ms of the compiled holder's figures in
  HOLD-CAMERA.md.
- **S6. Stop paths.** The toggle's stop releases the camera. Quit from the menu
  leaves status 0 and launchd does not relaunch. `restart-hold-camera.sh`
  reports the restart correctly.
- **S7. Camera grant, with no manual step.** Tested at agent start with the hold
  off, because that is when access is requested, and again from a terminal.
  Access must come from an existing grant or from the automatic prompt. Record
  which subject System Settings lists. If the holder is denied or killed under
  the LaunchAgent and no prompt appears, path S fails.
- **S8. Sleep and wake.** One cycle. Record whether the holder stalls, as the
  compiled one does, or fails differently.
- **S9. Soak.** One hour holding. Resident size at the end within 20 MB of the
  start.
- **S10. Command-line control.** From a terminal, against a holder the
  LaunchAgent started: `on`, `status`, `preset`, `off`, `toggle`, and `quit`
  each do what the matching menu item does, the menu shows the same state, and
  `quit` leaves status 0 with no relaunch.

## Path J: port to JavaScript for Automation

A new root-level file, **`camhold.jxa`**, run as
`/usr/bin/osascript -l JavaScript camhold.jxa <flags>`.

The extension is deliberate. `lint:copyright` requires the GPL header in every
`*.js` and `*.ts`, and `xo` lints `*.js`; a file named `.jxa` is seen by neither,
and osascript runs it (measured). The file carries a descriptive header block
matching `camhold.swift`'s, with no GPL block, since the sibling Swift file has
none either.

### Threading model: everything on the main thread

This is the one structural change from the Swift program, and it removes the
hardest part of revision 1.

The sample-buffer delegate is given the **main** dispatch queue, obtained as
`NSOperationQueue.mainQueue.underlyingQueue`. Frames, timers, and menu actions
therefore all arrive on the main thread. There are no callbacks from a foreign
thread into the script, no hop back for the menu, and no lock.

Consequences that follow from it:

- **Nothing may block the main thread for long.** The format write blocks for
  about 195 ms, as it blocks the delegate queue in Swift; that is accepted. The
  preset must not block: `set-camera-defaults.sh` is started with `NSTask` and
  not waited on, and a timer polls for its exit.
- **The start sequence is timers, not sleeps.** `turnOn` starts the session,
  schedules the format write 0.5 s later, schedules the preset 2.0 s after that,
  and enters `holding` when the preset process has exited. Each step first
  checks that its generation is still current.
- **Timers are added in the common run-loop modes,** so an open menu does not
  stall the start sequence.
- **The generation counter stays, without its lock.** It is what makes a hold
  switched off during the start sequence stay off.
- **No completion blocks.** A block would be called on a background thread.
  `NSTask`'s termination handler is not used. Camera access is the one place a
  block may be unavoidable; see below.

### Components

- **Argument parsing.** A hand loop over `run(argv)` matching the Swift `while`
  loop, per the [Behavior contract](#behavior-contract).
- **Framework loading.** Load the AVFoundation bundle, then reach every
  AVFoundation class through `NSClassFromString`. Import CoreMedia and
  CoreVideo for the C calls.
- **Device and format selection.** A discovery session for external video
  devices, passing the literal strings `AVCaptureDeviceTypeExternal` and `vide`
  because the constants are not bridged. Match by name. Choose the **first**
  format in order whose dimensions equal the requested size, as Swift's
  `first(where:)` does; the camera has two 1024×576 formats and the first is the
  30 fps one.
- **Camera access.** Read `authorizationStatusForMediaType`. Authorized
  proceeds; denied or restricted logs `camera access denied` and exits 3. For
  not-determined, request access with a block that does nothing, then poll the
  status from the run loop. Gate J8 decides whether that block is safe and, if
  it is not, whether starting the session raises the prompt by itself. There is
  no manual fallback: if the prompt cannot be raised, path J fails its gate.
- **Drift core.** A plain JavaScript object with no Objective-C calls. It takes
  `(width, height, now)` and two injected functions, one that writes the format
  and one that reports a state change. It holds the settle/backoff logic ported
  line for line from `camhold.swift:157-215`: the first correction waits
  `settle`; later ones wait `backoff`, which doubles from `retry` to a 2.0 s
  ceiling; `waitedBeforeWrite` is set once per drift; `forgetDrift` resets
  everything. Its clock is `NSProcessInfo.systemUptime`, which is monotonic.
  Swift uses wall-clock `Date()`; this is a deliberate improvement, since a
  clock step would otherwise distort one glitch measurement.
- **Watcher.** A registered Objective-C subclass that implements the
  sample-buffer delegate method **without declaring the protocol**, with all
  three arguments typed as objects. It reads the frame's dimensions through
  `CMSampleBufferGetImageBuffer`, `CVPixelBufferGetWidth`, and
  `CVPixelBufferGetHeight`, each bound with `ObjC.bindFunction` to take and
  return objects, and hands them to the drift core. It ignores frames while
  the hold is off, so a frame still queued when the session stops cannot start
  a drift.
- **Hold.** The `off` / `starting` / `holding` state machine, `turnOn`,
  `turnOff`, `startInitial`, `takeFormat`, and `runPreset`. The preset asymmetry
  is preserved: `startInitial` takes the format only and leaves the preset to
  `hold-camera.sh`, whereas `turnOn` runs the preset itself. The script's own
  path comes from `NSProcessInfo.arguments[3]`, with symlinks resolved, and the
  holder exits 5 if that argument does not name `camhold.jxa`.
- **Menu controller.** `NSStatusItem` with the state line, toggle, re-apply, and
  quit; the four glyphs; accessory activation policy. Its target is an instance
  of a registered subclass. The menu's automatic item validation is switched
  off, so that the enabling and disabling done by `render` is what applies.
  This is the component the headless floor removes.
- **Control observer.** A method on a registered subclass, registered with the
  distributed notification center for immediate delivery. It calls the same
  hold functions the menu items call. It does not depend on the menu controller,
  so it is present in a headless build.
- **State file.** Written on every state transition, never per frame. See
  [Control from the command line](#control-from-the-command-line).
- **Main wiring.** Build the session, input, and output; attach the watcher;
  honor `--start-off`; run the application.

### Rules that come from measured bridge behavior

- **The delegate protocol is not declared.** Declaring
  `AVCaptureVideoDataOutputSampleBufferDelegate` forces the protocol's own
  method types, and registration fails if any others are given. Under those
  types the frame arrives as a pointer that none of the C calls can read: the
  dimensions come back as 0×0 or the image buffer as nil, in all three
  bindings tried. Declared as objects with no protocol, the frame reads
  correctly. AVFoundation accepts the delegate either way.
- **64-bit integers come back as strings.** `count`, the authorization status,
  and the pixel-buffer width and height all arrive as strings such as `"3"`.
  Every one is converted with `Number()` before it is compared. The first
  prototype run reported `camera access denied` for this reason alone. Booleans,
  32-bit integers, and doubles arrive as their own types.
- **Signals.** Install no handlers. `SIGTERM` terminates by default (status
  143). The `stopping` line is logged only by Quit.
- **Quit.** Log `stopping`, then call C `exit(0)`. Status 0 is what tells
  launchd the exit was deliberate.
- **Errors in callbacks.** Every method the Objective-C runtime can call wraps
  its body in `try`/`catch`. The handler logs `internal error: <message>` and
  calls `exit(5)`. An uncaught error would otherwise exit 1, which collides with
  the usage code.
- **Error out-parameters.** Pass `null` for every `NSError**` and act on the
  return value alone. Never read an error through `Ref()`; it crashes the
  process. This applies to `lockForConfiguration:`, to
  `deviceInputWithDevice:error:`, and to `NSTask` launch. The format is written
  only when the lock returned true, and a nil input exits with a logged error
  instead of being added to the session. The one visible cost is that
  `could not re-assert format` no longer carries the system's error text.
- **Object lifetime.** How the bridge retains wrapped objects is not documented,
  so every long-lived object is held in a top-level variable for the life of
  the process: the application, the menu controller, the status item, the menu
  and its items, the session, input, output, watcher, device, chosen format,
  every repeating timer, and any `NSTask` in flight.
- **Side effects only in `run`.** The top level defines functions and registers
  classes and does nothing else, so the test file can load it.

### Tests

**`camhold-test.jxa`**, run as `/usr/bin/osascript -l JavaScript camhold-test.jxa`.
It reads `camhold.jxa`, evaluates it, and drives the drift core with a fake
clock. It needs no camera and introduces no hash. It is not wired into
`npm test`, which is lint only.

Cases: the first correction waits `settle`; the second waits `retry`; backoff
doubles to the 2.0 s ceiling and stays there; `waitedBeforeWrite` is set once; a
recovered stream resets everything; `forgetDrift` resets everything; the two
`back to` log lines are produced with the right three-part split; a failed
write still advances the backoff; interval parsing rejects the cases listed in
the contract. The backoff path is covered here because no hardware test
exercises it.

### Gate J

A throwaway spike against the real C925e. **The spike lives outside this
repository,** so that the process patterns below never match it. Stop at the
first failure. A J5 failure means ship headless. Any other failure leaves only
the compiled Swift holder, which is blocked today and would need a new
ThreatLocker approval. **Run J8 first:** with no manual grant it can end this
path in minutes.

- **J0. Unit tests pass** under `/usr/bin/osascript`.
- **J1. No kill, including after an edit.** The spike reaches steady state from
  a terminal and from the LaunchAgent. Then change its content and run it again
  from both. No exit 137 and no loss of camera access.
- **J2. Camera control.** Discover the camera, choose the format, build the
  session, start it, take the configuration lock, and write `activeFormat`.
  Confirm the lock's boolean return is honored.
- **J3. Frames on the main queue.** The delegate receives frames and the three
  C calls return correct dimensions. Alongside, log whether `activeFormat`
  changes during a steal, to settle that unknown.
- **J4. Drift correction.** At least five real steals. In each, `wait` ≤ 80 ms,
  and `write` and `camera` within 20 ms of a control run of `camhold.swift` in
  script mode on the same day. The figures in HOLD-CAMERA.md are no longer the
  baseline: on 2026-12-01 the write took 224 to 260 ms for the Swift source
  itself, against 192 to 202 ms when those figures were taken. Then one steal
  while the menu is held open, to confirm correction continues.
- **J5. Menu bar.** The status item appears with no Dock icon, shows all four
  glyphs, and each item acts. **This is the headless decision point.**
- **J6. Stop paths.** `kill -TERM` ends the process and releases the camera.
  Quit leaves status 0 and launchd does not relaunch. `hold-camera.sh` turns
  the holder's 143 into its own 0.
- **J7. Error behavior.** Inject a throw into the frame delegate and confirm the
  process exits 5 once, not silently and not with status 1. If it can be
  arranged, force a lock failure and confirm the logged path is taken.
- **J8. Camera grant, with no manual step.** At agent start with the hold off,
  and again from a terminal. Access must come from an existing grant or from
  the automatic prompt; if the holder is denied under the LaunchAgent and no
  prompt appears, path J fails. Record the subject System Settings lists. Then,
  if that subject can be reset without touching any other application's grant,
  reset it and exercise the not-determined path: first with the empty block,
  and if the block is unsafe, by starting the session with no request. If the
  subject cannot be reset in isolation, skip the reset and record the
  not-determined path as untested.
- **J9. Soak.** One hour holding, with a timer that allocates and discards
  objects to provoke garbage collection. Afterwards open the menu and use every
  item. Resident size at the end within 10 MB of the start; average CPU no more
  than twice the compiled holder's or 5% of one core, whichever is larger.
- **J10. Sleep and wake.** One cycle, behavior recorded. Since revision 6 the
  pass criterion is that the hold is back, at 1024x576 with the preset applied,
  within 30 seconds of the wake and with no command.
- **J11. Command-line control.** From a terminal, against a holder the
  LaunchAgent started: `on`, `status`, `preset`, `off`, `toggle`, and `quit`
  each do what the matching menu item does, and `quit` leaves status 0 with no
  relaunch. This step is what makes a headless build usable, so it is run
  before J5's outcome is decided.

Nothing here tests automatically except J0.

### Gate J results so far

Run on 2026-12-01 from a terminal context, with the prototype in
`~/camhold-gate-j/`. Steals were simulated by a second osascript process that
opens the camera at 1920×1080; no real client has been tried. The remaining
steps and their commands are in `~/camhold-gate-j/GATE.md`.

| Step | Result                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| J0   | Passed: 33 checks.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| J1   | Passed from a terminal, across many edits. Not yet run under launchd.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| J2   | Passed. Discovery, format choice, session, lock, and format write all work; the uncontended write took 222 to 261 ms.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| J3   | Passed. Frames arrive on the main thread with correct dimensions. `activeFormat` did follow a steal, but at startup it reported 1024×576 while the first frame was still 1920×1080, so frames stay the primary signal.                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| J4   | Passed against simulated steals: five recoveries of 415 to 450 ms (wait 35 to 60, write 231 to 232, camera 148 to 158). The Swift source under the same steals: 406 to 460 ms (wait 34 to 60, write 224 to 260, camera 146 to 158). One steal by a real client under the LaunchAgent recovered in 421 ms (wait 40, write 234, camera 146). Four more and the open-menu case are not yet run.                                                                                                                                                                                                                                                                 |
| J5   | Passed by the owner's report: under the LaunchAgent the menu bar item and its actions work.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| J6   | Passed from a terminal: `SIGTERM` gives 143 and the launcher turns it into 0; Quit gives 0. Not yet run under launchd.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| J7   | Passed: an injected throw in the frame callback logged `internal error` once and exited 5. A lock failure was not forced.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| J8   | Passed under launchd with the hold off: access was not-determined, the request with an empty block did not crash, and access was then granted with no manual step. The subject TCC lists is not yet recorded.                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| J9   | Not yet run. Short runs held at 145 to 168 MB resident and 1 to 5% of a core.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| J10  | **Failed**, by accident, on 2026-12-01. The lid was closed from 12:13 to 12:25 with the holder resident and the hold off. The next `on` logged `could not take the format`, then applied the preset and entered `holding`, and `ctl.sh on` printed `holding`. The camera's format was 1920x1080 and no drift was logged, so no frames were reaching the holder. Restarting the holder fixed it: the same `on` then held 1024x576. See [Finding: the holder does not survive sleep](#finding-the-holder-does-not-survive-sleep). After the changes in revision 6, a software re-attach and the wake handler both recover; a real sleep has not been repeated. |
| J11  | Passed terminal to terminal: `status`, `on`, `preset`, `off`, `toggle`, `quit`, and a start cancelled by `off`. Also passed against the holder the LaunchAgent started: its log shows the hold switched on and off twice from the command line.                                                                                                                                                                                                                                                                                                                                                                                                              |

### Finding: the holder does not survive sleep

HOLD-CAMERA.md already says this of the Swift holder: after the machine sleeps,
the hold stops working until the holder is restarted. The prototype behaves the
same way, and the run showed two more things.

- **The camera's registers went back to neutral over the sleep.** That is the
  unexplained reset noted under [The preset selector](#the-preset-selector):
  pan/tilt 0 0 and zoom 100 after the wake, where 7200 0 and 200 had been
  written before it.
- **The failure was reported as success.** The format write failed, and the
  holder still ran the preset, entered `holding`, and showed that state to
  `ctl.sh`. With no frames arriving, the drift loop had nothing to notice. The
  only trace was one log line.

**Cause, established afterwards.** The camera was detached over the sleep and
re-attached 7 seconds after the wake: its USB attach time in `ioreg` falls at
12:25:38, against a wake at 12:25:31. A camera object does not survive that.
The holder kept the object it found at startup, so its format write failed and
its session delivered nothing. Resetting the camera over USB from software
reproduces the failure exactly with the unchanged prototype: the same log, the
same false `holding`, and a format that is not 1024x576.

The owner decided on 2026-12-01 that both gaps are to be closed. Both are built
in the prototype.

**A start is judged by evidence.** When the start sequence ends, the hold is
`holding` only if frames arrived, the format was written or the frames already
have the right size, and the preset ran and exited 0. Otherwise the hold is
`failed`, with one of these reasons:

```text
no frames from the camera
could not take the format
the preset could not be run
the preset failed (exit N)
```

- A failed start releases the camera and logs
  `hold failed: <reason>; camera released`. `on` tries again from `failed`;
  `off` clears it.
- A re-applied preset that fails while the hold is working does not end the
  hold. The state stays `holding`, and the menu's state line and `status` show
  `preset failed (exit N)` until a later preset succeeds.
- On the launch path, where the launching script applies the preset, the
  holder checks the frames and the format two seconds after it starts.

**Recovery.** The holder observes three things and answers each by looking the
camera up again and building a new session:

| Event                                  | What the holder does                                                |
| -------------------------------------- | ------------------------------------------------------------------- |
| The machine wakes                      | Rebuilds 3 seconds later.                                           |
| The held camera is detached            | Drops the session and enters `no-camera`.                           |
| A camera matching `--name` is attached | Rebuilds 2 seconds later.                                           |
| No camera at a rebuild                 | Enters `no-camera` and looks again every 30 seconds, as a backstop. |

- After a rebuild the hold is switched on again if the last command was `on`,
  by the full start sequence, so the preset is re-applied. That matters,
  because the re-attach puts the camera's registers back to neutral.
- `on` while there is no camera is remembered, and the hold starts when the
  camera returns.
- At startup, a missing camera still exits 2 as before. Waiting applies only
  to a holder that had a camera and lost it.
- The attach and detach notifications are AVFoundation's and do arrive in an
  osascript process, which was the open question.

**Run on 2026-12-01 against the C925e.** A real sleep cannot be triggered from
a script here, so the wake handler was run by a gate-only control command, and
the re-attach by resetting the camera over USB.

| Check                                                               | Result                                                                                                |
| ------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| Unit tests                                                          | 49 checks passed, 16 of them new: the start outcomes and the one-holder check.                        |
| Old prototype: hold off, re-attach, `on`                            | Reproduced the failure: `could not take the format`, then `holding`, format 640x480.                  |
| New prototype: hold off, re-attach, `on`                            | Rebuilt while off; `on` gave `holding`, exit 0, format 1024x576.                                      |
| Re-attach while holding, from a terminal and under launchd          | `no-camera`, then `starting`, then `holding` within about 6 seconds; preset re-applied and read back. |
| Wake handler while holding, from a terminal and under launchd       | Rebuilt and back to `holding`.                                                                        |
| `on` with a preset that exits 7                                     | `failed: the preset failed (exit 7)`, exit 2, camera released.                                        |
| `on` again with the preset still failing, then with it working      | `failed` again with exit 2, then `holding` with exit 0.                                               |
| `preset` with a preset that exits 7, while holding                  | `holding: preset failed (exit 7)`, exit 2; the hold stayed on.                                        |
| A second holder beside the first, from a terminal and under launchd | `another holder is running (pid N)`, exit 6; the launcher did not apply the preset.                   |

Not run: a real sleep and wake with the new prototype, which is step J10 again
and needs the owner; a camera that stays detached, so `no-camera` was seen only
for the moment a reset takes; a start with no frames, which is covered by the
unit tests only; and the menu bar item in the `failed` and `no-camera` states,
which nobody has looked at.

### Finding: the preset half is blocked, so a working hold shows no change

With the hold on under the LaunchAgent, the owner saw no effect on the picture.
The holder was doing its job: the format was held and a steal was corrected.
The preset was not applied. Every run of `set-camera-defaults.sh` ended with

```text
mmap(size=0x8BA00) failed with errno=1
```

from `node_modules/usb/prebuilds/darwin-x64+arm64/node.napi.node`, and the
holder logged `applied camera preset (exit 1)`. That is the endpoint-security
block HOLD-CAMERA.md describes, byte for byte. Both of its checks agree: the
same load fails from a terminal, and another native module in the same tree
loads. The file is unchanged since 2026-09-22.

Three consequences for this plan:

- **Path J cannot deliver a cropped picture alone.** Revision 1 put the preset
  out of scope on the grounds that it was unaffected. It is affected by the
  same problem: it depends on a compiled file that is allowlisted by hash, and
  that file is blocked today.
- **Two artifacts that used to run are now blocked without having changed:**
  the `camhold` binary of 2026-10-14 and this module of 2026-09-22. Why their
  approvals lapsed is a question for the ThreatLocker portal or IT, and the
  answer bears on how long any new approval will last.
- **The holder reported success while the preset failed.** It logged the exit
  status, entered `holding`, and showed ●. The Swift holder does the same. A
  failed preset should be visible in the menu's state line and in
  `camhold-ctl.sh status`. Revision 6 does this; see
  [Finding: the holder does not survive sleep](#finding-the-holder-does-not-survive-sleep).

Options. The owner chose option 2 on 2026-12-01:

1. Request approval for the `usb` module as it stands. It restores the picture
   at once, and lasts until `npm install` replaces the file or the approval
   lapses again.
2. Apply pan, tilt, and zoom without a native module, by sending the UVC
   control requests from `osascript` through an Apple framework. This would
   make the whole arrangement free of this repo's hashes.

**Option 2 was probed on 2026-12-01 and works.** `~/camhold-gate-j/preset.jxa`
opens the camera through Apple's IOUSBHost framework and sends the same UVC
requests `uvcc` sends.

- It read zoom 100 (range 100 to 500) and pan/tilt 0 0, which confirmed the
  preset had not been applied.
- It wrote zoom 200 and pan/tilt 7200 0, and read the same values back.
- Under the LaunchAgent, with this as the holder's preset, `on` logged
  `Applied pan/tilt 7200 0 and zoom 200.` and `applied camera preset (exit 0)`.
- Running it while the hold was on did not disturb the stream, and the values
  survived a simulated steal.

Whether the picture is visibly cropped has not been checked by eye.

What the probe established about the bridge, as rules for a real version:

- **The request structure travels as one integer.** The method takes an
  eight-byte structure by value, which the bridge cannot build, so the call
  goes through `objc_msgSend` bound with the structure declared as an integer.
  That relies on the arm64 calling convention; this machine is arm64.
- **That integer must stay exact in a JavaScript number.** A request length of
  4096 silently corrupted the request, which returned success with zeroed
  data. Lengths of 2, 8, and 1024 are exact. The configuration descriptor is
  2443 bytes, and its first 1024 are enough to find the VideoControl interface
  (0) and the camera terminal (1).
- **Bytes cross the bridge as base64 text,** in both directions. `NSData`'s
  description truncates.
- **One open handle at a time.** A second `IOUSBHostDevice` for the same camera
  returned nil while the first was alive, so the handle is destroyed before
  the script exits.
- **The matching dictionary needs one extra retain,** because the service
  lookup consumes a reference.

### The preset selector

Decided by the owner on 2026-12-01 and built the same day: the script keeps
`uvcc` and gains the probe's approach as a second implementation, with the new
one as the default.

- **`set-camera-defaults.jxa`** is new, at the repository root. It is the probe
  with argument checking added and no values of its own: it takes zoom, pan,
  tilt, vendor, and product as arguments, or `read` with vendor and product. It
  exits 1 on bad arguments, 2 when the device is absent, 3 when it cannot be
  opened, 4 when a request fails, and 5 when the camera reports other values
  after the write.
- **`set-camera-defaults.sh`** reads `CAMPRESET_IMPL`. With `jxa`, the default,
  it replaces itself with `/usr/bin/osascript` running the new file. With
  `uvcc` it continues into the previous code, which is unchanged. Any other
  value exits 1. The values stay at the top of the script, in one place.
- **The closing line is the same** in both, so the holder's log reads as
  before. Under `jxa` it is printed only after the readback agrees.

Run on 2026-12-01 against the C925e, from a terminal:

| Check                                          | Result                                                              |
| ---------------------------------------------- | ------------------------------------------------------------------- |
| No arguments, and a non-numeric zoom           | Usage line, exit 1.                                                 |
| An absent device, with a negative pan          | `Could not find USB device 1:2.`, exit 2. The minus sign is passed. |
| `read` before                                  | `pan/tilt 0 0 zoom 100`                                             |
| `./set-camera-defaults.sh`                     | `Applied pan/tilt 7200 0 and zoom 200.`, exit 0.                    |
| `read` after                                   | `pan/tilt 7200 0 zoom 200`                                          |
| The same script from another working directory | Applied, exit 0.                                                    |
| `CAMPRESET_IMPL=bogus`                         | `Unknown CAMPRESET_IMPL 'bogus'; use jxa or uvcc.`, exit 1.         |
| `CAMPRESET_IMPL=uvcc`                          | Reaches Node and fails with `ERR_DLOPEN_FAILED`, exit 1, as before. |

Not run: the repository's script as the preset of a holder under launchd. The
gate holder still calls the copy in `~/camhold-gate-j/`, which is the same
code without the argument checks. Also not run: a real pan to a negative value,
and the `uvcc` branch to completion, which cannot be until the `usb` module is
approved.

One observation from that run is unexplained. The `read` before the write
showed the camera at its neutral values, though the probe had left it at
7200 0 and 200 earlier the same day and the hold had been off since. Something
reset the registers in between; what did was not established. It does not
affect the hold, which applies the preset every time it is switched on.

## Control from the command line

A new root-level script, **`camhold-ctl.sh <on|off|toggle|preset|quit|status>`**,
controls a running holder. It works whether or not the menu bar item exists.

- **Transport.** A distributed notification named `com.dweibel.camhold.control`
  whose object is the command word. The holder observes it with a target and
  selector, registered for immediate delivery, and handles it on the main
  thread. `camhold-ctl.sh` posts it with a one-line
  `/usr/bin/osascript -l JavaScript -e`, so the script adds no executable.
  Delivery between two osascript processes is measured; delivery from a
  terminal to a holder the LaunchAgent started is a gate step.
- **Commands do what the menu items do, with the same guards.** `on` starts
  the hold when it is off or failed, and is remembered when there is no camera.
  `off` stops a hold that is holding or starting, and clears `failed`. `preset`
  runs only while holding. `toggle` is `off` when the hold is holding or
  starting and `on` otherwise. `quit` logs `stopping` and exits 0.
- **State file.** The holder writes one line,
  `<state> <pid> <presets run> [detail]`, to `~/Library/Caches/camhold/state` on
  every transition. The state is `off`, `starting`, `holding`, `drifted`,
  `failed`, or `no-camera`. The detail is the reason for `failed`, or
  `preset failed (exit N)` after a failed re-apply. The count of presets run is
  how `preset` knows its own run has finished. The path is fixed so that it
  does not depend on the launch context's `TMPDIR`.
- **`status`** prints the state, followed by a colon and the detail when there
  is one, and exits 0 when the recorded PID is a live holder; otherwise it
  prints `not running` and exits 1. A holder that was killed leaves a stale
  file, which is why the PID is checked.
- **`on`, `off`, and `preset` report what happened.** They wait for the state
  file to show the result and print it as `status` does.

  | Exit | Meaning                                                                |
  | ---- | ---------------------------------------------------------------------- |
  | 0    | Done.                                                                  |
  | 1    | No holder is running, or it did not respond in time.                   |
  | 2    | The hold did not come on, or the preset failed. The reason is printed. |

- **It does not start a holder.**
- **The notification is a broadcast.** Every running holder would receive
  every command and rewrite the state file, which is why only one holder runs
  at a time.
- **Any process in the login session can post the notification.** That is
  accepted: the only thing it can do is switch this hold.
- **`toggle-hold-camera.sh` is unchanged and optional.** It still starts and
  stops the whole holder application, as it does today, and still does not know
  about the hold switch.
- **Path S.** `camhold.swift` gains the observer and the state file, using
  `DistributedNotificationCenter`. In script mode the edit costs no hash. A
  compiled fallback built from the same source would carry it too.

## Headless contract (path J only)

This applies only if J5 fails. Path S keeps the Swift menu.

- `camhold.jxa` creates no status item. Nothing else about it changes: the hold,
  the drift loop, the preset, the control observer, and the state file do not
  depend on the menu.
- **The LaunchAgent stays,** and `--start-off` stays valid. The holder is
  resident from login with the hold off, and `camhold-ctl.sh on` switches it on.
- **Wording.** The two log lines that end in "the menu bar item", the two
  closing messages in `hold-camera.sh`, and the notification in
  `restart-hold-camera.sh` name `camhold-ctl.sh` instead. The readiness wait
  matches the start of the `holding … at` line, so it is unaffected.
- **Seeing the state.** `camhold-ctl.sh status` replaces the glyph. HOLD-CAMERA.md's
  menu bar section says that the default holder has no menu and that the
  compiled Swift holder (`CAMHOLD_IMPL=binary`) still has one.

## Behavior contract

These hold for whichever implementation runs. Path S satisfies them by
construction; path J must be checked against them.

**Exit codes.**

| Code | Cause                                                                               |
| ---- | ----------------------------------------------------------------------------------- |
| 0    | Quit from the menu or the `quit` command. Under Swift, also `SIGINT` and `SIGTERM`. |
| 1    | Unknown flag (prints the usage line), or a bad `--settle` / `--retry`.              |
| 2    | No camera matching `--name`.                                                        |
| 3    | Camera access denied.                                                               |
| 4    | The camera has no format of the requested size.                                     |
| 5    | Path J only: an internal error in a callback, or an unresolvable script path.       |
| 6    | Path J only: another holder is already running.                                     |

**Argument handling.** Unknown flags print the existing usage line and exit 1.
`--settle` and `--retry` accept a non-negative finite decimal number and
otherwise print `camhold: <flag> needs a non-negative number of seconds` and
exit 1; an empty string, a negative number, `nan`, and `inf` are all rejected. A
malformed `--size` silently keeps the default, and `--name` with no value keeps
the default, as in Swift. No abbreviations, no `--flag=value`, no `-h`.

**Log lines that must match byte for byte,** because HOLD-CAMERA.md tells
readers to diagnose by them. All go to standard error with the `camhold: `
prefix.

```text
stream format changed to WxH
re-asserted WxH (write N ms)
back to WxH after N ms (wait N + write N + camera N)
back to WxH after N ms
holding <device> at WxH; Ctrl-C or the menu bar item to stop
<device> found; hold is off, switch it on from the menu bar item
hold on; holding WxH
hold off; camera released
applied camera preset (exit N)
no camera matching "<name>" (found: [...])
camera access denied
<device> has no WxH format
stopping
```

Path J adds these, which have no Swift counterpart:

```text
hold failed: <reason>; camera released
hold off
woke from sleep; rebuilding the camera session
camera detached; waiting for it
camera attached; rebuilding the camera session
camera session rebuilt
no camera matching "<name>"; waiting for it
hold wanted; it starts when the camera returns
another holder is running (pid N)
```

`applied camera preset (exit N)` keeps its wording although N may be non-zero,
because readers already diagnose by it; the `hold failed` line that follows
says what it meant.

Numbers are formatted with no decimals. Other lines may differ in wording where
the language differs. In a headless build, the two lines that end in "the menu
bar item" end differently, as the headless contract says.

## Script and LaunchAgent changes

Root-level scripts only; nothing under `src/`.

- **`hold-camera.sh`**
  - Reads `CAMHOLD_IMPL`: `binary` (the compiled holder), `script` (path S), or
    `jxa` (path J). The default is whichever path was shipped. An unknown value
    exits 1.
  - `binary` keeps the existing `swiftc` build guard exactly as it is, so the
    fallback stays buildable and the stale-binary check stays in force.
  - `script` runs `/usr/bin/swift "${SCRIPT_BASE_ABSOLUTE}/camhold.swift"`;
    `jxa` runs `/usr/bin/osascript -l JavaScript "${SCRIPT_BASE_ABSOLUTE}/camhold.jxa"`.
    Both use the absolute path, which the process patterns rely on.
  - **Readiness wait (script mode).** Instead of the fixed 2 second sleep, the
    script copies the holder's standard error to a private temporary file while
    still passing it through, waits for the `holding … at` line for up to 120
    seconds, then waits 2 seconds and applies the preset. On timeout it logs
    and exits non-zero. `$!` must remain the holder's own PID. `binary` and
    `jxa` keep the fixed sleep.
  - **Exit-143 mapping (jxa mode).** If the holder ends with status 143, the
    script exits 0. The Swift holder exits 0 on `SIGTERM`, so without this a
    hand-run `pkill` would make launchd relaunch the agent.
- **`restart-hold-camera.sh`** — the `pgrep` pattern is rewritten to match the
  three holder forms and nothing else: the compiled binary's path, `swift-frontend`
  interpreting `camhold.swift`, and `osascript` running `camhold.jxa`. It must
  not match an editor or pager opened on any `camhold*` file, which the current
  substring does.
- **`camhold-ctl.sh`** — new. See
  [Control from the command line](#control-from-the-command-line).
- **`set-camera-defaults.sh`** and **`set-camera-defaults.jxa`** — done in
  revision 5. See [The preset selector](#the-preset-selector). HOLD-CAMERA.md
  and CLAUDE.md were updated for the preset at the same time; their updates
  below for the holder are still to do.
- **`toggle-hold-camera.sh`** — unchanged.
- **The LaunchAgent plist** — unchanged, headless or not.
- **HOLD-CAMERA.md** — updated:
  - the Step 0 answer, with date and source;
  - `CAMHOLD_IMPL` and how to switch back to the compiled holder;
  - `camhold-ctl.sh` and its six commands, next to the menu bar section;
  - "One-time preparation" no longer builds anything in script or jxa mode;
  - the camera-permission subject found by the gate, and the fact that a
    manual grant is not part of the setup;
  - the denial-at-login relaunch loop;
  - the `pkill` instruction, rewritten with the anchored pattern;
  - the ThreatLocker notes, amended to say what the shipped holder depends on;
  - the sleep/wake behavior found by the gate;
  - the stale `~/.camholdrc` note, removed, since no version of camhold reads
    that file any more.
- **CLAUDE.md** — the list of hold files, the build instruction, and the
  stale-binary note are updated to say which implementation runs by default and
  that the build guard applies only to `CAMHOLD_IMPL=binary`.

## Keeping camhold.swift

On path S it is the program. On path J it is the fallback, reached with
`CAMHOLD_IMPL=binary`, with its build guard intact. Either way the file stays.

**The compiled fallback is not working as of 2026-12-01.** The `camhold` binary
built on 2026-10-14 is killed with status 137 before it reaches its own code,
from a terminal and under the LaunchAgent, and the agent has been relaunching it
every 60 seconds. No crash report is written, which matches the endpoint-security
block HOLD-CAMERA.md describes; the ThreatLocker log was not available to confirm
it. Until that binary is approved again, "fall back to the compiled holder" is
not an available outcome, and there is no working holder of any kind.

**The fallback does less than the default.** `failed`, recovery after sleep,
the one-holder check, and command-line control exist only in the path J holder.
Running with `CAMHOLD_IMPL=binary` means the Swift holder's behavior as
HOLD-CAMERA.md describes it today, including a restart by hand after sleep.
Porting those to `camhold.swift` is not planned while its binary is blocked.

## What is left to the implementer

- `hold-camera.sh` in jxa mode must not apply the launch-path preset when the
  holder has already exited, which is what happens on exit 6.
- `restart-hold-camera.sh` stays, but HOLD-CAMERA.md stops presenting it as
  the routine answer to a sleep.

- The exact `pgrep` expression, within the requirement above.
- The mechanics of the readiness wait, within the requirement that `$!` stays
  the holder's PID.
- Path J: how the method type signatures are declared for the delegate, and
  whether the sample buffer is declared as an object or a pointer, settled in
  J3.
- Path J: exact wording of log lines not listed in the contract.

## Implementation and cutover

Revision 7, 2026-12-01. The prototype in `~/camhold-gate-j/` was moved into
the repository as a port, not a rewrite: the logic, the comments that record
measured bridge behavior, and the contract's log lines are the prototype's.

### What was built

- **`camhold.jxa`**, from `holder.jxa`. Changed only where the move required
  it: the control notification is `com.dweibel.camhold.control`, the state
  file is `~/Library/Caches/camhold/state`, the registered classes are
  `CamholdWatcher` and `CamholdTarget`, the header describes a shipped
  program, and the gate switches are renamed `CAMHOLD_TEST_*`. They and the
  `simulate-wake` control command stay, marked test-only in the header,
  because verification on this hardware needs them.
- **`camhold-test.jxa`**, from `holder-test.jxa`, loading `camhold.jxa`.
- **`camhold-ctl.sh`**, from `ctl.sh`. `simulate-wake` is accepted but not in
  the usage line.
- **`hold-camera.sh`**: `CAMHOLD_IMPL` with `jxa` as the default, `binary`
  with the build guard unchanged, and `script` with the readiness wait; exit
  143 becomes 0 in jxa mode; and no launch-path preset over a holder that has
  already exited.
- **`restart-hold-camera.sh`**: the anchored pattern, and a header that no
  longer presents it as the answer to a sleep.
- **`toggle-hold-camera.sh`**: changed, although this plan said it would not
  be. With the login agent's holder running, the toggle posted `Holding the
camera at 1024x576.` and exited 0 while its own holder had already exited 6. That is the silent failure this plan rules out. The smallest change that
  reports it: after starting, the toggle waits three seconds, and if its
  holder is gone it removes the PID file, posts
  `Camera hold did not start: <the holder's last log line>`, and exits 1.
  This supersedes "`toggle-hold-camera.sh` — unchanged" under
  [Script and LaunchAgent changes](#script-and-launchagent-changes) and the
  matching line under [Control from the command line](#control-from-the-command-line).
  A successful start now posts its notification three seconds later than
  before.
- **HOLD-CAMERA.md** and **CLAUDE.md**, as listed under
  [Script and LaunchAgent changes](#script-and-launchagent-changes).

Not changed: `camhold.swift`, anything under `src/`, and the LaunchAgent
plist. Because `camhold.swift` is untouched, the decision that command-line
control is built on both paths is carried out only on path J. Under
`CAMHOLD_IMPL=binary` or `script` there is no control observer and no state
file, and `camhold-ctl.sh` reports `not running`. That part is deferred, as
the rest of the Swift holder's catch-up is.

### Choices where the plan was silent

Each is the option closest to the prototype's behavior.

- **Script-path check.** The plan says the holder exits 5 if its own path does
  not name `camhold.jxa`; the prototype accepted any `.jxa`. `camhold.jxa`
  now requires the resolved path to end in `/camhold.jxa`, and otherwise
  behaves as the prototype did: it exits 5 when it first needs the preset's
  path, and the one-holder check is skipped. It does not exit at startup.
- **The dead-holder check applies in all three modes,** not only jxa. Before
  the launch-path preset, `hold-camera.sh` checks that the holder is alive; if
  not, it exits with the holder's status, or 1 if that was 0, as `hold.sh`
  did. The compiled holder's 137 therefore no longer runs the preset over a
  dead holder.
- **Readiness wait mechanics.** Standard error goes through a process
  substitution into `tee -a` on a `mktemp` file in `$TMPDIR`, so `$!` stays
  the holder; measured, `$!` was `swift-frontend` itself. The file is made
  only when a preset will follow, polled every 0.2 seconds for
  `^camhold: holding .* at `, and removed by the trap. A timeout prints
  `camhold did not start holding within 120 seconds; stopping it.` and exits 1.
- **The closing message with the hold off** names `camhold-ctl.sh on` in jxa
  mode, as `hold.sh` did, and keeps the old wording otherwise. An unknown
  `CAMHOLD_IMPL` prints `Unknown CAMHOLD_IMPL '<value>'; use jxa, binary, or
script.` and exits 1, mirroring `CAMPRESET_IMPL`.
- **The restart pattern** is
  `^(<dir>/camhold|[^ ]*/swift-frontend -frontend -interpret <dir>/camhold\.swift|/usr/bin/osascript -l JavaScript <dir>/camhold\.jxa)( |$)`,
  with dots in the directory escaped. `swift-frontend`'s own directory is not
  fixed, because `xcode-select` can move it. The restart notification now
  also names `camhold-ctl.sh on`.
- **`camhold-ctl.sh`'s liveness check** ends its match at `camhold\.jxa`
  followed by a space or the end of the line; the prototype's matched any
  command containing `/holder.jxa`.
- **The test file's "another script" case** names `set-camera-defaults.jxa`
  instead of the gate's `thief.jxa`, which is not in the repository.

### Results

Run against the C925e on 2026-12-01 with the prototype's agent stopped, first
from a terminal, then under the real LaunchAgent.
Steals were simulated with `~/camhold-gate-j/thief.jxa` at 1920x1080, and
re-attaches with `~/camhold-gate-j/reattach.jxa`. Before each `on`, the
registers were set to neutral and, where noted, the format to 1920x1080, so
that a reading of 1024x576 and 7200 0 / 200 afterwards is evidence of this
run. The format was read from a separate osascript process through
`activeFormat`, which reports the last format set.

| Step                                                 | Terminal                                                                                                                                                                                                                                                                                                                                                                        | Under the agent                                                                                                                                                                                                                               |
| ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1. `camhold-test.jxa`                                | Passed: 49 checks.                                                                                                                                                                                                                                                                                                                                                              | Not applicable.                                                                                                                                                                                                                               |
| 2. Arguments, exits 1, 2, 4                          | Passed. Usage line and 1 for `--bogus`, `-h`, `--settle=1`, `--sett 1`; the interval message and 1 for `nan`, `-1`, `inf`, empty, and missing; 2 for `--name Nope` with `found: ["Logitech Webcam C925e"]`; 4 for `--size 123x45`.                                                                                                                                              | Not applicable.                                                                                                                                                                                                                               |
| 3. `status`, `on`, `preset`, `off`, `toggle`, `quit` | Passed. From 1920x1080 and neutral registers, `on` printed `holding` in 3.6 s; format 1024x576, registers 7200 0 / 200. `toggle` went on and off; `preset` while off exits 1; `quit` exits 0 and the launcher 0.                                                                                                                                                                | Passed. From 1920x1080 and neutral registers, `on` gave `holding`, 1024x576, and 7200 0 / 200; `preset`, `off`, and `toggle` both ways passed. `quit` exited 0, the job's last exit code was 0, and launchd had not relaunched it 70 s later. |
| 4. Simulated steal                                   | Passed, three steals: 385, 386, 388 ms (wait 26 to 49, write 191 to 212, camera 147 to 148).                                                                                                                                                                                                                                                                                    | Passed, three steals: 380, 405, 423 ms (wait 36 to 49, write 199 to 223, camera 146 to 155).                                                                                                                                                  |
| 5. Failed preset                                     | Passed. `on` gave `failed: the preset failed (exit 7)` and 2, twice; then `holding` and 0. A failed `preset` while holding gave `holding: preset failed (exit 7)` and 2, the hold stayed on, and the next good one cleared it.                                                                                                                                                  | Not run.                                                                                                                                                                                                                                      |
| 6. Recovery                                          | Passed. Re-attach while holding: `no-camera`, `starting`, `holding` in 6 s, preset read back. `simulate-wake` while holding: `holding` again in 7 s, preset read back. Re-attach while off: `off` after 3 s; `on` then held 1024x576.                                                                                                                                           | Passed. Re-attach while holding: `holding` in 6 s, preset read back. `simulate-wake`: `holding` in 7 s, preset read back. Re-attach while off: `off`; `on` then held 1024x576.                                                                |
| 7. Second holder                                     | Passed. `hold-camera.sh` on both launch paths: `another holder is running (pid N)`, exit 6, no preset. The toggle, before its change, reported a hold and exited 0; after it, `Camera hold did not start: …` and exit 1.                                                                                                                                                        | Passed. `hold-camera.sh`: exit 6. The toggle: `Camera hold did not start: camhold: another holder is running (pid N)`, exit 1. The agent's holder kept its PID.                                                                               |
| 8. Injected error                                    | Passed: one `internal error: Error: injected by CAMHOLD_TEST_THROW_AFTER` line; holder and launcher exit 5.                                                                                                                                                                                                                                                                     | Not run.                                                                                                                                                                                                                                      |
| 9. `kill -TERM` of the holder                        | Passed: the launcher exited 0.                                                                                                                                                                                                                                                                                                                                                  | Passed. Job last exit code 0; not relaunched 70 s later.                                                                                                                                                                                      |
| 10. Other implementations                            | `script`: preset applied 5 s after launch, after the readiness wait; 424 MB resident; stopping the launcher removed the temp file. `binary`: killed with 137 on both launch paths, with no preset run; no build was triggered.                                                                                                                                                  | Not run.                                                                                                                                                                                                                                      |
| 11. Edited log word                                  | Passed: `hold off; camera EDITED` appeared, no kill; the file was restored byte for byte.                                                                                                                                                                                                                                                                                       | Passed, through `restart-hold-camera.sh`: the edited line appeared under the agent, no kill; restored and restarted.                                                                                                                          |
| 12. Restart pattern                                  | With `less` open on `camhold.jxa` twice, by relative and absolute path, the pattern matched only the holder; the old substring pattern also matched `less` and its wrappers. It also matched the real `swift-frontend` command line.                                                                                                                                            | Passed. `restart-hold-camera.sh` reported the restart, exit 0, twice; with `less` open the pattern matched only the agent's holder.                                                                                                           |
| 13. Soak, one hour, churn                            | Run holding with `CAMHOLD_TEST_CHURN=1`, 13:40 to 14:40, sampled every 5 minutes. Resident 149 MB at the start and 106 MB at the end; the highest was 160 MB at 14:30. No growth, but read literally the end is 43 MB below the start, not within 10 MB of it. CPU averaged 8.4% of one core with the churn timer running. Afterwards `preset`, `off`, `on`, and `quit` worked. | Not applicable.                                                                                                                                                                                                                               |

**Cutover.** After the terminal steps, the prototype's agent was already
booted out and no holder was running. `com.dweibel.hold-camera` was
bootstrapped from its unchanged plist after the soak; its log showed
`Logitech Webcam C925e found; hold is off` with no access request, so an
existing grant covered it. The agent checks above followed. The hold was on
when the work started, under the prototype, and was left on under the real
agent. `~/camhold-gate-j/` is kept.

Steps 5 and 8 were not repeated under the agent: they need the test
switches in the holder's environment, and the plist stays unchanged.

Not run: a real sleep and wake, real steals from Photo Booth or Teams, the
menu bar item in any state, and a look at the picture. Those need the owner
at the machine. The subject System Settings lists for camera access is still
not recorded.

## Verification

There is no automated test suite for the hold; `npm test` is lint only and sees
neither Swift nor `.jxa`. Path J's drift core has unit tests, run by hand.
Everything else is manual against the real C925e, as the gates describe: run
the gate, then the shipped holder through `hold-camera.sh`, confirm the menu bar
states, trigger a real steal and watch the format come back, confirm the
LaunchAgent starts it at login with the hold off, switch the hold on and off
with `camhold-ctl.sh` and check `status` against the menu, put the machine through one
sleep and wake, and confirm no exit 137 after an edit. Claim nothing as passing
that was not run and seen.
