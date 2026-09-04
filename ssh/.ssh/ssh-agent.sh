#!/bin/bash
SOCK="$HOME/.ssh/agent.sock"

rm -f "$SOCK"

# Publish the socket path to the GUI session so apps launched from the Dock or
# Spotlight find this agent too, not just shells that source .zshrc.
launchctl setenv SSH_AUTH_SOCK "$SOCK"

exec /opt/homebrew/bin/ssh-agent -D -a "$SOCK"
