#!/usr/bin/env bash

# Keep the Logitech C925e's pan/tilt/zoom preset in effect for Teams.
#
# The C925e only applies its digital pan/tilt/zoom at stream formats of
# 1024x576 and below. Teams opens the camera at 1280x720 or higher, where the
# crop is ignored, which is why the picture is wide even though the camera
# reports zoom 200. macOS shares a single format between every client of the
# camera and the most recent client to set one wins, so this script holds the
# camera open at a low format (via camhold) for as long as it runs and
# applies the preset from ./set-camera-defaults.sh. Start it before or during a
# call; stop it with Ctrl-C.
#
# When another client takes the format, the picture pans out until camhold
# takes it back. CAMHOLD_SETTLE is how long an off-size stream is tolerated
# before that happens; CAMHOLD_RETRY spaces out further attempts if the client
# keeps insisting. The defaults are measured rather than guessed, and only the
# first is a meaningful share of the glitch — see "Tuning the glitch" in
# HOLD-CAMERA.md before changing either.

set -o errexit
set -o nounset
set -o pipefail

declare -r SIZE="${CAMHOLD_SIZE:-1024x576}"
declare -r SETTLE="${CAMHOLD_SETTLE:-0.02}"
declare -r RETRY="${CAMHOLD_RETRY:-0.2}"

# CAMHOLD_START_OFF=1 puts the menu bar item up without touching the camera,
# which is how the login agent starts it: resident from login, holding only
# once it is switched on. The preset is skipped to match, since it does
# nothing at whatever format the camera happens to be at.
declare -a START_FLAGS=()
if [[ -n "${CAMHOLD_START_OFF:-}" ]]; then
	START_FLAGS+=(--start-off)
fi
declare -r -a START_FLAGS

declare -r SCRIPT_BASE="${BASH_SOURCE%/*}"
declare SCRIPT_BASE_ABSOLUTE
SCRIPT_BASE_ABSOLUTE="$(realpath "$SCRIPT_BASE")"
declare -r SCRIPT_BASE_ABSOLUTE

# Which holder runs. Set CAMHOLD_IMPL to choose; see HOLD-CAMERA.md.
#   jxa     camhold.jxa under /usr/bin/osascript. Nothing compiled, so nothing
#           in this repository for endpoint security to allowlist by hash, and
#           the only holder with camhold-ctl.sh, sleep recovery, and the
#           one-holder check. The default.
#   binary  ./camhold, compiled from camhold.swift with swiftc when missing or
#           older than the source. Endpoint security can block each new build.
#   script  camhold.swift run in Swift's script mode, compiled in memory on
#           every launch. Needs the Command Line Tools.
declare -r IMPL="${CAMHOLD_IMPL:-jxa}"

declare -a HOLDER
case "$IMPL" in
	jxa)
		HOLDER=(/usr/bin/osascript -l JavaScript "${SCRIPT_BASE_ABSOLUTE}/camhold.jxa")
		;;
	binary)
		declare -r CAMHOLD="${SCRIPT_BASE_ABSOLUTE}/camhold"

		declare -r CAMHOLD_SOURCE="${SCRIPT_BASE_ABSOLUTE}/camhold.swift"

		# Rebuild when the binary is missing or older than the source, so an edit to
		# camhold.swift is not silently ignored in favor of a stale build.
		if [[ ! -x "$CAMHOLD" || "$CAMHOLD_SOURCE" -nt "$CAMHOLD" ]]; then
			if ! command -v swiftc >/dev/null 2>&1; then
				echo 'Could not find swiftc to build camhold (install Xcode Command Line Tools).' >&2
				exit 1
			fi

			echo 'Building camhold...' >&2
			swiftc -O -o "$CAMHOLD" "$CAMHOLD_SOURCE"
		fi

		HOLDER=("$CAMHOLD")
		;;
	script)
		HOLDER=(/usr/bin/swift "${SCRIPT_BASE_ABSOLUTE}/camhold.swift")
		;;
	*)
		echo "Unknown CAMHOLD_IMPL '${IMPL}'; use jxa, binary, or script." >&2
		exit 1
		;;
esac
declare -r -a HOLDER

# In script mode camhold.swift is compiled in memory first, which takes seconds
# and varies, so a fixed wait would apply the preset before the format is
# taken. The holder's standard error is copied here, while still passed
# through, so that the preset can wait for its "holding … at" line instead.
declare READY_LOG=''
if [[ "$IMPL" == script && ${#START_FLAGS[@]} -eq 0 ]]; then
	READY_LOG="$(mktemp -t camhold-ready)"
fi
declare -r READY_LOG

# $! has to be the holder itself: the trap below signals it, and camhold-ctl.sh
# and camhold.jxa's one-holder check look for it by its command line.
if [[ -n "$READY_LOG" ]]; then
	"${HOLDER[@]}" --size "$SIZE" --settle "$SETTLE" --retry "$RETRY" 2> >(tee -a "$READY_LOG" >&2) &
else
	"${HOLDER[@]}" --size "$SIZE" --settle "$SETTLE" --retry "$RETRY" ${START_FLAGS[@]+"${START_FLAGS[@]}"} &
fi
declare -r HOLD_PID=$!

cleanup() {
	kill -TERM "$HOLD_PID" 2>/dev/null || true
	wait "$HOLD_PID" 2>/dev/null || true
	if [[ -n "$READY_LOG" ]]; then
		rm -f "$READY_LOG"
	fi
}
trap cleanup EXIT INT TERM

# Ends this script with the status of a holder that has already exited. A
# holder that stops this early has refused to start, for instance because
# another holder is running (exit 6 from camhold.jxa), so there is no format
# for the preset to act on.
exit_if_holder_gone() {
	if ! kill -0 "$HOLD_PID" 2>/dev/null; then
		local -i status=0
		wait "$HOLD_PID" || status=$?
		if [[ $status -eq 0 ]]; then
			status=1
		fi
		exit "$status"
	fi
}

if [[ ${#START_FLAGS[@]} -eq 0 ]]; then
	if [[ -n "$READY_LOG" ]]; then
		declare -i TRIES=600
		until grep -q '^camhold: holding .* at ' "$READY_LOG"; do
			exit_if_holder_gone
			if ((TRIES-- <= 0)); then
				echo 'camhold did not start holding within 120 seconds; stopping it.' >&2
				exit 1
			fi
			sleep 0.2
		done
	fi

	# Give the holder a moment to take the format, then apply the preset.
	sleep 2
	exit_if_holder_gone
	"${SCRIPT_BASE_ABSOLUTE}/set-camera-defaults.sh"

	echo "Holding the camera at ${SIZE}; press Ctrl-C or use the menu bar item to release it." >&2
elif [[ "$IMPL" == jxa ]]; then
	echo "Camera hold is off; switch it on from the menu bar item or with camhold-ctl.sh on." >&2
else
	echo "Camera hold is off; switch it on from the menu bar item." >&2
fi

declare -i STATUS=0
wait "$HOLD_PID" || STATUS=$?
# osascript ends with 143 on SIGTERM, where the Swift holder's handler exits 0.
# Without this, a hand-run pkill of the holder would read as a crash to the
# login agent's KeepAlive and launchd would start it again.
if [[ "$IMPL" == jxa && $STATUS -eq 143 ]]; then
	STATUS=0
fi
exit "$STATUS"
