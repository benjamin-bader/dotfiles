#!/bin/bash
SOCK="$HOME/.ssh/agent.sock"

rm -f "$SOCK"

# Publish the socket path to the GUI session so apps launched from the Dock or
# Spotlight find this agent too, not just shells that source .zshrc.
launchctl setenv SSH_AUTH_SOCK "$SOCK"

# Record which ssh-agent binary this agent is running with, so
# ssh-agent-restart.sh can tell a real openssh upgrade from a spurious Cellar
# event. The binary is hashed rather than its version string: a same-version
# reinstall swaps the binary without changing the version.
FP_FILE="$HOME/.ssh/agent-openssh-fingerprint"
if FP=$(/usr/bin/shasum -a 256 /opt/homebrew/bin/ssh-agent 2>/dev/null | /usr/bin/awk '{print $1}') && [ -n "$FP" ]; then
  printf '%s\n' "$FP" >"$FP_FILE"
fi

exec /opt/homebrew/bin/ssh-agent -D -a "$SOCK"
