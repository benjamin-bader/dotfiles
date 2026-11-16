#!/bin/bash
# Restart com.homebrew.ssh-agent when the on-disk OpenSSH binaries have really
# changed.
#
# Why this exists: a running ssh-agent keeps its own binary in memory but loads
# ssh-sk-helper from disk. After `brew upgrade openssh` the two no longer match
# and every FIDO (-sk) signature fails with "agent refused operation" until the
# agent is restarted. Apple's built-in launchd agent cannot drive an -sk key at
# all, so this Homebrew agent is the only one that works.
#
# Why it is guarded: launchd's WatchPaths fires on *any* event under the watched
# directory -- Spotlight indexing, `brew cleanup`, an unrelated formula touching
# the Cellar -- not only on an openssh upgrade. Kicking the agent on those costs
# a fresh hardware-key touch and can cut an in-flight signature in half, which
# is itself a way to produce "agent refused operation". So the filesystem event
# is treated as a hint only: the agent is restarted solely when the fingerprint
# of the ssh-agent binary differs from the one ssh-agent.sh recorded when the
# running agent started.

set -uo pipefail

AGENT_BIN=/opt/homebrew/bin/ssh-agent
FP_FILE="$HOME/.ssh/agent-openssh-fingerprint"
LOG="$HOME/.ssh/agent-restart.log"

# Let brew finish writing files before we look at them.
sleep 15

log() { printf '%s %s\n' "$(/bin/date '+%Y-%m-%dT%H:%M:%S')" "$1" >>"$LOG"; }
short() { printf '%s' "$1" | /usr/bin/cut -c1-8; }

current=$(/usr/bin/shasum -a 256 "$AGENT_BIN" 2>/dev/null | /usr/bin/awk '{print $1}')
recorded=$(/bin/cat "$FP_FILE" 2>/dev/null)

if [ -z "$current" ]; then
  # Unreadable: almost certainly mid-upgrade with the symlink briefly dangling.
  # Doing nothing is right -- the upgrade's own event, or the next one, catches it.
  log "ssh-agent unreadable at $AGENT_BIN; no action"
  exit 0
fi

if [ -z "$recorded" ]; then
  # The running agent predates this check, so there is nothing to compare
  # against. Not a reason to restart it.
  log "no recorded fingerprint yet; no action"
  exit 0
fi

if [ "$current" = "$recorded" ]; then
  log "openssh unchanged ($(short "$current")); ignoring Cellar event"
  exit 0
fi

log "openssh changed $(short "$recorded") -> $(short "$current"); restarting agent"
/bin/launchctl kickstart -k "gui/$(/usr/bin/id -u)/com.homebrew.ssh-agent"
