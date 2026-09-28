#!/usr/bin/env bash
# PreToolUse / Bash hook: warn before a git command that will ask a hardware
# security key for a signature, so there is time to touch it.
#
# Apple's launchd ssh-agent cannot drive an ED25519-SK key (it ships no
# ssh-sk-helper), and a non-interactive signature request fails instantly with
# "agent refused operation" without the key ever blinking. This gives a heads-up
# rather than a silent failure.
#
# Never blocks and never fails: every path exits 0.

set -uo pipefail

cmd="$(cat | jq -r '.tool_input.command // ""' 2>/dev/null)" || exit 0
[ -n "$cmd" ] || exit 0

# TEMPORARY INSTRUMENTATION (strip before committing): absolute path, no $HOME
# dependency -- an unset $HOME here would make the write fail silently.
{
  printf '%s | HOME=%s | PWD=%s | cmd=%s\n' \
    "$(date '+%H:%M:%S')" "${HOME:-<UNSET>}" "${PWD:-<UNSET>}" \
    "$(printf '%s' "$cmd" | head -c 200 | tr '\n' ' ')"
} | tee -a /tmp/git-sign-notify.log "$HOME/git-sign-notify.log" 2>/dev/null \
    | logger -t git-sign-notify 2>/dev/null || true

# Explicit opt-out always wins.
printf '%s' "$cmd" | grep -q -- '--no-gpg-sign' && exit 0

# Commit-creating verbs: all of these sign when commit.gpgsign is true.
verbs='commit|revert|merge|cherry-pick|rebase'
is_git_verb() {
  printf '%s' "$cmd" | grep -Eq "(^|[^[:alnum:]_-])git([[:space:]]+-[^[:space:]]+([[:space:]]+[^[:space:]-][^[:space:]]*)?)*[[:space:]]+($1)([[:space:]]|$)"
}

is_git_verb "$verbs" || is_git_verb 'tag' || exit 0

# Resolve the directory the command will run in — a leading `cd <path> &&`
# changes which repo, and therefore which includeIf-scoped signing config applies.
dir="$PWD"
target="$(printf '%s' "$cmd" \
  | sed -nE 's/^[[:space:]]*cd[[:space:]]+([^&;|]+).*/\1/p' \
  | head -1 | sed -E 's/[[:space:]]+$//' | tr -d "\"'")"
if [ -n "$target" ]; then
  case "$target" in "~"/*) target="$HOME/${target#\~/}" ;; esac
  [ -d "$target" ] && dir="$target"
fi

# Signing required?
signed=no
if printf '%s' "$cmd" | grep -Eq '(^|[[:space:]])(-S|--gpg-sign|--sign)([[:space:]=]|$)'; then
  signed=yes
elif is_git_verb "$verbs" \
  && [ "$(git -C "$dir" config --get commit.gpgsign 2>/dev/null)" = "true" ]; then
  signed=yes
elif is_git_verb 'tag' \
  && [ "$(git -C "$dir" config --get tag.gpgsign 2>/dev/null)" = "true" ]; then
  signed=yes
fi
[ "$signed" = yes ] || exit 0

# Wording matters: the alert is a heads-up that a signature is imminent, not a
# cue to touch immediately. A touch with no pending request falls through to the
# key's OTP slot, which types a one-time code into whatever has focus.
key="$(git -C "$dir" config --get user.signingkey 2>/dev/null || true)"
title="git signature required"
who="$(ps -o comm= -p "$PPID" 2>/dev/null | tr -d ' ')"
who2="$(ps -o comm= -p "$(ps -o ppid= -p "$PPID" 2>/dev/null | tr -d ' ')" 2>/dev/null | tr -d ' ')"
body="Touch the key when it blinks. [via ${who:-?}<-${who2:-?} $(date '+%H:%M:%S')]"

# --- how to deliver the alert -------------------------------------------------
# osascript  : reliable today, but the notification is attributed to Script
#              Editor, so clicking it focuses Script Editor, not your terminal.
# osc        : posts through the pty that owns THIS session, so clicking focuses
#              this exact tab. The default, and verified working on Ghostty 1.3.1.
#              Requires the terminal to hold macOS notification permission -- if
#              alerts ever go silent, check that first: a revoked permission looks
#              exactly like a broken escape sequence. Confirm independently with
#              cmd+shift+, (reload_config), which Ghostty notifies on by default.
# both       : send both (two notifications once osc works).
NOTIFY_MODE="${GIT_SIGN_NOTIFY_MODE:-osc}"

# Nearest ancestor with a real controlling tty: this subprocess has none
# (/dev/tty fails), but the `claude` process that spawned it does, and that pty
# identifies the specific terminal surface -- so two sessions in two tabs each
# notify their own.
resolve_tty() {
  local pid=$$ t p
  for _ in 1 2 3 4 5 6; do
    t="$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ')"
    case "$t" in ''|'??') ;; *) printf '/dev/%s' "$t"; return 0 ;; esac
    p="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')"
    [ -n "$p" ] && [ "$p" != 0 ] || return 1
    pid="$p"
  done
  return 1
}

dev="$(resolve_tty || true)"

if [ "$NOTIFY_MODE" = osc ] || [ "$NOTIFY_MODE" = both ]; then
  if [ -n "$dev" ] && [ -w "$dev" ]; then
    case "${TERM_PROGRAM:-}:${TERM:-}" in
      *[Ii]term*) printf '\033]9;%s - %s\a' "$title" "$body" > "$dev" 2>/dev/null || true ;;
      *)          printf '\033]777;notify;%s;%s\a' "$title" "$body" > "$dev" 2>/dev/null || true ;;
    esac
  fi
fi

if [ "$NOTIFY_MODE" = osascript ] || [ "$NOTIFY_MODE" = both ]; then
  osascript -e "display notification \"$body\" with title \"Claude Code: $title\" sound name \"Submarine\"" >/dev/null 2>&1 || true
fi

# Bell on the same surface. Ghostty's default bell-features is
# no-system,no-audio,attention,title -- so this is a dock bounce and a title
# flash, not a sound.
[ -n "$dev" ] && [ -w "$dev" ] && { printf '\a' > "$dev" 2>/dev/null || true; }

jq -cn --arg m "Signature required — touch the key when it blinks${key:+ ($key)}" '{systemMessage: $m}' 2>/dev/null || true
exit 0
