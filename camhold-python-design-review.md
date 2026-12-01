# Initial Review: Design: porting camhold from Swift to Python

**Document under review:** `camhold-python-design.md` (this repo's root)
**Spec version:** initial draft (status "draft for approval", dated 2026-11-30; no Change History section)
**Prior review:** none on disk. Spec L155 cites an earlier reviewer ("per the reviewer"), but no review file exists, so there is no prior-review audit.
**Reviewer personas:** Principal Architect + Principal Developer
**Date:** 2026-12-01
**Status:** Initial review

## Context

This is a first-pass stress test of the plan to replace `camhold.swift` with a pure-Python holder on Apple's `/usr/bin/python3`, bridged through vendored rubicon-objc. The plan's only goal is to never introduce a new content hash. The DDD and SOLID companion reviews were deliberately skipped because this is a 538-line system utility, not a domain model. The review concentrates on the ctypes/Objective-C boundary, on whether the gate retires the hard risks before real work starts, on drift in the scripts and LaunchAgent, on fidelity to `camhold.swift`, and on whether the objective itself holds.

Claims about the platform were checked on this machine or against rubicon-objc's published source rather than taken from memory. Each one is marked **Verified** where it appears.

## Overall verdict

**Approve with must-fix.** The strategy is sound. A gate-first plan with an all-or-nothing anti-goal is the right shape for a hash-avoidance port. However, the gate does not test the one event the port exists to survive: a changed source file. The plan also misdescribes where the interpreter's hashes live, pins a rubicon-objc release with known defects on the exact path the holder uses, and leaves the headless fallback incompatible with the unchanged LaunchAgent. All of these can be fixed in the spec before the spike is written.

---

## Principal Architect review

### Strengths

1. **A narrow objective with a falsifiable anti-goal.** The spec states one goal (L15–20). It then says the port is abandoned if any required piece needs a compiled artifact (L69–73). That gives an unambiguous stop condition, which a speculative port rarely has.
2. **The gate comes first, and every failure has a named outcome.** Each gate step either passes or names what happens next: ship headless, or stay on Swift (L151–158). The owner's settled decisions are recorded with dates (L134–149), so implementation cannot quietly re-open them.
3. **PyObjC is correctly ruled out, and the vendoring scope is correctly reasoned.** PyObjC's per-framework `.so` files are exactly the failure being removed (L124–127). Vendoring only `rubicon/objc/*.py` avoids the repo's lint, which checks `"**/*.json"` and `"**/*.md"` repo-wide (`package.json:33`). `.py` files are matched by no lint glob, so the vendored code is invisible to `npm test` and the husky hooks.
4. **The behavior that matters is named.** The spec explicitly calls out the preset asymmetry (`startInitial` versus `turnOn`), the generation counter, and the load-bearing 2.0 s format settle (L234–242). Those are the parts a casual port would flatten.

### Weaknesses and gaps

**B1 (MUST-FIX): The gate never exercises the event the port exists to survive.**
The Swift problem was never "the first run is killed." It was that a _changed_ artifact gets a new hash and is blocked until someone approves it (L15–20; HOLD-CAMERA.md L248–250). In Python, the equivalent event is editing `camhold.py`, or replacing the vendored rubicon files. Gate step 2 (L164–168) proves only that one run of one spike reaches steady state. The spec asserts that ThreatLocker does not treat `.py` files as controlled content (L22–33), but neither the spec nor HOLD-CAMERA.md establishes it. The spec also never considers ThreatLocker _Ringfencing_, a policy that can limit what an allowed application such as `python3` may access. If either mechanism applies, the port delivers the same failure with more steps.
_Resolution:_ Add a gate step that does the following:

- Changes the spike's content and re-runs it, both from a terminal and under the LaunchAgent.
- Replaces one vendored `.py` file with a byte-different copy and re-runs.
- Confirms there is no exit 137, no `EPERM`, and no silent loss of camera access.

Separately, find out from the ThreatLocker policy, not from inference, whether scripts run by `python3` are hashed or ringfenced (see Question 1).

**B2 (MUST-FIX): The interpreter's hashes are Apple's to change, and `_ctypes` is not "inside" the interpreter.**
Spec L25–27 says `_ctypes` "ships _inside_ that interpreter, covered by its approval." **Verified** on this machine, the facts are otherwise:

- `/usr/bin/python3` is an `xcode-select` shim. `xcode-select -p` is `/Library/Developer/CommandLineTools`, so the interpreter resolves to `…/CommandLineTools/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python` (bundle id `com.apple.python3`).
- `_ctypes` is a separate file at `…/lib-dynload/_ctypes.cpython-39-darwin.so` with its own signature.
- The full port also loads other separate `lib-dynload` modules: `subprocess`, which `runPreset` needs, pulls in `_posixsubprocess.cpython-39-darwin.so` and `select.cpython-39-darwin.so`.
- The whole tree was replaced on 2026-11-02. The `Python` binary is dated 2026-10-19, and `CLTools_Executables` is at 27.2.

This tree changes with every Command Line Tools update, and it changes again if `xcode-select` is ever pointed at an Xcode.app. Whether ThreatLocker approves it by certificate or by hash decides whether the objective is achievable. If approval is by hash, the port swaps "my rebuild is blocked" for "Apple's update is blocked". That is strictly worse than the Swift holder: once approved, the Swift binary is untouched by CLT updates.
_Resolution:_

- Correct L25–33 to name the real interpreter path and each `lib-dynload` module the port will import.
- Make gate step 2 import the port's full stdlib set and spawn one real subprocess, not just `dlopen` the frameworks.
- Restate the goal as "no hash _this repo_ introduces". The CLT-update exposure belongs under Constraints, with the answer to Question 1.

**B3 (MUST-FIX): The headless fallback is incompatible with the unchanged LaunchAgent, restart script, and toggle.**
The headless decision (L136–143) says scripts alone drive a headless holder. But the spec keeps the plist unchanged (L279–281). The plist sets `CAMHOLD_START_OFF=1` (plist L35–36), which passes `--start-off`, whose only meaning is "switch it on from the menu bar item" (`camhold.swift:48–50, 513–514`). Followed literally, headless therefore produces the following:

- The login agent starts a holder that holds nothing and can never be switched on.
- `restart-hold-camera.sh` restarts into the same useless state, and still tells the user to "switch the hold on from the menu bar" (L43).
- Turning the hold on with `toggle-hold-camera.sh` starts a _second_ process. `restart-hold-camera.sh` stops only the toggle's instance (L28–31), so it cannot reconcile the two.
- User-facing strings in `hold-camera.sh` L74 and L76 point at a menu that does not exist.

_Resolution:_ Define the headless contract in the spec before the gate can choose it. The options are in Question 2. At minimum, a headless build must make `--start-off` an error (exit 1), say what happens to the LaunchAgent and to `restart-hold-camera.sh`, and list the message strings that change.

**B4 (SHOULD-FIX): The TCC subject and the moment access is requested are both misstated, and a denial becomes a login respawn loop.**

- **Subject.** L84–89 say the camera grant "moves to `/usr/bin/python3`". macOS asks the _responsible_ process, and this repo's own notes show it: Terminal is prompted (HOLD-CAMERA.md L78), and so is Shortcuts (L104). Neither prompt names `camhold`. The process is `Python.app` (`com.apple.python3`, **verified** with `ps`), not the `/usr/bin` shim. So the manual-grant fallback must name the app that is actually asking. In the launchd case that might be `/bin/bash`, because the job's program is `/bin/bash` (plist L12). The broadened exposure ("any script run through it inherits that access") applies only in the launch contexts where Python is the responsible process.
- **Timing.** Gate step 7 checks the grant "when the hold is switched on" (L195–199). `camhold.swift` requests access at launch, unconditionally, before the `--start-off` branch (L89–93 versus L513). A faithful port therefore asks at login. On denial it exits 3, `hold-camera.sh` exits non-zero, and `KeepAlive`/`SuccessfulExit=false` relaunches it every 60 s (plist L22–31) for the whole session.

_Resolution:_

- Correct the Constraints text.
- Make step 7 test at agent start, with the hold off, and record which app TCC lists.
- Decide what a denial under `--start-off` should do (Question 6).
- One possible upside to confirm: a grant to an Apple-signed bundle may survive CLT updates in a way the ad-hoc-signed `swiftc` output never did (HOLD-CAMERA.md L250).

**B5 (SHOULD-FIX): Falling back to Swift requires editing a file, and removing the build guard leaves the fallback unusable.**
The spec deletes the `swiftc` guard and the `-nt` check (L271–273). It then documents switching back to Swift as a manual edit of `hold-camera.sh` (L291–297). The gitignored `camhold` binary is still on disk (**verified**). Anyone who "switches back" by running it directly gets the stale-binary bite (CLAUDE.md L22; HOLD-CAMERA.md L248) with no guard to catch it.
_Resolution:_ Add a selector to `hold-camera.sh`, such as `CAMHOLD_IMPL=swift`. The Swift branch keeps the existing build guard, and the Python branch is the default. Then falling back means setting a variable, not making an untested edit to a tracked script. B6's patterns should match either implementation.

**B6 (SHOULD-FIX): The `pgrep` and `pkill` patterns match more than the holder.**
**Verified:** `/usr/bin/python3 <abs>/camhold.py --size …` runs as `…/Python.app/Contents/MacOS/Python <abs>/camhold.py --size …`, under the same PID that `$!` returned. So the substring check in `restart-hold-camera.sh` L42 (`<dir>/camhold`) does match the holder, provided `hold-camera.sh` passes an absolute path. The spec's `"<dir>/camhold.py"` (L273) should say `${SCRIPT_BASE_ABSOLUTE}`. The same pattern, and HOLD-CAMERA.md's `pkill -TERM -f uvcc/camhold` (L168), also match any process whose argv names these files:

- `camhold.swift`
- `camhold-python-design.md`
- this review
- a `camhold-spike.py`

An editor or `less` session on any of them gives `restart-hold-camera.sh` a false "restarted", and `pkill` kills the editor. This risk existed before the port, but the port adds three more `camhold*` files to the directory.
_Resolution:_ Anchor the pattern to the program, for example `pgrep -f "/MacOS/Python ${dir}/camhold\.py( |$)"` (plus the Swift form if B5 is adopted). Alternatively, have `camhold.py` write its own PID file. Keep the throwaway spike outside the repo.

**B7 (SHOULD-FIX): CLAUDE.md is missing from the documentation updates.**
The update list (L282–289) covers only HOLD-CAMERA.md. CLAUDE.md L11 lists the hold files, L18 says to build with `swiftc -O`, and L22 documents the `-nt` guard. All three would be wrong after the port. CLAUDE.md is what an agent reads first.
_Resolution:_ Add CLAUDE.md to the list: the new file set, how to run it (no build step), and the fallback selector.

**B8 (NICE-TO-HAVE): The Verification section covers neither sleep/wake nor long uptime.**
`restart-hold-camera.sh` exists because the holder stops working after sleep (L3–5). The Python holder might fail differently on wake, for example with a crash instead of a stall, and the plan's Verification section (L307–315) never checks.
_Resolution:_ Add one sleep/wake cycle to verification and record the behavior in HOLD-CAMERA.md.

### Architect-level recommendations

1. Add B1's edited-source gate step, and resolve Question 1 before writing the spike. If the answer is "hash-based", stop there.
2. Rewrite L22–33 with the real interpreter path and module set. Widen gate step 2 to cover them (B2).
3. Write the headless contract (B3) so that the gate's step-5 failure branch leads somewhere that works.
4. Fix the TCC subject and timing, and make the denial behavior a decision (B4).
5. Turn the Swift fallback into a selector, and tighten the process-matching patterns (B5, B6).
6. Add CLAUDE.md to the documentation updates (B7).

---

## Principal Developer review

### Strengths

1. **Process plumbing survives the swap.** **Verified:** the `xcode-select` shim and the framework launcher `exec` in place. So `HOLD_PID=$!`, the `cleanup` trap's `kill -TERM`, and `wait` in `hold-camera.sh` (L60–67) keep working unchanged.
2. **Step 6 names the right hazard.** It sees that Python signal handlers may never run under the Cocoa run loop, and it names the right exits: default-terminate, or a C-level handler (L189–194).
3. **Blocks passed to `dispatch_async` are kept alive correctly.** rubicon's `Block` registers itself in a class-level keep-alive table on `Block_copy` and removes itself on dispose (`rubicon/objc/api.py:2214–2226`, 0.4.3). A block handed to `dispatch_async` therefore will not have its thunk freed before it runs.
4. **Log lines land promptly.** Python 3.9 line-buffers `sys.stderr` even when it is redirected, so log lines reach `~/Library/Logs/hold-camera.log` as they are written.
5. **The spec flags its own riskiest logic.** It names the backoff and `waitedBeforeWrite` sequencing as the place an off-by-one will hide (L229–233).

### Weaknesses and concerns

**B9 (MUST-FIX): The spec contradicts itself on signals, and Quit as naturally written does nothing.**

- **Signals.** "Main wiring" says to "install SIGINT/SIGTERM handlers" (L250–252), which is the one thing step 6 warns against. A `signal.signal` handler runs only when the main thread executes bytecode, and under `NSApplication.run()` the main thread sits in C until some Python callback happens. Python leaves SIGTERM at default-terminate, so installing a handler is exactly what would break `kill -TERM`. Note that under `hold-camera.sh`, the holder is an async child of a non-interactive bash, and such children inherit SIGINT as ignored. Ctrl-C therefore reaches the holder only as the trap's TERM. TERM is the signal that has to work.
- **Quit.** The Swift Quit calls `exit(0)` (`camhold.swift:495–498`). The natural Python version is `sys.exit(0)`, which raises `SystemExit` inside an `objc_method`. rubicon's `objc_method.__call__` catches nothing (`api.py:330–343`), so the exception reaches ctypes, which prints it ("on calling ctypes callback function", **verified** in the `_ctypes` module's strings) and discards it. Quit would then do nothing. Quit also has to exit with status **0**, or `KeepAlive` relaunches it within 60 s (HOLD-CAMERA.md L56).

_Resolution:_

- Strike the handler line at L250–252, or replace it with "SIGTERM and SIGINT stay at `SIG_DFL`".
- If the `stopping` log line matters, an alternative is rubicon's `CFEventLoop` (`eventloop.py:333`, a `SelectorEventLoop` subclass whose wakeups go through the CFRunLoop) with `CocoaLifecycle` (`eventloop.py:725`) and `loop.add_signal_handler`.
- Implement Quit with `os._exit(0)` or `NSApp.terminate_`.
- Add to gate step 6: Quit from the menu leaves exit status 0 and launchd does not relaunch.

**B10 (MUST-FIX): Exceptions in the frame delegate are swallowed 30 times a second.**
This is the same mechanism as B9. Suppose the ported drift logic raises: a typo, a `None` from a missing pixel buffer, an attribute rename across rubicon versions. Then every frame prints a traceback to the launchd log, which has no rotation, and the process stays alive with the camera light on, correcting nothing. That is anti-goal 2 (L74–77) exactly, and launchd cannot help, because nothing exits.
_Resolution:_ Wrap the delegate body, and every other `objc_method` body, in an explicit handler, and choose a policy (Question 4). Fail-fast with `os._exit(<non-zero>)` turns a logic bug into a launchd restart. Log-once-and-continue keeps the menu alive. Either way the spec should state it, because the default behavior is the worst of the three outcomes.

**B11 (MUST-FIX): Pinning rubicon-objc 0.4.3 picks up known defects and the riskier memory model.**
**Verified** against PyPI metadata and the 0.5.2 release notes:

- **A known bug on the holder's hot path.** 0.4.4 fixed "the `ObjCInstance` cache … returns a stale wrapper … if a memory address is reused" (#249). The cache is keyed by raw address (`api.py:756, 821`). The per-frame delegate path wraps objects at addresses the system recycles constantly.
- **No retain on wrap.** 0.4.x retains nothing it wraps: "It is the user's responsibility to `retain` and `release`" (`api.py:804–807`). Only `alloc`/`new`/`copy` results are owned. Cocoa's contract for `statusItemWithLength:` is that the caller must keep the returned item, so in 0.4.3 holding the Python wrapper does **not** keep the `NSStatusItem` alive. Once the autorelease pool drains, inside `applicationDidFinishLaunching` where Swift creates it, the item disappears or the wrapper dangles. 0.5.0 changed this to retain-on-wrap (#256).
- **Version support.** 0.5.2 is the last release that supports 3.9: 0.5.3–0.5.6 require ≥3.10, and 0.5.7 requires ≥3.11. 0.4.3's `ctypes_patch.py` depends on CPython's internal struct layout (L18–28).

_Resolution:_ Pin **0.5.2**, and re-run the same pure-Python inspection on its sdist (the wheel is `py3-none-any`). Decide this before the spike, because the spike's retain/release idioms differ between the two memory models (Question 3). If you stay on 0.4.x, use 0.4.9, and B12's inventory then becomes explicit `retain` calls.

**B12 (MUST-FIX): Retention stops at the delegate, and "long enough" has no number.**
Gate step 4 retains only the delegate (L176–178). Under any rubicon version, these must also stay alive for the life of the process:

- The `NSApplication` delegate and every `NSMenuItem` target. Cocoa holds both weakly (`camhold.swift:419–433, 537` relies on the globals `controller` and `hold` to keep them).
- The `NSStatusItem` (B11).
- The session, input, output, and dispatch queue.

Python subclass instances created with `alloc().init()` are released when their wrapper is collected (rubicon `memory-management.rst`). A missing module-level reference therefore looks fine until a garbage-collection pass, and then crashes at a random later time. Step 4's "run long enough" (L182–183) and step 5's single title flip are not enough to catch that. The process is resident from login for days, and while holding it takes roughly 108,000 callbacks per hour.
_Resolution:_ Put an explicit "objects pinned for process lifetime" list in the spec, and add soak criteria to the gate:

- At least 1 hour holding, with `gc.collect()` forced every few seconds from a timer.
- The menu opened and every item clicked after a forced collection.
- Hundreds of background-to-main title flips.
- RSS and CPU% sampled at the start and end, with a pass threshold (for example, RSS growth below a few MB per hour).

**B13 (SHOULD-FIX): The main-thread hop is "either/or" in the gate and unspecified in the port.**
Step 5 allows "a `dispatch_async` block to the main queue, or `performSelectorOnMainThread:`" (L185–188), and the port section never chooses. These are different mechanisms with different failure modes. **Verified** in the SDK's `dispatch/queue.h` L628–630: `dispatch_get_main_queue()` is a `static inline` that returns `&_dispatch_main_q`. No such function is exported, so ctypes must pass the _address_ of the `_dispatch_main_q` symbol. Passing its contents instead is a wrong pointer that crashes later, far from the cause. Each `dispatch_async` also allocates a Block and a CFUNCTYPE thunk. `performSelectorOnMainThread_withObject_waitUntilDone_` on the pinned controller allocates neither.
_Resolution:_ Choose one mechanism in the spec, preferably `performSelectorOnMainThread` on the long-lived controller, or the `CFEventLoop.call_soon_threadsafe` route from B9. Gate exactly that mechanism. Also state whether `turnOn`/`turnOff`'s background work runs on a GCD global queue (through a Block) or on a Python `threading.Thread`. The thread is simpler and only needs the lock the `Generation` port already has.

**B14 (SHOULD-FIX): Gate step 4's pass criterion is "ballpark", and the backoff path is never exercised.**
"In the same ballpark as … ~400 ms" (L180–181) would pass a holder that added 100 ms of Python latency, because nearly all of that 400 ms is write and camera time. Any overhead from the port lands in the `wait` term, the only part the holder controls (HOLD-CAMERA.md L192–196: 26–58 ms). The backoff path (`retry` doubling to `maxRetry`) runs only when a client keeps re-taking the format, and the spike never triggers that.
_Resolution:_ Make the criterion the log's three-way split. Over at least 5 steals, `wait` must stay within a stated bound (for example ≤ 80 ms), with `write` and `camera` unchanged. Cover the backoff path with B15's tests rather than with hardware.

**B15 (SHOULD-FIX): The drift state machine is the riskiest port and the only part that can be tested without hardware, but the plan tests none of it.**
The spec acknowledges the off-by-one risk (L229–233) but verifies only manually (L309–315). The logic in `camhold.swift:157–215` is a pure function of `(w, h, now)` plus state.
_Resolution:_

- Put the drift logic in a plain Python class with no Objective-C imports and an injected clock. The delegate becomes a thin adapter.
- Add a root-level `camhold_test.py` that runs with `/usr/bin/python3 -I -m unittest` (stdlib only, no new hash, not wired into `npm test`). Its table-driven cases: the first correction waits `settle`; later ones wait `backoff`, doubling to a 2.0 s cap; `waitedBeforeWrite` is set once; the three-part log line; the full reset in `forgetDrift`.
- Use `time.monotonic()` rather than wall-clock time. Swift's `Date()` can step under NTP. State the deviation rather than porting it literally.

**B16 (SHOULD-FIX): The `NSError**` and `BOOL` out-parameter calls become crashes rather than logged errors.**
In Swift, `try device.lockForConfiguration()` (`camhold.swift:205, 351`) and `try AVCaptureDeviceInput(device:)` (L504) surface as thrown errors. Through a bridge they are `lockForConfiguration:` and `deviceInputWithDevice:error:` with a `BOOL` or `nil` return and an `NSError**` out-parameter. Two errors are easy to make:

- Ignoring the `BOOL` and setting `activeFormat` without the lock. That raises an Objective-C exception, which aborts the process rather than reaching the `could not re-assert format` log line.
- Passing a `nil` input to `addInput:`, which also raises.

_Resolution:_ Have the spec require checking every `BOOL`/`nil` return and passing a real `NSError**` (`byref` an `objc_id`), with the error logged. Add one forced-failure case to the spike, such as locking while another app holds the configuration, if that can be arranged.

**B17 (SHOULD-FIX): The exit codes and CLI behavior don't match `camhold.swift`.**
L221–222 promise "the same four non-zero exit codes for not-found / denied / no-such-format". That lists three causes. The four codes are 1 (usage or a bad interval, L56–62 and L76–77), 2 (no camera, L86), 3 (denied, L93), and 4 (no format, L100). `argparse`, which L217–218 allow, exits **2** on a usage error, which collides with "no camera". It also accepts abbreviations (`--sett`) and `--flag=value`, and it adds `-h`. Python's `float()` accepts `nan` and `inf`, which `parseInterval` rejects (L57). The Swift code silently keeps the default on a malformed `--size` (L69–70).
_Resolution:_ Fix the count and list all four codes. Either use a hand loop, or subclass `ArgumentParser.error` to exit 1 with the existing usage string and set `allow_abbrev=False`. Require `math.isfinite`. Decide whether to keep the silent `--size` fallback.

**B18 (NICE-TO-HAVE): The list of C calls misses the struct-by-value case.**
L28–31 and L227–228 list `CMSampleBufferGetImageBuffer` and `CVPixelBufferGetWidth`/`Height`. Format selection also needs `CMVideoFormatDescriptionGetDimensions` (`camhold.swift:96`), which returns a struct by value (`CMVideoDimensions`). That is a different ctypes case. Also worth naming: ctypes' default `restype` is `c_int`, which silently truncates a returned pointer, and the width and height functions return `size_t`.
_Resolution:_ Name all three calls and their `restype`/`argtypes` in gate step 3.

**B19 (NICE-TO-HAVE): The interpreter is not isolated.**
`/usr/bin/python3` honors `PYTHONPATH`, user site-packages (`~/Library/Python/3.9/…`), and the script directory. A user-installed rubicon or PyObjC could shadow the vendored copy, which silently undoes B11's pin, or would load a compiled module.
_Resolution:_ Run it as `/usr/bin/python3 -I`. Insert the vendor directory at `sys.path[0]` rather than appending it. Keep 0.4.3's `rubicon/__init__.py` out of the vendored tree, as the spec already does (L256–258): it calls `pkg_resources`, and an implicit namespace package works without it.

**B20 (NICE-TO-HAVE): The log lines are a user-facing contract, not "where practical".**
HOLD-CAMERA.md tells readers to diagnose by matching exact lines: `re-asserted` with no `back to` following (L213, L252), and the three-way split (L185–190).
_Resolution:_ List those lines in the spec as byte-identical requirements. Leave the "where practical" latitude (L52, L303) for the rest.

### Developer-level recommendations

1. Re-pin to rubicon-objc 0.5.2 and re-verify that it is pure Python (B11).
2. Fix the signal and Quit contradiction, and add an exception policy for every `objc_method` (B9, B10).
3. Write the pinned-object inventory and the soak criteria into the gate (B12).
4. Choose one main-thread hop mechanism and gate it (B13).
5. Make step 4's criterion numeric, and factor out the drift core with stdlib unit tests (B14, B15).
6. Specify `NSError**` handling, the exit codes, the `-I` invocation, the C-call signatures, and the exact log lines (B16–B20).

---

## Prioritized action list

### Must-fix before implementation starts

- **B1**: Gate an _edited_ `.py` file and a re-vendored file under both launch paths, and establish whether ThreatLocker hashes or ringfences scripts run by `python3`.
- **B2**: Correct the interpreter and `_ctypes` claims; the real tree is CLT, updated by Apple. Widen gate step 2 to every `lib-dynload` module the port imports, including a real subprocess.
- **B3**: Define the headless contract: what happens to `--start-off`, the LaunchAgent, `restart-hold-camera.sh`, the toggle, and the user-facing strings.
- **B9**: Remove "install SIGINT/SIGTERM handlers", implement Quit as an `os._exit(0)` or `terminate_`, and add "Quit exits 0 with no relaunch" to step 6.
- **B10**: State a policy for exceptions inside Objective-C callbacks. Today they are swallowed on every frame.
- **B11**: Re-pin rubicon-objc to 0.5.2, which retains on wrap, has the stale-cache fix, and is the last release that supports 3.9.
- **B12**: Pin every weakly held object for process lifetime, and add soak, forced-GC, RSS, and CPU criteria to the gate.

### Should-fix in next version

- **B4**: Correct the TCC subject (the responsible process, `com.apple.python3` or bash), test at agent start, and decide the denial behavior.
- **B5**: Make the Swift fallback an environment selector that keeps its build guard.
- **B6**: Anchor the `pgrep`/`pkill` patterns, use an absolute script path, and keep the spike out of the repo.
- **B7**: Add CLAUDE.md to the documentation updates.
- **B13**: Choose and gate one main-thread hop mechanism; the main queue's address comes from the `_dispatch_main_q` symbol.
- **B14**: Use a numeric step-4 criterion based on the `wait` term.
- **B15**: Make the drift core a pure class with stdlib unit tests and a monotonic clock.
- **B16**: Check every `BOOL`/`nil` return and pass `NSError**` so failures log instead of aborting.
- **B17**: Fix the exit-code count, avoid `argparse` exit 2, and reject `nan`/`inf`.

### Nice-to-have / quick wins

- **B8**: Add a sleep/wake cycle to verification.
- **B18**: Name all three C calls with their signatures, including the struct return.
- **B19**: Run with `/usr/bin/python3 -I` and put the vendor directory at `sys.path[0]`.
- **B20**: Make the documented log lines byte-identical requirements.

---

## Questions for the architect

1. **How ThreatLocker treats this interpreter.** It decides B1 and B2, so get the answer from the ThreatLocker portal or IT rather than by inference. Is the CLT `Python.app` and its `lib-dynload` approved (a) by Apple certificate or publisher, which survives CLT updates, or (b) by file hash, in which case every CLT update re-blocks it and the port's objective fails? Separately, (c) does policy hash or ringfence script files run by `python3`?
2. **What headless means for the LaunchAgent (B3).** (a) Headless drops the LaunchAgent. The toggle is the only way to start and stop it, and `restart-hold-camera.sh` restarts the toggle's holder. (b) Keep the agent but start with the hold _on_ (drop `CAMHOLD_START_OFF`), so the camera is held from login. (c) Add a non-menu control channel, such as `SIGUSR1` to toggle the hold, which is new scope.
3. **The rubicon pin (B11).** (a) 0.5.2: retain-on-wrap, the last release supporting 3.9. (b) 0.4.9: the 3.8+ line, with manual `retain` for non-owned objects. (c) Stay on 0.4.3 and accept #249.
4. **An exception inside an Objective-C callback (B10).** (a) Fail fast with a non-zero exit, so launchd restarts the login agent after 60 s and a toggle-started holder just dies. (b) Log once, rate-limit, and keep running with the menu showing an error state.
5. **The Swift fallback switch (B5).** (a) A `CAMHOLD_IMPL=swift` selector in `hold-camera.sh` that keeps the build guard. (b) A documented manual edit, as now.
6. **Camera denied at login under `--start-off` (B4).** (a) Keep Swift's behavior: exit 3, relaunched by launchd every 60 s. (b) Treat the denial as non-fatal while the hold is off, deferring the request until the hold is switched on. That diverges from `camhold.swift:89–93`. (c) Exit 0 so launchd stops retrying, and leave the log line as the signal.

---

## Closing note

The direction is sound, and the gate-first structure is the right control. The must-fixes fall into three groups:

- Make the gate prove the objective against a _changed_ file and the real interpreter tree (B1, B2).
- Close the lifetime and exception holes at the Objective-C boundary that a single spike run cannot reveal (B9–B12).
- Give the headless fallback an integration story (B3).

All of this is spec text plus three or four added gate steps, roughly a half-day revision, and none of it changes the chosen approach unless Question 1 comes back "hash-based".

---

_Design review dated 2026-12-01. The spec was reviewed in full against `camhold.swift`, the four driver scripts, HOLD-CAMERA.md, CLAUDE.md, the LaunchAgent plist, and the rubicon-objc 0.4.3 and 0.5.2 sources; no prior reviews to audit. Dual-persona methodology: Principal Architect + Principal Developer._
