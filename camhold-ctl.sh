#!/usr/bin/env bash

# Control the running camera holder (camhold.jxa) from the command line: the
# same switches as its menu bar item, plus a status query. It never starts a
# holder; ./hold-camera.sh or the login agent does that. See HOLD-CAMERA.md.
#
# Usage: camhold-ctl.sh on|off|toggle|preset|quit|status
#
# Commands reach the holder as a distributed notification, posted through
# /usr/bin/osascript so that nothing here is compiled. The holder answers in
# its state file, one line: <state> <pid> <presets run> [detail].
# States: off, starting, holding, drifted, failed, no-camera.
# Exit status: 0 done, 1 no holder or no response, 2 the hold or the preset failed.

set -o errexit
set -o nounset
set -o pipefail

declare -r NAME='com.dweibel.camhold.control'
declare -r STATE_FILE="${HOME}/Library/Caches/camhold/state"
declare STATE='' PID='' PRESETS='' DETAIL=''

# Sets STATE and PID when the recorded PID is a live holder.
read_state() {
	STATE='' PID='' PRESETS='' DETAIL=''
	[[ -f "$STATE_FILE" ]] || return 1
	read -r STATE PID PRESETS DETAIL <"$STATE_FILE" || return 1
	[[ "$PID" =~ ^[0-9]+$ ]] || return 1
	ps -o command= -p "$PID" 2>/dev/null | grep -Eq 'osascript -l JavaScript .*/camhold\.jxa( |$)' || return 1
}

post() {
	/usr/bin/osascript -l JavaScript -e "ObjC.import('Foundation'); \$.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately('${NAME}', '$1', \$(), true)" >/dev/null
}

# wait_for <seconds> <state>...: succeeds once the holder reports one of them.
wait_for() {
	local -i tries=$(($1 * 5))
	shift
	local want
	while ((tries-- > 0)); do
		if read_state; then
			for want in "$@"; do
				[[ "$STATE" == "$want" ]] && return 0
			done
		fi
		sleep 0.2
	done
	return 1
}

# The state, with the reason when there is one.
describe() {
	echo "${STATE}${DETAIL:+: ${DETAIL}}"
}

require_holder() {
	if ! read_state; then
		echo 'not running' >&2
		exit 1
	fi
}

case "${1:-}" in
status)
	require_holder
	describe
	;;
on)
	require_holder
	post on
	# First the holder has to take the command, which also moves it off an
	# earlier "failed"; then the start has to end one way or the other.
	wait_for 3 starting holding drifted || { echo "hold did not come on ($(describe))" >&2; exit 1; }
	wait_for 20 holding drifted failed no-camera off || { echo "hold did not come on ($(describe))" >&2; exit 1; }
	describe
	[[ "$STATE" == holding || "$STATE" == drifted ]] || exit 2
	;;
off)
	require_holder
	post off
	wait_for 5 off no-camera || { echo "hold did not go off ($(describe))" >&2; exit 1; }
	describe
	;;
toggle)
	require_holder
	if [[ "$STATE" == starting || "$STATE" == holding || "$STATE" == drifted ]]; then
		exec "$0" off
	else
		exec "$0" on
	fi
	;;
preset)
	require_holder
	[[ "$STATE" == holding ]] || { echo "preset only applies while holding ($(describe))" >&2; exit 1; }
	declare -r BEFORE="$PRESETS"
	post preset
	declare -i tries=75
	while ((tries-- > 0)); do
		if read_state && [[ "$PRESETS" != "$BEFORE" ]]; then
			describe
			[[ -z "$DETAIL" ]] || exit 2
			exit 0
		fi
		sleep 0.2
	done
	echo "preset did not finish ($(describe))" >&2
	exit 1
	;;
quit)
	require_holder
	post quit
	declare -i tries=25
	while ((tries-- > 0)) && kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
	if kill -0 "$PID" 2>/dev/null; then
		echo 'holder did not quit' >&2
		exit 1
	fi
	;;
simulate-wake)
	# Test only, and deliberately not in the usage line: runs the holder's wake
	# handler without a sleep.
	require_holder
	post simulate-wake
	;;
*)
	echo 'usage: camhold-ctl.sh on|off|toggle|preset|quit|status' >&2
	exit 1
	;;
esac
