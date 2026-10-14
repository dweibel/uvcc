# Holding the C925e at a zoomable format

`hold-camera.sh` keeps the Logitech C925e streaming at 1024x576 so that the pan and zoom preset in `set-camera-defaults.sh` is honored by Teams. See the comments in both scripts for why this is necessary. This page covers launching it without a terminal: from a Desktop icon, and from a keyboard shortcut.

Both paths call `toggle-hold-camera.sh`, which starts the holder in the background the first time and stops it the next time. It posts a notification either way, and writes the holder's output to `$TMPDIR/hold-camera.log`.

Once it is running, a menu bar item shows whether the format is currently held, releases the camera on demand, and changes the two timings mid-call without dropping it. See [The menu bar item](#the-menu-bar-item).

## What `hold-camera.sh` does

It is the front door to the camera hold: one foreground script that owns the whole arrangement for as long as it runs, so that stopping it puts the camera back exactly as it was.

In order, it:

1. Builds `camhold` from `camhold.swift` if the binary is missing or older than the source, using `swiftc -O`. The binary is gitignored, so a fresh clone compiles on first run.
2. Starts `camhold` in the background, passing the format and the two timing flags described under [Tuning the glitch](#tuning-the-glitch). That process opens the camera and keeps it open, which is what pins the shared stream format low enough for the crop to apply.
3. Installs an `EXIT INT TERM` trap that kills the holder, so Ctrl-C or a `kill` releases the camera rather than orphaning a process that holds it open indefinitely.
4. Waits two seconds for the format to take, then runs `set-camera-defaults.sh` to apply the pan/tilt/zoom preset over USB via `uvcc` itself.
5. Blocks on the holder. The script running _is_ the camera being held; there is no daemon and no state beyond the process.

Three environment variables tune it, all read at startup: `CAMHOLD_SIZE` (default `1024x576`), `CAMHOLD_SETTLE` (`0.02`), and `CAMHOLD_RETRY` (`0.2`). A fourth, `CAMHOLD_START_OFF`, starts the menu bar item without touching the camera — see [Starting it at login](#starting-it-at-login).

The division of labor is worth keeping straight, because the two halves fail differently. `camhold` is Swift and talks to **AVFoundation**: it controls the _stream format_, which is macOS-wide shared state. `set-camera-defaults.sh` shells out to **uvcc** and talks **USB UVC**: it controls _camera registers_ — pan, tilt, zoom. The preset alone does nothing visible, because the camera ignores its own crop at high formats; the hold alone changes nothing, because no preset has been applied. Both are required, in that order.

## One-time preparation

1. Build the holder once so the first launch does not have to compile it:

   ```bash
   cd ~/Workspace/uvcc && ./hold-camera.sh
   ```

   Wait for `Holding the camera at 1024x576`, then press Ctrl-C.

2. Check that the toggle works from a terminal:

   ```bash
   ~/Workspace/uvcc/toggle-hold-camera.sh   # starts, notification "Holding the camera"
   ~/Workspace/uvcc/toggle-hold-camera.sh   # stops, notification "Camera released"
   ```

## Starting it at login

A LaunchAgent puts the menu bar item up at login with the hold **off**, so the camera is untouched until a call needs it. This is the arrangement to prefer over the Desktop icon and the keyboard shortcut below, which remain useful for starting it by hand.

`~/Library/LaunchAgents/com.dweibel.hold-camera.plist` runs `hold-camera.sh` with `CAMHOLD_START_OFF=1`, which passes `--start-off` to `camhold` and skips the preset — there is nothing to apply until the hold is on. Load it with:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.dweibel.hold-camera.plist
```

and remove it with `launchctl bootout gui/$(id -u)/com.dweibel.hold-camera`. Its log is `~/Library/Logs/hold-camera.log`.

Three details in the plist are deliberate:

- **`KeepAlive` only on unsuccessful exit.** Quit from the menu bar exits 0, which launchd treats as deliberate and does not restart; a crash is restarted. Without this, Quit would be undone a second later.
- **`ThrottleInterval` of 60 seconds.** A camera that is absent at login makes `camhold` exit immediately, and this keeps that from becoming a respawn loop.
- **An explicit `PATH`.** launchd does not read `~/.zshrc`, so the agent's environment is minimal. `swiftc`, `realpath` and `osascript` are all in `/usr/bin` or `/bin`, and `set-camera-defaults.sh` sources nvm itself when `node` is missing, so nothing else has to be propagated.

**`~/.zshrc` is the wrong place for this, despite being the obvious one.** zsh reads it for every _interactive_ shell, so a line there would start a holder per terminal tab — several processes contending for one camera — and would never run at all on a login without a terminal.

## Desktop icon

A `.command` file is a shell script that Finder opens in Terminal when double-clicked.

1. Create the file:

   ```bash
   cat > ~/Desktop/Hold\ Camera.command <<'EOS'
   #!/usr/bin/env bash
   exec ~/Workspace/uvcc/toggle-hold-camera.sh
   EOS
   chmod +x ~/Desktop/Hold\ Camera.command
   ```

2. Double-click **Hold Camera** on the Desktop. A Terminal window opens, the notification appears, and the window can be closed. Double-click again to release the camera.

3. The first time, macOS asks whether Terminal may use the camera. Allow it. If the prompt never appears and the log says `camera access denied`, add Terminal under System Settings, Privacy & Security, Camera.

If you already have a Script Editor or Automator applet on the Desktop that runs `hold-camera.sh` directly, point it at `toggle-hold-camera.sh` instead. An applet that runs `hold-camera.sh` has no terminal to press Ctrl-C in, so the only way to release the camera is to kill the process; with the toggle, opening the applet a second time releases it.

To stop Terminal leaving a window behind each time, open Terminal Settings, Profiles, Shell, and set "When the shell exits" to "Close if the shell exited cleanly".

## Keyboard shortcut

Use the Shortcuts app. It can run a shell script and bind it to a global key combination.

1. Open **Shortcuts**, then Shortcuts Settings, Advanced, and turn on **Allow Running Scripts**.

2. Create a new shortcut with File, New Shortcut. Search the action list for **Run Shell Script** and add it.

3. In the action, set Shell to `bash`, set Input to `Nothing`, and replace the script body with:

   ```bash
   ~/Workspace/uvcc/toggle-hold-camera.sh
   ```

4. Name the shortcut **Hold Camera** by clicking the title at the top.

5. Open the details panel with the ⓘ button in the toolbar and click **Add Keyboard Shortcut**. Press the combination to use, for example Control-Option-Command-C. Pick one that Teams does not already use.

6. Optionally enable **Pin in Menu Bar** in the same panel, which gives a menu bar entry as a second way to trigger it.

7. Press the shortcut once. macOS asks whether Shortcuts may use the camera the first time. Allow it. Press it again to release the camera.

The shortcut is global, so it works while Teams is in the foreground. Press it when a call starts and again when it ends.

## The menu bar item

`camhold` runs as an accessory application: no Dock icon, no app switcher entry, one item in the menu bar. It appears a second or two after launch and goes away when the holder stops.

The icon is the state at a glance:

| Icon | State    | Meaning                                                                                                                                                                                             |
| ---- | -------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ●    | Holding  | The camera is held at the chosen format and the crop applies.                                                                                                                                       |
| ○    | Drifted  | Another client has taken the format and `camhold` is taking it back. About four tenths of a second; an ○ that persists means the holder is being overruled (see the last of the maintenance notes). |
| ◐    | Starting | The hold is being switched on: taking the format, then applying the preset. Around three seconds.                                                                                                   |
| ◌    | Off      | The hold is switched off and the camera is released.                                                                                                                                                |

Opening it shows the state in words, with the duration of the last glitch while holding, above these items:

| Item                                 | What it does                                                                                                                                                                                                      |
| ------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Turn hold off** / **Turn hold on** | Switches the hold without quitting. See below.                                                                                                                                                                    |
| **Re-apply camera preset**           | Runs `set-camera-defaults.sh` again. Useful when the hold survived but the preset did not; see the endpoint-security note below. Disabled while the hold is off, since the preset has no effect at a high format. |
| **Quit and release camera**          | Exits the holder, which releases the camera and ends `hold-camera.sh` through its `EXIT` trap.                                                                                                                    |

There is deliberately nothing here for adjusting the timings. An earlier version had steppers for them; measurement showed they move about an eighth of the glitch, so they were removed in favor of one measured default. [Tuning the glitch](#tuning-the-glitch) has the figures.

### Turning the hold off and on

**Off genuinely releases the camera.** The capture session stops, so the camera light goes out and other clients have the device to themselves — `camhold` is not holding a format, not watching frames, and not correcting anything. The application stays in the menu bar, which is the difference between this and Quit.

**On repeats the whole launch sequence**, because that is the only thing that reliably leaves the camera in the right state: start the session, half a second to settle, take the format, two seconds for it to take, then `set-camera-defaults.sh`. It takes about three seconds, during which the icon shows ◐. The preset is re-applied every time rather than conditionally — the pan/tilt/zoom registers do survive a high-format episode on their own, but nothing stops another application from writing its own values while the hold is off, and re-applying is cheap next to being wide on a call.

Switching off during those three seconds cancels the start rather than racing it: the sequence in flight notices it has been superseded and abandons itself instead of re-taking the format after the release.

**`pgrep` no longer answers "is the camera held".** With the hold off, `camhold` and `hold-camera.sh` are both still running — the application is resident by design. So `pgrep -fl camhold` now means "is the holder app running", and the menu bar icon is the only thing that says whether the camera is actually held. `toggle-hold-camera.sh` is unchanged and still starts and stops the whole application; it does not know about the hold switch.

## Checking state

The holder application is running when this prints a process:

```bash
pgrep -fl camhold
```

That says the application is running, not that the camera is held — the hold can be switched off from the menu while the process stays resident. The menu bar icon is the authority on whether the camera is currently held.

The log of the current or last run:

```bash
cat "$TMPDIR/hold-camera.log"
```

If the toggle ever loses track of the holder, for example after the machine sleeps, stop it by hand:

```bash
pkill -TERM -f uvcc/camhold
```

## Changing the format

The holder defaults to 1024x576, the largest format at which the camera applies the 2x preset. To use a different one, set `CAMHOLD_SIZE` before launching, for example `CAMHOLD_SIZE=640x360`. Both the Desktop file and the Shortcut can carry it on the same line as the command:

```bash
CAMHOLD_SIZE=640x360 ~/Workspace/uvcc/toggle-hold-camera.sh
```

## Tuning the glitch

When Teams takes the shared format up to 1280x720 or 1920x1080, the crop stops applying and the picture pans out to the full wide view until the holder takes the format back. That round trip is visible to everyone in the call.

**It lasts about 400 ms, and roughly seven eighths of that is not ours to change.** The log breaks each glitch into the three parts it is actually made of:

```text
camhold: stream format changed to 1920x1080
camhold: re-asserted 1024x576 (write 196 ms)
camhold: stream format changed to 1024x576
camhold: back to 1024x576 after 398 ms (wait 54 + write 196 + camera 148)
```

| Part     | Typical    | Ours?                     | What it is                                                                    |
| -------- | ---------- | ------------------------- | ----------------------------------------------------------------------------- |
| `wait`   | 26-58 ms   | yes, via `CAMHOLD_SETTLE` | Confirming the drift is real before correcting.                               |
| `write`  | 192-202 ms | no                        | Inside `device.activeFormat = format`. Fixed cost of the call on this camera. |
| `camera` | 146-150 ms | no                        | From that write returning to the first correctly sized frame.                 |

Those figures are from thirteen measured glitches against a real 1080p takeover on 2026-10-14. `write` and `camera` were within 10 ms of each other every time, and an uncontended write at startup cost 192 ms against 196 ms under contention — so the ~195 ms is intrinsic to the call, not a fight with the other client over the configuration lock.

The practical consequence: **`CAMHOLD_SETTLE` controls about an eighth of the glitch, and `CAMHOLD_RETRY` normally controls none of it.** The defaults below are already at the useful floor, and the `0.05` to `0.02` change that produced the current default bought about 30 ms of a 400 ms glitch. An earlier version of the menu bar item offered steppers for both; they were removed once this was measured, because they invited turning knobs that are not connected to the outcome.

| Variable         | Default | What it does                                                                                                                                                     |
| ---------------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CAMHOLD_SETTLE` | `0.02`  | How long an off-size stream is tolerated before the format is taken back. About one frame at 30 fps. Lower starts chasing single anomalous buffers for a few ms. |
| `CAMHOLD_RETRY`  | `0.2`   | Spacing before a **second** attempt, doubling up to two seconds. In normal operation the first correction sticks and this never applies.                         |

Raising `CAMHOLD_SETTLE` makes the holder calmer and the pan-out longer, which is the one adjustment still worth making by hand:

```bash
CAMHOLD_SETTLE=0.1 ~/Workspace/uvcc/toggle-hold-camera.sh
```

The backoff matters when another client refuses to give up the format. Without it the two would fight frame by frame and the picture would strobe; with it the attempts space out and the picture settles on the wrong size instead, which is worth knowing if it ever looks like the holder has stopped working. `camhold: re-asserted 1024x576` in the log each time, with no `back to 1024x576` line following, is that case.

Shortening the glitch meaningfully from here means not paying the ~345 ms at all — keeping the format from being taken rather than racing to take it back. That is a different design and has not been attempted.

## Maintenance notes

### The pan-out glitch, and why the fix is shaped this way

**The problem.** Teams does not accept the held format quietly. Partway into a call it sets the shared format up to 1280x720, where the C925e stops applying its crop, and the picture jumps from the 2x preset to the full wide view until `camhold` takes the format back. Everyone in the call sees it. Before 2026-10-02 that round trip lasted nearly a second.

**Where the time went.** Detection was never the problem. The watcher inspects every decoded frame, so it sees the wrong size on the next buffer — about 33 ms at 30 fps. The delay was a single deliberate constant in `camhold.swift`:

```swift
if now.timeIntervalSince(driftSince!) >= 1.0 {
```

One second of _tolerated_ drift before writing the format back. The glitch was not the camera being slow; it was the holder waiting.

**Why it could not simply be lowered.** That constant was doing two unrelated jobs at once. It set how fast the holder reacts, and it also rate-limited how often `activeFormat` could be written. The second job matters: without a floor, a client that re-takes the format every time it is taken away turns into a frame-by-frame fight, and the picture strobes between two sizes — worse than the glitch being fixed. Typing `0.2` over the `1.0` would have shortened the glitch and removed the strobe protection in the same edit.

**The solution** was to split the two jobs into separate flags, so each can be set to what it is actually for:

| Flag       | Env              | Default | Job                                                                                            |
| ---------- | ---------------- | ------- | ---------------------------------------------------------------------------------------------- |
| `--settle` | `CAMHOLD_SETTLE` | `0.05`  | How long drift is tolerated before the **first** correction. This alone is the visible glitch. |
| `--retry`  | `CAMHOLD_RETRY`  | `0.2`   | Spacing before a **second and later** attempt, doubling to a 2 s ceiling.                      |

The first correction now fires after about two frames instead of thirty. The backoff applies only when the first correction did not stick, which is exactly the case it was protecting against — and because it doubles, a client that keeps fighting is answered less and less often rather than more. Strobe protection is stronger than it was under the flat 1 s, not weaker.

Expect roughly 50 ms plus the camera's own format-switch time. `camhold` logs the measured duration so this is checkable rather than a matter of impression.

**That estimate turned out to be the small half of the story.** Measuring the parts separately on 2026-10-14 put a real glitch at about 400 ms, not the ~100 ms this note originally implied: the tolerated drift is indeed down to ~50 ms, but the `activeFormat` write costs ~195 ms on its own and the camera takes a further ~150 ms to deliver a correctly sized frame. Splitting the two timings was still the right change — it is what took the tolerated drift from 1000 ms to 50 ms — but it reached the floor of what timing can do, and the remaining 345 ms needs a different approach. [Tuning the glitch](#tuning-the-glitch) has the figures and the method.

### Things that will bite the next person

- **The binary is gitignored, and the rebuild guard compares timestamps rather than content.** `hold-camera.sh` rebuilds when `camhold.swift` is newer than `camhold`, which catches the ordinary edit-then-run case but not an inverted one. If the binary's mtime ends up newer than a source it predates, the guard stays quiet and the stale build runs. That happened after the 2026-10-02 `--settle`/`--retry` change: `camhold` was 97 seconds newer than `camhold.swift` while still carrying the pre-change usage string, so `hold-camera.sh` passed two flags the binary did not know and every launch died on `usage: camhold [--name C925e] [--size 1024x576] [--verbose]`. How the two mtimes came to be inverted was not established — a `git checkout`, a restored file, or a build from a stale editor buffer will each do it. The tell is that the usage line the binary prints is missing a flag the source defines; compare `strings camhold | grep usage` against `camhold.swift` when the hold fails at startup, and rebuild with `swiftc -O -o camhold camhold.swift`. A content hash in place of the `-nt` test would close this, at the cost of a tracked-script change. If you ever bypass the script and run `./camhold` directly, rebuild by hand.
- **Endpoint security can block `node_modules/usb`, and the error never names it.** This machine runs ThreatLocker and CrowdStrike Falcon as endpoint-security extensions. ThreatLocker allowlists by content hash, so `npm install` — which replaces `usb`'s prebuilt `node.napi.node` with a new hash — can leave the preset half of the arrangement dead until the new file is approved. It surfaces as a `dlopen` failure from `set-camera-defaults.sh`, reading `mmap(size=0x8BA00) failed with errno=1`. That `errno=1` is `EPERM`: the kernel refused to map an intact, correctly signed file, which is why the message looks like corruption and is not. Two checks separate a block from a genuinely broken module: another native module in the same tree still loads (`node -e 'require("node_modules/@unrs/resolver-binding-darwin-arm64/resolver.darwin-arm64.node")'`), and re-signing or relocating the `usb` file changes nothing. Ad-hoc re-signing and thinning the universal binary to its arm64 slice both look like fixes in a scratch directory and are not — approval is the fix, after which the original file loads untouched. Note the camera hold itself survives this: `camhold` is Swift and talks to AVFoundation, so the format is still held and only the pan/tilt/zoom preset goes missing. A freshly built `camhold` can be killed on its first runs for the same reason, with exit 137 and no output, until the approval propagates.
- **Rebuilding `camhold` resets its macOS camera permission.** TCC grants access to a specific binary hash, so a fresh build is a new subject and the first run prompts again, or is killed outright if the prompt is suppressed. Expect to re-allow after a rebuild; this is also why a permission failure right after an edit is not evidence that the edit broke something. The same hash change is what ThreatLocker sees, so a rebuilt `camhold` can also die with exit 137 and no output until the new binary is approved — including the build that first added the menu bar item.
- **The 2 s wait before applying the preset is load-bearing.** `set-camera-defaults.sh` must run after the low format is in effect, because pan has no room to move until the crop exists. The same reasoning puts zoom before pan inside that script, with its own 0.5 s gap.
- **`camhold` reacting but never succeeding looks like it has stopped working.** Repeated `re-asserted` lines with no `back to …` line following means another client is winning the format war and the backoff has stretched toward its ceiling. The holder is working; it is being overruled.
- **The saved timings are a third input that nothing warns about.** `~/.camholdrc` is written by the menu and read at startup, so a holder launched with neither variable set may come up at timings chosen weeks ago rather than at `0.05` / `0.2`. The menu's second line always shows what is actually in effect, and deleting the file restores the defaults. This is also why `hold-camera.sh` forwards a timing flag only when the variable is set: defaulting in the shell would make every launch pass a flag, and a flag beats the file, which would leave the menu able to save a value that never came back.
- **No automated test covers any of this.** `npm test` is lint only and does not touch Swift. Verification is a real call with a real camera, watching the log. The menu bar item is no different: there is no way to assert on a status item from a lint run.
