#!/bin/bash
# Kill opencode in tmux sessions not accessed in the last N hours (default 24).
# A session's last access is the latest of its tmux attach time, its entry in
# ~/.tmux_history (written by tmux-history-log.sh) and its last pane output, so
# an agent still working in a detached session is left alone.
# Attached sessions and the session running this script are always skipped.
#
# Usage: tmux-reap-opencode.sh [-n] [-H hours]
#   -n  dry run: list what would be killed

TMUX_BIN="/opt/homebrew/bin/tmux"
[[ -x "$TMUX_BIN" ]] || TMUX_BIN=$(command -v tmux)
HISTORY_FILE="${TMUX_HISTORY_FILE:-$HOME/.tmux_history}"

dry_run=0
hours=24
while getopts "nH:" opt; do
	case $opt in
	n) dry_run=1 ;;
	H) hours=$OPTARG ;;
	*)
		echo "usage: $0 [-n] [-H hours]" >&2
		exit 2
		;;
	esac
done
[[ "$hours" =~ ^[0-9]+$ ]] || {
	echo "hours must be a whole number" >&2
	exit 2
}

now=$(date +%s)
cutoff=$((now - hours * 3600))
current=""
[[ -n "$TMUX_PANE" ]] && current=$("$TMUX_BIN" display -p -t "$TMUX_PANE" '#{session_name}' 2>/dev/null)

history=""
[[ -f "$HISTORY_FILE" ]] && history=$(awk -F'\t' '$1 > last[$2] { last[$2] = $1 } END { for (s in last) print s "\t" last[s] }' "$HISTORY_FILE")

history_last() {
	printf '%s\n' "$history" | awk -F'\t' -v s="$1" '$1 == s { print $2; exit }'
}

opencode_pids() {
	ps -t "${1#/dev/}" -o pid=,ucomm= 2>/dev/null | awk '$2 == "opencode" { print $1 }'
}

panes=$("$TMUX_BIN" list-panes -a -F "#{session_name}	#{pane_id}	#{pane_tty}")

killed=0
signaled=""
while IFS=$'\t' read -r name attached last_attached activity; do
	[[ "$attached" -gt 0 || "$name" == "$current" ]] && continue

	last=0
	for t in "$last_attached" "$activity" "$(history_last "$name")"; do
		[[ -n "$t" && "$t" -gt "$last" ]] && last=$t
	done
	((last >= cutoff)) && continue

	idle_hours=$(((now - last) / 3600))
	while IFS=$'\t' read -r pane_session pane_id pane_tty; do
		[[ "$pane_session" == "$name" ]] || continue
		for pid in $(opencode_pids "$pane_tty"); do
			if ((dry_run)); then
				echo "would kill: $name ($pane_id, pid $pid, idle ${idle_hours}h)"
			else
				echo "killing:    $name ($pane_id, pid $pid, idle ${idle_hours}h)"
				kill -TERM "$pid" 2>/dev/null && signaled="$signaled $pid"
			fi
			killed=$((killed + 1))
		done
	done <<<"$panes"
done < <("$TMUX_BIN" list-sessions -F "#{session_name}	#{session_attached}	#{session_last_attached}	#{session_activity}")

if [[ -n "$signaled" ]]; then
	# Give opencode a few seconds to exit cleanly before forcing it.
	sleep 5
	for pid in $signaled; do
		[[ "$(ps -p "$pid" -o ucomm= 2>/dev/null | tr -d ' ')" == "opencode" ]] && kill -KILL "$pid" 2>/dev/null
	done
fi

echo "$([[ $dry_run -eq 1 ]] && echo "would kill" || echo "killed") $killed opencode process(es) idle more than ${hours}h"
