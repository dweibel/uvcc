# Holding the C925e at a zoomable format

`hold-camera.sh` keeps the Logitech C925e streaming at 1024x576 so that the pan and zoom preset in `set-camera-defaults.sh` is honored by Teams. See the comments in both scripts for why this is necessary.

Day to day, nothing is started by hand. A login agent runs `hold-camera.sh` with the hold off, which puts a menu bar item up and leaves the camera alone. Switching the hold on takes the camera at the low format and applies the preset; switching it off releases the camera. The menu bar item, `camhold-ctl.sh`, a Desktop icon, and Control-Option-Command-C all do the switching.

| To                         | Do                                                                                                                                           |
| -------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| Hold the camera for a call | **Turn hold on** in the menu bar item, or `camhold-ctl.sh on`.                                                                               |
| Release it                 | **Turn hold off**, or `camhold-ctl.sh off`.                                                                                                  |
| See whether it is held     | The menu bar icon, or `camhold-ctl.sh status`.                                                                                               |
| Change the framing         | Edit `PAN`, `TILT`, and `ZOOM` in `set-camera-defaults.sh`, then `camhold-ctl.sh preset`. See [Changing the framing](#changing-the-framing). |
| Restart a stuck holder     | `launchctl kickstart -k gui/$(id -u)/com.dweibel.hold-camera`, then switch the hold on again.                                                |
| Read the log               | `~/Library/Logs/hold-camera.log`.                                                                                                            |

The rest of this page covers what each piece does, how to set it up, and the notes for maintaining it.

## What `hold-camera.sh` does

It is the front door to the camera hold: one foreground script that owns the whole arrangement for as long as it runs, so that stopping it puts the camera back exactly as it was.

In order, it:

1. Chooses the holder from `CAMHOLD_IMPL`; see [Which holder runs](#which-holder-runs). Only `CAMHOLD_IMPL=binary` builds anything: it compiles `camhold` from `camhold.swift` with `swiftc -O` if the binary is missing or older than the source. The binary is gitignored, so a fresh clone compiles on its first run in that mode.
2. Starts the holder in the background, passing the format and the two timing flags described under [Tuning the glitch](#tuning-the-glitch). That process opens the camera and keeps it open, which is what pins the shared stream format low enough for the crop to apply.
3. Installs an `EXIT INT TERM` trap that kills the holder, so Ctrl-C or a `kill` releases the camera rather than orphaning a process that holds it open indefinitely.
4. Waits two seconds for the format to take, then runs `set-camera-defaults.sh` to apply the pan/tilt/zoom preset over USB. Under `CAMHOLD_IMPL=script` it first waits, for up to 120 seconds, for the holder's `holding … at` line, because the Swift source is compiled in memory at every launch. If the holder has already exited by then, it applies no preset and exits with the holder's status: that is a second holder refused with exit 6, or a blocked binary killed with 137.
5. Blocks on the holder. The script running _is_ the camera being held; there is no daemon, and no state beyond the process and the state file `camhold.jxa` keeps for `camhold-ctl.sh`. When `camhold.jxa` ends on `SIGTERM`, osascript's status is 143, and the script turns that into 0, as the Swift holder's own handler does, so that a hand-run `pkill` does not read as a crash to the login agent.

Three environment variables tune it, all read at startup: `CAMHOLD_SIZE` (default `1024x576`), `CAMHOLD_SETTLE` (`0.02`), and `CAMHOLD_RETRY` (`0.2`). A fourth, `CAMHOLD_START_OFF`, starts the menu bar item without touching the camera — see [Starting it at login](#starting-it-at-login). A fifth, `CAMHOLD_IMPL`, chooses the holder.

The division of labor is worth keeping straight, because the two halves fail differently. The holder talks to **AVFoundation**: it controls the _stream format_, which is macOS-wide shared state. `set-camera-defaults.sh` talks **USB UVC**: it controls _camera registers_ — pan, tilt, zoom. The preset alone does nothing visible, because the camera ignores its own crop at high formats; the hold alone changes nothing, because no preset has been applied. Both are required, in that order.

`set-camera-defaults.sh` holds the preset values and has two ways to send them, chosen by `CAMPRESET_IMPL`:

| Value               | What runs                                                                                                                                           | What it needs                                          |
| ------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------ |
| `jxa` (the default) | `/usr/bin/osascript` running `set-camera-defaults.jxa`, which sends the UVC requests through Apple's IOUSBHost framework and reads the values back. | Nothing compiled, and nothing from `node_modules`.     |
| `uvcc`              | `uvcc set absolute_zoom` and `uvcc set absolute_pan_tilt`, as before 2026-12-01.                                                                    | Node, a build in `dist/`, and the `usb` native module. |

The default changed on 2026-12-01 because the `usb` module was blocked by endpoint security that day without having changed; see [Things that will bite the next person](#things-that-will-bite-the-next-person). Both print the same closing line, `Applied pan/tilt … and zoom ….`. The `jxa` one prints it only after the camera has reported the same values back, and exits 5 if it reports others. To see what the camera holds without changing it:

```bash
/usr/bin/osascript -l JavaScript ~/Workspace/uvcc/set-camera-defaults.jxa read 1133 2139
```

The two numbers are the vendor and product ids from the top of `set-camera-defaults.sh`. To go back to `uvcc` for one run, prefix the command with `CAMPRESET_IMPL=uvcc`; for the login agent, add the variable to the plist's `EnvironmentVariables`.

## Which holder runs

`hold-camera.sh` chooses the holder with `CAMHOLD_IMPL`:

| Value               | What runs                                                                       | What it needs, and its state on 2026-12-01                                                                                                                         |
| ------------------- | ------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `jxa` (the default) | `/usr/bin/osascript -l JavaScript camhold.jxa`                                  | Nothing compiled. The only holder with [command-line control](#control-from-the-command-line), the `failed` state, recovery after sleep, and the one-holder check. |
| `binary`            | `./camhold`, compiled from `camhold.swift` by `swiftc -O` when missing or stale | Command Line Tools to build, and a ThreatLocker approval for each build. The binary of 2026-10-14 is killed with exit 137 today.                                   |
| `script`            | `/usr/bin/swift camhold.swift`, compiled in memory at every launch              | Command Line Tools. About 5 seconds to the preset and about 420 MB resident on 2026-12-01, against about 150 MB for `jxa`.                                         |

The default became `jxa` on 2026-12-01, when ThreatLocker, which allowlists executables by content hash, was blocking both compiled pieces of the hold: the `camhold` binary and the `usb` native module. Each had run before and neither had changed. `camhold.jxa` runs under `/usr/bin/osascript`, an Apple platform binary, so this repository adds no executable hash of its own and an edit to it produces none. The alternative was Swift's script mode, which depends on ThreatLocker's approval of the Command Line Tools tree surviving Apple's updates. Whether it does was not determined; the owner chose `jxa` on 2026-12-01 because it does not depend on that tree. A Python holder was considered first and dropped: `/usr/bin/python3` is part of the Command Line Tools, so it carried the same exposure as Swift's script mode plus a vendored bridge (rubicon-objc), and PyObjC ships compiled extensions.

`camhold.swift` stays as the fallback, and it does less than the default: it has no command-line control and no `failed` state, it does not recover after a sleep, and it does not check for another holder. To use it for one run, prefix the command with `CAMHOLD_IMPL=binary` or `CAMHOLD_IMPL=script`. For the login agent, add the variable to the plist's `EnvironmentVariables` and restart the agent. Under `binary`, expect exit 137 until the binary is approved again.

## One-time preparation

1. Nothing has to be built for the default holder. With the login agent not loaded, run it once from a terminal to check that it reaches the camera. While the agent's holder is running, this one is refused with exit 6; see [Only one holder at a time](#only-one-holder-at-a-time).

   ```bash
   cd ~/Workspace/uvcc && ./hold-camera.sh
   ```

   Wait for `Holding the camera at 1024x576`, then press Ctrl-C. The first run from a new launch context can raise macOS's camera prompt; allow it. Access comes from that automatic prompt or from a grant that already exists. Adding an application by hand in System Settings is not part of the setup.

2. Load the login agent, as in the next section, and check that it answers:

   ```bash
   ~/Workspace/uvcc/camhold-ctl.sh status   # off
   ~/Workspace/uvcc/camhold-ctl.sh on       # holding, after about three seconds
   ~/Workspace/uvcc/camhold-ctl.sh off      # off
   ```

## Starting it at login

A LaunchAgent puts the menu bar item up at login with the hold **off**, so the camera is untouched until a call needs it. Everything else on this page — the menu bar item, `camhold-ctl.sh`, the Desktop icon, and the keyboard shortcut — switches the holder this agent runs.

`~/Library/LaunchAgents/com.dweibel.hold-camera.plist` runs `hold-camera.sh` with `CAMHOLD_START_OFF=1`, which passes `--start-off` to the holder and skips the preset — there is nothing to apply until the hold is on. The plist does not set `CAMHOLD_IMPL`, so the agent runs `camhold.jxa`. Load it with:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.dweibel.hold-camera.plist
```

and remove it with `launchctl bootout gui/$(id -u)/com.dweibel.hold-camera`. Its log is `~/Library/Logs/hold-camera.log`.

Three details in the plist are deliberate:

- **`KeepAlive` only on unsuccessful exit.** Quit from the menu bar exits 0, which launchd treats as deliberate and does not restart; a crash is restarted. Without this, Quit would be undone a second later.
- **`ThrottleInterval` of 60 seconds.** A camera that is absent at login makes the holder exit immediately, and this keeps that from becoming a respawn loop.
- **An explicit `PATH`.** launchd does not read `~/.zshrc`, so the agent's environment is minimal. `hold-camera.sh` calls `/usr/bin/osascript` and `/usr/bin/swift` by absolute path, `swiftc` and `realpath` are in `/usr/bin`, and `set-camera-defaults.sh` needs only `/usr/bin/osascript` by default and sources nvm itself under `CAMPRESET_IMPL=uvcc`, so nothing else has to be propagated.

**Camera access is requested at launch,** before `--start-off` is consulted, so under the agent it is requested at login. No manual grant is part of the setup. On 2026-12-01 a trial agent running the same holder found access not determined, logged `camera access not determined; requesting it`, and was granted it with no manual step; when this agent was then loaded, it found access already granted and logged no request. Which subject System Settings lists has not been recorded. TCC grants access to the responsible process, which for this agent may be `/bin/bash`, `osascript`, or something else, so other scripts run the same way in the same context share the grant. If the log stops at `requesting it`, a permission prompt is waiting to be answered. A denial logs `camera access denied` and exits 3, and `KeepAlive` then relaunches the agent every 60 seconds for the rest of the session. That is deliberate and the same for every holder, but with no manual grant in the setup, a denial under the agent means the holder cannot be used from it at all.

### Only one holder at a time

`camhold.jxa` refuses to start beside another live `camhold.jxa`: it logs `another holder is running (pid N)` and exits 6, and `hold-camera.sh` then applies no preset. Every holder obeys every command from `camhold-ctl.sh` and rewrites the one state file, so two would fight. The consequences:

- While the login agent's holder is running, `./hold-camera.sh` run from a terminal cannot start a second one: it prints `camhold: another holder is running (pid N)` and exits 6. To run one by hand, for instance to try a different format, bootout the agent first and bootstrap it again afterwards.
- The other way round, an agent that starts while a hand-run holder is running exits 6, which launchd counts as unsuccessful, so it relaunches every 60 seconds until that holder quits, and then takes over.
- The check reads `camhold.jxa`'s state file, so it does not see the Swift holder in either form. Never run `CAMHOLD_IMPL=binary` or `script` beside a running `camhold.jxa`.

**`~/.zshrc` is the wrong place for this, despite being the obvious one.** zsh reads it for every _interactive_ shell, so a line there would start a holder per terminal tab — several processes contending for one camera — and would never run at all on a login without a terminal.

## Desktop icon

A `.command` file is a shell script that Finder opens in Terminal when double-clicked.

It switches the agent's hold, so the login agent has to be loaded.

1. Create the file:

   ```bash
   cat > ~/Desktop/Hold\ Camera.command <<'EOS'
   #!/usr/bin/env bash
   exec ~/Workspace/uvcc/camhold-ctl.sh toggle
   EOS
   chmod +x ~/Desktop/Hold\ Camera.command
   ```

2. Double-click **Hold Camera** on the Desktop. A Terminal window opens, prints the new state (`holding` after about three seconds, or `off`), and can be closed. Double-click again to switch the hold the other way. `not running` means the agent is not loaded.

The icon only sends a command, so Terminal never asks for the camera; the agent's holder already has it. If you have an older Script Editor or Automator applet that runs `hold-camera.sh` directly, point it at `camhold-ctl.sh toggle` instead: while the agent is running, a second `hold-camera.sh` is refused with exit 6.

To stop Terminal leaving a window behind each time, open Terminal Settings, Profiles, Shell, and set "When the shell exits" to "Close if the shell exited cleanly".

## Keyboard shortcut

**Control-Option-Command-C** switches the hold, through a Quick Action: a system service bound to a global key. It runs `camhold-ctl.sh toggle`, so like the Desktop icon it only sends a command to the agent's holder and never needs camera access. Press it when a call starts and again when it ends. The menu bar icon goes to ◐ and then ● on the way on, and to ◌ on the way off.

The Quick Action is `~/Library/Services/Hold Camera.workflow`, outside this repository, and the key binding is in the `pbs` defaults domain. It was set up on 2026-12-01 and can be recreated without a GUI-scripting or permission step:

1. In **Automator**, choose File, New, **Quick Action**. Set "Workflow receives" to **no input** in **any application**.

2. Add **Run Shell Script**, set Shell to `/bin/bash`, and replace the script body with:

   ```bash
   ~/Workspace/uvcc/camhold-ctl.sh toggle
   ```

3. Save it as **Hold Camera**. Automator puts it in `~/Library/Services`.

4. Bind the key and refresh the services registry:

   ```bash
   defaults write pbs NSServicesStatus -dict-add '"(null) - Hold Camera - runWorkflowAsService"' \
     '{ "key_equivalent" = "^~@c"; "enabled_context_menu" = 1; "enabled_services_menu" = 1; }'
   /System/Library/CoreServices/pbs -flush
   /System/Library/CoreServices/pbs -update
   ```

   In `key_equivalent`, `^` is Control, `~` Option, `@` Command, and `$` Shift. Pick a combination that Teams does not already use.

To run the Quick Action without the key, which is how it was checked: `automator ~/Library/Services/Hold\ Camera.workflow`. On 2026-12-01 two runs took the hold from `holding` to `off` and back. Service keys work in applications that have a Services menu, which is nearly all of them; whether the key fires with Teams in front has not been checked yet.

The Shortcuts app can do the same with a **Run Shell Script** action and **Add Keyboard Shortcut**, after turning on Allow Running Scripts under Shortcuts Settings, Advanced. It was not used here because importing a ready-made shortcut needs it signed, and `shortcuts sign` requires an iCloud sign-in this machine does not have.

## The menu bar item

The holder runs as an accessory application: no Dock icon, no app switcher entry, one item in the menu bar. It appears a second or two after launch and goes away when the holder stops. `camhold.jxa` and `camhold.swift` both have it.

The icon is the state at a glance:

| Icon | State     | Meaning                                                                                                                                                                                              |
| ---- | --------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ●    | Holding   | The camera is held at the chosen format and the crop applies.                                                                                                                                        |
| ○    | Drifted   | Another client has taken the format and the holder is taking it back. About four tenths of a second; an ○ that persists means the holder is being overruled (see the last of the maintenance notes). |
| ◐    | Starting  | The hold is being switched on: taking the format, then applying the preset. Around three seconds.                                                                                                    |
| ◌    | Off       | The hold is switched off and the camera is released.                                                                                                                                                 |
| ✕    | Failed    | `camhold.jxa` only. A start did not produce a working hold and the camera was released. The state line gives the reason.                                                                             |
| ◌    | No camera | `camhold.jxa` only. The camera was detached; the state line says whether the hold starts when it returns.                                                                                            |

Opening it shows the state in words above these items: the duration of the last glitch while holding, or `preset failed (exit N)` after a re-applied preset failed.

| Item                                 | What it does                                                                                                                                                                                                      |
| ------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Turn hold off** / **Turn hold on** | Switches the hold without quitting. See below.                                                                                                                                                                    |
| **Re-apply camera preset**           | Runs `set-camera-defaults.sh` again. Useful when the hold survived but the preset did not; see the endpoint-security note below. Disabled while the hold is off, since the preset has no effect at a high format. |
| **Quit and release camera**          | Exits the holder, which releases the camera and ends `hold-camera.sh` through its `EXIT` trap.                                                                                                                    |

There is deliberately nothing here for adjusting the timings. An earlier version had steppers for them; measurement showed they move about an eighth of the glitch, so they were removed in favor of one measured default. [Tuning the glitch](#tuning-the-glitch) has the figures.

### Turning the hold off and on

**Off genuinely releases the camera.** The capture session stops, so the camera light goes out and other clients have the device to themselves — the holder is not holding a format, not watching frames, and not correcting anything. The application stays in the menu bar, which is the difference between this and Quit.

**On repeats the whole launch sequence**, because that is the only thing that reliably leaves the camera in the right state: start the session, half a second to settle, take the format, two seconds for it to take, then `set-camera-defaults.sh`. It takes about three seconds, during which the icon shows ◐. The preset is re-applied every time rather than conditionally — the pan/tilt/zoom registers do survive a high-format episode on their own, but nothing stops another application from writing its own values while the hold is off, and re-applying is cheap next to being wide on a call.

Switching off during those three seconds cancels the start rather than racing it: the sequence in flight notices it has been superseded and abandons itself instead of re-taking the format after the release.

**A start that does not work says so** (`camhold.jxa` only). When the start sequence ends, the hold is `holding` only if frames arrived, the format was written or the frames already have the right size, and the preset exited 0. Otherwise the camera is released, the log says `hold failed: <reason>; camera released`, and the icon shows ✕. The reasons are `no frames from the camera`, `could not take the format`, `the preset could not be run`, and `the preset failed (exit N)`. Turning the hold on again retries; turning it off clears the failure. A re-applied preset that fails while the hold is working does not end the hold: it stays on, and the state line shows `preset failed (exit N)` until a later preset succeeds.

**The process running no longer means the camera is held.** With the hold off, the holder and `hold-camera.sh` are both still running — the application is resident by design. The menu bar icon and `camhold-ctl.sh status` say whether the camera is actually held.

## Control from the command line

`camhold-ctl.sh` switches a running `camhold.jxa` the way its menu items do, whether or not the menu bar item is present. It never starts a holder; `hold-camera.sh` or the login agent does that.

```bash
~/Workspace/uvcc/camhold-ctl.sh status   # the state, e.g. "off" or "holding"
~/Workspace/uvcc/camhold-ctl.sh on       # switch the hold on; waits and prints the result
~/Workspace/uvcc/camhold-ctl.sh off      # switch it off and release the camera
~/Workspace/uvcc/camhold-ctl.sh toggle   # off if holding or starting, on otherwise
~/Workspace/uvcc/camhold-ctl.sh preset   # re-apply the preset; only while holding
~/Workspace/uvcc/camhold-ctl.sh quit     # stop the holder; under the agent, it stays stopped
```

The commands carry the menu's guards: `on` acts when the hold is off or failed, and is remembered when there is no camera; `off` stops a hold that is holding or starting, and clears a failure; `preset` runs only while holding. `status`, `on`, `off`, and `preset` print the state as `<state>` or `<state>: <detail>`, where the state is `off`, `starting`, `holding`, `drifted`, `failed`, or `no-camera`, and the detail is the reason for `failed` or a failed preset.

| Exit | Meaning                                                                |
| ---- | ---------------------------------------------------------------------- |
| 0    | Done.                                                                  |
| 1    | No holder is running, or it did not respond in time.                   |
| 2    | The hold did not come on, or the preset failed. The reason is printed. |

The commands travel as a distributed notification, `com.dweibel.camhold.control`, posted through `/usr/bin/osascript`, and the holder answers in `~/Library/Caches/camhold/state`: one line, `<state> <pid> <presets run> [detail]`, rewritten on every change. `status` checks that the recorded PID is a live `camhold.jxa`, because a killed holder leaves its last line behind. Any process in the login session can post the notification; all it can do is switch this hold. The Swift holder has neither the notification nor the state file, so `camhold-ctl.sh` reports `not running` under `CAMHOLD_IMPL=binary` or `script`.

## Checking state

```bash
~/Workspace/uvcc/camhold-ctl.sh status
```

prints the hold's state, or `not running` with exit 1 when there is no `camhold.jxa`. The menu bar icon says the same.

The log of the login agent's holder is `~/Library/Logs/hold-camera.log`. A holder run from a terminal logs to that terminal.

```bash
tail -n 20 ~/Library/Logs/hold-camera.log
```

### After the machine sleeps

`camhold.jxa` recovers by itself. A sleep detaches the camera and re-attaches it a few seconds after the wake, and the camera object the holder had does not survive that, so the holder looks the camera up again and builds a new capture session:

| Event                                  | What the holder does                                                |
| -------------------------------------- | ------------------------------------------------------------------- |
| The machine wakes                      | Rebuilds 3 seconds later.                                           |
| The held camera is detached            | Drops the session and enters `no-camera`.                           |
| A camera matching `--name` is attached | Rebuilds 2 seconds later.                                           |
| No camera at a rebuild                 | Enters `no-camera` and looks again every 30 seconds, as a backstop. |

If the hold was on, it is switched on again by the full start sequence, which re-applies the preset. That matters: over a sleep on 2026-12-01 the camera's registers went back to neutral, pan/tilt 0 0 and zoom 100. `on` while there is no camera is remembered. At startup, a missing camera still exits 2; waiting applies only to a holder that had the camera and lost it. The log lines are `woke from sleep; rebuilding the camera session`, `camera detached; waiting for it`, `camera attached; rebuilding the camera session`, and `camera session rebuilt`.

This has been run with a USB reset of the camera standing in for the re-attach, and with the wake handler started by hand, from a terminal and under the agent. A real sleep and wake with this holder has not been run yet.

The Swift holder (`CAMHOLD_IMPL=binary` or `script`) does none of this: after a sleep it keeps running, but the hold stops working until it is restarted. Restart the login agent:

```bash
launchctl kickstart -k gui/$(id -u)/com.dweibel.hold-camera
```

`-k` stops the running `hold-camera.sh`, whose trap stops its holder, and starts a new one. If the agent is not loaded, `kickstart` fails with `Could not find service`; load it with `launchctl bootstrap` as under [Starting it at login](#starting-it-at-login). With `camhold.jxa` this is for a holder that is stuck or gone, not the routine answer to a sleep. The agent comes back with the hold off, as at login, so switch it on afterwards, and check `camhold-ctl.sh status`: `not running` a few seconds later means the new holder did not start, and the log says why.

If a holder ever has to be stopped by hand, the pattern is anchored, so it matches the holder and not an editor or pager open on the file:

```bash
pkill -TERM -f "^/usr/bin/osascript -l JavaScript ${HOME}/Workspace/uvcc/camhold\.jxa( |$)"
```

For the compiled holder, use `"^${HOME}/Workspace/uvcc/camhold( |$)"`. Under the login agent this stops the holder for good: `hold-camera.sh` exits 0, so launchd does not relaunch it.

## Changing the format

The holder defaults to 1024x576, the largest format at which the camera applies its crop. The format is fixed when the holder starts, so a different one means a different start. For the login agent, add `CAMHOLD_SIZE` to the plist's `EnvironmentVariables` and restart the agent with `launchctl kickstart -k`. To try one from a terminal, bootout the agent first, then:

```bash
CAMHOLD_SIZE=640x360 ~/Workspace/uvcc/hold-camera.sh
```

## Changing the framing

The framing is the three values at the top of `set-camera-defaults.sh`. They are camera registers, not stream settings, so they can be changed while the hold is on:

| Value  | Units                      | Notes                                                                                              |
| ------ | -------------------------- | -------------------------------------------------------------------------------------------------- |
| `ZOOM` | 100 (none) to 500          | Larger is tighter. The crop applies only at 1024x576 and below, which is the hold's job.           |
| `PAN`  | Arc-seconds, steps of 3600 | One step is one degree. Pan has room to move only within the crop, so only once zoom is above 100. |
| `TILT` | Arc-seconds, steps of 3600 | One step is one degree. Negative tilts down; −7200, two steps, was set on 2026-12-01.              |

Edit them, then apply them to the running hold:

```bash
~/Workspace/uvcc/camhold-ctl.sh preset
```

It prints `holding` once the preset has run, and exits 2 with the reason if it failed; the preset itself fails if the camera does not report the new values back. The new values also apply on every later switch-on, after a sleep, and at the next login. To read what the camera holds now, see the `read` command under [What `hold-camera.sh` does](#what-hold-camerash-does).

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

Raising `CAMHOLD_SETTLE` makes the holder calmer and the pan-out longer, which is the one adjustment still worth making by hand. Like the format, it is read at startup: set it in the plist's `EnvironmentVariables` for the agent, or try it from a terminal with the agent booted out:

```bash
CAMHOLD_SETTLE=0.1 ~/Workspace/uvcc/hold-camera.sh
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

### How camhold.jxa is put together

`camhold.jxa` is one `osascript` process and one thread. It mirrors `camhold.swift` closely enough that the two can be read side by side, and it adds the control channel, the state file, the `failed` state, sleep recovery, and the one-holder check.

**Two halves.** Everything above the `---- Runtime ----` line is plain JavaScript with no Objective-C: argument parsing, the drift state machine (`DriftCore`, ported from the Swift `captureOutput`), the judgment of whether a start worked (`startOutcome`), and the parsing behind the one-holder check (`statePid`, `isHolderCommand`). `camhold-test.jxa` loads the file and tests exactly that half. Everything below the line talks to AppKit and AVFoundation and is checked only against the real camera.

**Startup** (`run`, then `main`), in order: parse the arguments (exit 1); refuse if another holder is alive (exit 6); find a camera whose name contains `--name` (exit 2); check camera access, requesting it if undetermined and waiting up to 120 seconds for the answer (exit 3); find the format (exit 4); build the capture session; take the format unless `--start-off`; then become an accessory application and run the main loop. The menu bar item is built when the application finishes launching.

**One thread.** Frames are delivered on the main queue, timers are `NSTimer`s on the main run loop (`after`), and menu actions and notifications arrive there too, so no state is ever shared across threads. Nothing on that thread may block for long. The preset runs as an `NSTask` that is polled every 100 ms rather than waited on. Every method the Objective-C runtime calls goes through `guard`, which turns a JavaScript exception into `internal error: …` and exit 5. A holder that cannot work exits, and launchd restarts it; one that looks alive and does nothing would never be restarted.

**Two Objective-C classes.** `CamholdWatcher` is the sample-buffer delegate and passes each frame to `onFrame`, which reads its size and feeds `DriftCore`. `CamholdTarget` receives everything else: timers, the three menu items, the control notification, wake, camera attach and detach, and the application delegate's launch callback. The menu items call the same `onControl` that `camhold-ctl.sh` reaches, so the two cannot behave differently.

**State.** `holdState` is `off`, `starting`, `holding`, `failed`, or `no-camera`. `drifted` is never stored: it is `holding` while the stream is at the wrong size. `wanted` is separate and records whether the user wants the hold on. It survives a detach and a failure, and it is what a rebuild consults. Every change goes through `stateChanged`, which redraws the menu bar item and rewrites `~/Library/Caches/camhold/state` atomically.

**Switching on** (`turnOn`) is release, start the session, 0.5 s, take the format, 2 s, run the preset, then `finishStart`, which calls `startOutcome` with what actually happened. Each step checks a generation counter that every release increments, so a switch-off during those three seconds strands the steps still in flight instead of letting them re-take the camera. The launch path (`startInitial`) only takes the format, because `hold-camera.sh` runs the preset itself.

**The control channel** is an observer on the distributed notification center for `com.dweibel.camhold.control`. The command is the notification's object: `on`, `off`, `toggle`, `preset`, `quit`, or the test-only `simulate-wake`. Both the observer and the post ask for immediate delivery, so the command arrives even while the application is inactive, which an accessory application nearly always is. `camhold-ctl.sh` posts the notification and then polls the state file every 200 ms for the outcome.

**Recovery** is three observers: the workspace's did-wake notification, AVFoundation's device-connected notification, and its device-disconnected notification. Each schedules or performs a `rebuild`, which drops the session, looks the camera up again, builds a new session, and switches the hold on if it is wanted. Timings are the constants at the top of the file; see [After the machine sleeps](#after-the-machine-sleeps).

**Finding its own files.** The preset is `set-camera-defaults.sh` beside the script, located from the script's own path as `osascript` received it, with symlinks resolved. The path has to end in `/camhold.jxa`, and for any other script — `camhold-test.jxa` loading this file, for one — `scriptPath` returns nothing. That way neither the preset lookup nor the one-holder check, which compares `ps` command lines against the script's name, works from the wrong name. `CAMHOLD_TEST_PRESET` and the other `CAMHOLD_TEST_*` variables listed in the file's header exist for verification and are never set in use.

### Things that will bite the next person

- **The binary is gitignored, and the rebuild guard compares timestamps rather than content.** This applies only under `CAMHOLD_IMPL=binary`; the default holder is never built. `hold-camera.sh` rebuilds when `camhold.swift` is newer than `camhold`, which catches the ordinary edit-then-run case but not an inverted one. If the binary's mtime ends up newer than a source it predates, the guard stays quiet and the stale build runs. That happened after the 2026-10-02 `--settle`/`--retry` change: `camhold` was 97 seconds newer than `camhold.swift` while still carrying the pre-change usage string, so `hold-camera.sh` passed two flags the binary did not know and every launch died on `usage: camhold [--name C925e] [--size 1024x576] [--verbose]`. How the two mtimes came to be inverted was not established — a `git checkout`, a restored file, or a build from a stale editor buffer will each do it. The tell is that the usage line the binary prints is missing a flag the source defines; compare `strings camhold | grep usage` against `camhold.swift` when the hold fails at startup, and rebuild with `swiftc -O -o camhold camhold.swift`. A content hash in place of the `-nt` test would close this, at the cost of a tracked-script change. If you ever bypass the script and run `./camhold` directly, rebuild by hand.
- **Endpoint security can block `node_modules/usb`, and the error never names it.** This applies only under `CAMPRESET_IMPL=uvcc`; the default preset does not load the module. This machine runs ThreatLocker and CrowdStrike Falcon as endpoint-security extensions. ThreatLocker allowlists by content hash, so `npm install` — which replaces `usb`'s prebuilt `node.napi.node` with a new hash — can leave the preset half of the arrangement dead until the new file is approved. It surfaces as a `dlopen` failure from `set-camera-defaults.sh`, reading `mmap(size=0x8BA00) failed with errno=1`. That `errno=1` is `EPERM`: the kernel refused to map an intact, correctly signed file, which is why the message looks like corruption and is not. Two checks separate a block from a genuinely broken module: another native module in the same tree still loads (`node -e 'require("node_modules/@unrs/resolver-binding-darwin-arm64/resolver.darwin-arm64.node")'`), and re-signing or relocating the `usb` file changes nothing. Ad-hoc re-signing and thinning the universal binary to its arm64 slice both look like fixes in a scratch directory and are not — approval is the fix, after which the original file loads untouched. Note the camera hold itself survives this: the holder talks to AVFoundation and never loads the module, so the format is still held and only the pan/tilt/zoom preset goes missing. A freshly built `camhold` can be killed on its first runs for the same reason, with exit 137 and no output, until the approval propagates; on 2026-12-01 the binary of 2026-10-14 was killed that way though it had not changed, which is why the default holder is now `camhold.jxa`. A block can also arrive without an install: on 2026-12-01 the module failed this way though the file had not changed since 2026-09-22, and why the approval lapsed was not established.
- **`set-camera-defaults.jxa` depends on how osascript's Objective-C bridge behaves, which Apple does not document in this detail.** The rules it relies on were measured on 2026-12-01 and are written as comments beside the code they constrain: the USB request structure is passed as one integer, a request length of 4096 corrupts that integer without an error, bytes cross the bridge as base64, and an `NSError` must never be read back. If a macOS update makes it fail, `CAMPRESET_IMPL=uvcc` is the way back, provided the `usb` module is approved at that point. It has been run on arm64 only.
- **The default arrangement runs on Apple's binaries alone, and that is its dependency.** With both defaults, the hold is `camhold.jxa` and `set-camera-defaults.jxa` under `/usr/bin/osascript`, started by `/bin/bash`, plus `ps`, `tee`, and other system tools. Nothing in this repository is an executable ThreatLocker has to approve, and an edit to either `.jxa` file produces no new hash: on 2026-12-01 a log line in `camhold.jxa` was changed and run, from a terminal and under the login agent, with no kill. The exposures that remain are not this repository's: a macOS update that changes osascript's Objective-C bridge, or an endpoint-security policy that starts judging scripts run by osascript. If either happens, `CAMHOLD_IMPL=script` (with the Command Line Tools) or `binary` (with a new approval) is the way back, for the holder, and `CAMPRESET_IMPL=uvcc` for the preset.
- **`camhold.jxa` depends on how osascript's Objective-C bridge behaves, as `set-camera-defaults.jxa` does.** The rules were measured on 2026-12-01 and are written as comments beside the code they constrain. The sample-buffer delegate protocol is deliberately not declared, because declaring it delivers frames the C calls cannot read. 64-bit integers come back as strings and are converted with `Number()`; the first version reported `camera access denied` for that reason alone. An `NSError` is never read back, because doing so crashes osascript. Every callback runs on the main thread and wraps its body so that an error logs `internal error: …` and exits 5 instead of leaving a holder that looks alive and does nothing. It has been run on arm64 only.
- **Rebuilding `camhold` resets its macOS camera permission.** This applies only under `CAMHOLD_IMPL=binary`. TCC grants access to a specific binary hash, so a fresh build is a new subject and the first run prompts again, or is killed outright if the prompt is suppressed. Expect to re-allow after a rebuild; this is also why a permission failure right after an edit is not evidence that the edit broke something. The same hash change is what ThreatLocker sees, so a rebuilt `camhold` can also die with exit 137 and no output until the new binary is approved — including the build that first added the menu bar item.
- **The 2 s wait before applying the preset is load-bearing.** `set-camera-defaults.sh` must run after the low format is in effect, because pan has no room to move until the crop exists. The same reasoning puts zoom before pan inside that script, with its own 0.5 s gap. `camhold.jxa` keeps the same 2 s between taking the format and running the preset when the hold is switched on, and under `CAMHOLD_IMPL=script` the launcher's 2 s starts only once the holder has logged `holding … at`.
- **The holder reacting but never succeeding looks like it has stopped working.** Repeated `re-asserted` lines with no `back to …` line following means another client is winning the format war and the backoff has stretched toward its ceiling. The holder is working; it is being overruled.
- **Almost no automated test covers any of this.** `npm test` is lint only and sees neither Swift nor `.jxa`. `camhold-test.jxa` unit-tests the hardware-free parts of `camhold.jxa` — the drift and backoff logic, argument parsing, how a start is judged, and the one-holder check — and is run by hand with `/usr/bin/osascript -l JavaScript camhold-test.jxa`. Everything else is verified with a real camera, watching the log. The menu bar item is no different: there is no way to assert on a status item from a lint run.
