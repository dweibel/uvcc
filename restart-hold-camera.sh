#!/usr/bin/env bash

# Restart the login agent's camera holder. The default holder, camhold.jxa,
# recovers from a sleep by itself, so this is for a holder that is stuck or
# gone, and for the compiled Swift holder (CAMHOLD_IMPL=binary), which stops
# working after a sleep until it is restarted. The agent comes back with the
# hold off, as it does at login, so switch it on from the menu bar item or
# with camhold-ctl.sh on afterwards.
#
# Also stops a holder started by ./toggle-hold-camera.sh, so that only one
# process is left contending for the camera.

set -o errexit
set -o nounset
set -o pipefail

declare -r LABEL='com.dweibel.hold-camera'
declare -r PLIST="${HOME}/Library/LaunchAgents/${LABEL}.plist"
declare SERVICE
SERVICE="gui/$(id -u)/${LABEL}"
declare -r SERVICE

declare -r PID_FILE="${TMPDIR:-/tmp}/hold-camera.pid"

notify() {
	osascript -e "display notification \"$1\" with title \"Hold Camera\"" >/dev/null 2>&1 || true
	echo "$1" >&2
}

if [[ -f "$PID_FILE" ]] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
	kill -TERM "$(cat "$PID_FILE")"
fi
rm -f "$PID_FILE"

if launchctl print "$SERVICE" >/dev/null 2>&1; then
	launchctl kickstart -k "$SERVICE"
else
	launchctl bootstrap "gui/$(id -u)" "$PLIST"
fi

# Each form the holder can take, anchored at the start of its command line, so
# that an editor or a pager open on a camhold* file never matches: the compiled
# binary, camhold.swift in Swift's script mode, and camhold.jxa under osascript.
declare SCRIPT_DIR
SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
declare -r SCRIPT_DIR
declare -r DIR_PATTERN="${SCRIPT_DIR//./\\.}"
declare -r HOLDER_PATTERN="^(${DIR_PATTERN}/camhold|[^ ]*/swift-frontend -frontend -interpret ${DIR_PATTERN}/camhold\\.swift|/usr/bin/osascript -l JavaScript ${DIR_PATTERN}/camhold\\.jxa)( |$)"

# A holder that endpoint security refuses to run dies within a second, so a
# short wait is enough to tell a restart from a failed one.
sleep 3
if pgrep -f "$HOLDER_PATTERN" >/dev/null; then
	notify 'Camera holder restarted; switch the hold on from the menu bar or with camhold-ctl.sh on.'
else
	notify 'Camera holder did not start; see ~/Library/Logs/hold-camera.log.'
	exit 1
fi
