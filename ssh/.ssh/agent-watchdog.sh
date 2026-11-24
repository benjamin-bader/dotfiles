#!/bin/bash
# Probes the ssh-agent SOCKET (not the process — KeepAlive already covers real
# deaths) and signals on state transitions: dead / empty / ok / error.
# The failure mode that bit us: launchd's agent process alive but its socket
# hijacked or stale, which KeepAlive cannot see. Run by
# ~/Library/LaunchAgents/com.ben.ssh-agent-watchdog.plist every 120s.

SOCK="$HOME/.ssh/agent.sock"
LOG="$HOME/.ssh/agent-watchdog.log"
STATE_FILE="$HOME/.ssh/agent-watchdog.state"
SVC="gui/$(id -u)/com.homebrew.ssh-agent"

state="ok"
detail=""
out=$(SSH_AUTH_SOCK="$SOCK" /usr/bin/ssh-add -l 2>&1)
rc=$?
if [ $rc -ne 0 ]; then
	if printf '%s' "$out" | grep -qiE "refused|no such file|error connecting"; then
		state="dead"
		svc_pid=$(/bin/launchctl print "$SVC" 2>/dev/null | /usr/bin/awk '/^[[:space:]]*pid =/{print $3}')
		holders=$(/usr/sbin/lsof -U 2>/dev/null | /usr/bin/grep "$(/usr/bin/basename "$SOCK")" | /usr/bin/head -5)
		recent=$(/bin/ps -axo pid,lstart,command | /usr/bin/grep -i "ssh-agent" | /usr/bin/grep -v grep | /usr/bin/head -5)
		detail="socket dead but launchd pid=${svc_pid:-none}. holders: ${holders:-none}. ssh-agent processes: ${recent:-none}"
	else
		state="error"
		detail="$out"
	fi
elif printf '%s' "$out" | /usr/bin/grep -q "no identities"; then
	state="empty"
	detail="agent alive, no keys loaded (ssh-add ~/.ssh/id_gh4)"
fi

prev=$(/bin/cat "$STATE_FILE" 2>/dev/null)
[ "$state" = "$prev" ] && exit 0

printf '%s  %s -> %s  %s\n' "$(/bin/date '+%F %T')" "${prev:-none}" "$state" "$detail" >>"$LOG"
printf '%s\n' "$state" >"$STATE_FILE"

case "$state" in
dead)  msg="ssh-agent socket DEAD (process may still look alive) — see agent-watchdog.log" ;;
empty) msg="ssh-agent restarted EMPTY — reload keys: ssh-add ~/.ssh/id_gh4" ;;
ok)    msg="ssh-agent recovered (socket live, keys present)" ;;
*)     msg="ssh-agent watchdog: $state — see agent-watchdog.log" ;;
esac
/usr/bin/osascript -e "display notification \"$msg\" with title \"ssh-agent watchdog\" sound name \"Funk\"" 2>/dev/null || true
exit 0
