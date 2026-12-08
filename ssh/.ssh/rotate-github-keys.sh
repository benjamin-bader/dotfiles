#!/usr/bin/env bash
# rotate-github-keys.sh — rotate the GitHub SSH auth key and the YubiKey
# resident signing key.
#
# What it does:
#   1. Generates ~/.ssh/id_github_sk_<N> (ed25519-sk, resident, app ssh:github<N>)
#   2. Generates ~/.ssh/id_gh<N> (ed25519, passphrase-protected)
#   3. Points the Host github.com block in ~/.ssh/config at id_gh<N> and sets
#      IdentitiesOnly yes, leaving personal.github.com untouched
#   4. Appends the new signing key to ~/.ssh/allowed_signers under the git
#      user.email principal
#   5. Sets user.signingKey to the new signing key in ~/.gitconfig and, when
#      present, ~/.gitconfig-work
#   6. Optionally adds both public keys to the work GitHub account and opens
#      the SSH key settings page so you can authorize SSO
#
# The YubiKey signing key follows the team guide, with a versioned FIDO
# application label so rotations stay distinguishable on the device:
#   https://app.notion.com/p/together-docs/102-Setup-Local-SSH-and-Git-YubiKey-Edition-3d1b878aad1a80d1a984fab37b2a9b64
#
# Usage:
#   ~/.ssh/rotate-github-keys.sh [options]
#
# Options:
#   -y, --yes             skip the confirmation prompt
#       --no-github       do not touch GitHub (local keys/config only)
#       --no-open         do not open the browser for SSO
#       --no-verify       skip the ssh -T github.com check
#       --work-user USER  GitHub account for the keys (default: bendb-togetherai)
#       --auth-title T    GitHub title for the authentication key
#       --sign-title T    GitHub title for the signing key
#   -h, --help            show this help
#
# Environment:
#   SSH_DIR       ssh directory (default: ~/.ssh)
#   WORK_GH_USER  GitHub account for the keys (default: bendb-togetherai)
#   SSO_ORG       organization to authorize (default: togethercomputer)
#   ROTATE_ALLOW_NONINTERACTIVE=1  skip the TTY check (testing only)

set -euo pipefail

SSH_DIR="${SSH_DIR:-$HOME/.ssh}"
CONFIG="$SSH_DIR/config"
ALLOWED_SIGNERS="$SSH_DIR/allowed_signers"
WORK_GH_USER="${WORK_GH_USER:-bendb-togetherai}"
SSO_ORG="${SSO_ORG:-togethercomputer}"

ASSUME_YES=0
DO_GITHUB=1
DO_OPEN=1
DO_VERIFY=1
DO_SIGN=1
AUTH_TITLE=""
SIGN_TITLE=""
reply=""

info() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
  awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes)     ASSUME_YES=1 ;;
    --no-github)  DO_GITHUB=0 ;;
    --no-open)    DO_OPEN=0 ;;
    --no-verify)  DO_VERIFY=0 ;;
    --work-user)  shift; WORK_GH_USER="${1:?--work-user needs a value}" ;;
    --auth-title) shift; AUTH_TITLE="${1:?--auth-title needs a value}" ;;
    --sign-title) shift; SIGN_TITLE="${1:?--sign-title needs a value}" ;;
    -h|--help)    usage; exit 0 ;;
    *)            die "unknown option: $1 (try --help)" ;;
  esac
  shift
done

# --- preflight -------------------------------------------------------------

if [ "${ROTATE_ALLOW_NONINTERACTIVE:-0}" -ne 1 ]; then
  [ -t 0 ] || die "run this from an interactive terminal; ssh-keygen needs to prompt"
fi

case "$(command -v ssh-keygen)" in
  /usr/bin/*)
    die "ssh-keygen resolves to Apple's copy. Put Homebrew's openssh first in PATH and run 'hash -r'."
    ;;
esac

ssh_version=$(ssh -V 2>&1 || true)
case "$ssh_version" in
  *OpenSSL*) ;;
  *)
    die "ssh is not Homebrew's OpenSSH (ssh -V: $ssh_version). Put $(brew --prefix 2>/dev/null || echo /opt/homebrew)/bin first in PATH and run 'hash -r'."
    ;;
esac

command -v ykman >/dev/null 2>&1 || die "ykman not found. Install it with 'brew install ykman'."
[ -n "$(ykman list 2>/dev/null)" ] || die "no YubiKey detected. Plug it in and try again."

fido_info=$(ykman fido info 2>&1) || die "could not read FIDO info from the YubiKey."
if grep -Eqi 'PIN:[[:space:]]*not set' <<< "$fido_info"; then
  die "the YubiKey has no FIDO2 PIN. Set one with 'ykman fido access change-pin'."
fi

[ -d "$SSH_DIR" ] || die "$SSH_DIR does not exist."

if [ "$DO_GITHUB" -eq 1 ]; then
  command -v gh >/dev/null 2>&1 || die "gh not found; install it or pass --no-github."
  gh auth token -u "$WORK_GH_USER" >/dev/null 2>&1 || \
    die "gh is not logged in as $WORK_GH_USER. Run 'gh auth login' or pass --work-user."
fi

# --- pick the next number --------------------------------------------------

max_n=0
shopt -s nullglob
for f in "$SSH_DIR"/id_gh* "$SSH_DIR"/id_github_sk*; do
  base=${f##*/}
  base=${base%.pub}
  if [[ $base =~ ^id_gh_?([0-9]+)$ ]] || [[ $base =~ ^id_github_sk_?([0-9]+)$ ]]; then
    n=${BASH_REMATCH[1]}
    if (( n > max_n )); then
      max_n=$n
    fi
  fi
done
shopt -u nullglob

N=$((max_n + 1))
AUTH_KEY="$SSH_DIR/id_gh$N"
SIGN_KEY="$SSH_DIR/id_github_sk_$N"
APP="ssh:github$N"
AUTH_KEY_REF="$AUTH_KEY"
if [[ $AUTH_KEY == "$HOME"/* ]]; then
  # shellcheck disable=SC2088  # ssh config accepts a leading ~
  AUTH_KEY_REF="~/${AUTH_KEY#"$HOME"/}"
fi

sign_pub="$SIGN_KEY.pub"
if [[ $sign_pub == "$HOME"/* ]]; then
  # shellcheck disable=SC2088  # git expands a leading ~ in user.signingKey
  SIGNING_KEY_REF="~/${sign_pub#"$HOME"/}"
else
  SIGNING_KEY_REF="$sign_pub"
fi

for f in "$AUTH_KEY" "$AUTH_KEY.pub" "$SIGN_KEY" "$SIGN_KEY.pub"; do
  [ ! -e "$f" ] || die "$f already exists; refusing to overwrite."
done

GIT_EMAIL=$(git config --global --get user.email 2>/dev/null || true)
[ -n "$GIT_EMAIL" ] || die "git user.email is not set. Set it with 'git config --global user.email you@example.com'."

stamp=$(date +%Y-%m-%d)
AUTH_TITLE="${AUTH_TITLE:-Work Laptop $N ($stamp)}"
SIGN_TITLE="${SIGN_TITLE:-Signing key $N ($stamp)}"

# --- plan ------------------------------------------------------------------

cat <<EOF

Rotation $N
  authentication key  $AUTH_KEY
  signing key         $SIGN_KEY
  FIDO application    $APP
  github.com          -> $AUTH_KEY_REF (IdentitiesOnly yes)
  git signingKey      $SIGNING_KEY_REF
  allowed_signers     $GIT_EMAIL
  GitHub              $([ "$DO_GITHUB" -eq 1 ] && echo "add both keys to $WORK_GH_USER" || echo "skipped (--no-github)")

EOF

if [ "$ASSUME_YES" -ne 1 ]; then
  printf 'Continue? [y/N] '
  read -r reply || true
  case "$reply" in
    [yY]|[yY][eE][sS]) ;;
    *) echo "aborted."; exit 1 ;;
  esac
fi

# --- generate keys ---------------------------------------------------------

info "Generating YubiKey-resident signing key (PIN + touch; file passphrase may be empty)"
if ! ssh-keygen -t ed25519-sk -O resident -O application="$APP" -f "$SIGN_KEY" -C "github$N"; then
  die "ssh-keygen failed for the signing key. No config or GitHub changes were made."
fi
[ -s "$SIGN_KEY.pub" ] || die "ssh-keygen did not produce $SIGN_KEY.pub"

info "Generating authentication key (choose a passphrase when prompted)"
if ! ssh-keygen -t ed25519 -f "$AUTH_KEY"; then
  die "ssh-keygen failed for the authentication key. Rerun to pick the next number."
fi
[ -s "$AUTH_KEY.pub" ] || die "ssh-keygen did not produce $AUTH_KEY.pub"

# --- update ~/.ssh/config --------------------------------------------------

backup="$CONFIG.bak-$(date +%Y-%m-%d-%H%M%S)"
if [ -f "$CONFIG" ]; then
  cp -p "$CONFIG" "$backup"
  info "backed up $CONFIG to $backup"
else
  : > "$CONFIG"
  chmod 600 "$CONFIG"
fi

tmp_config=$(mktemp "$SSH_DIR/.config.XXXXXX")
trap 'rm -f "$tmp_config"' EXIT

awk -v key="$AUTH_KEY_REF" '
  function flush_blanks() {
    while (blank_count > 0) {
      print ""
      blank_count--
    }
  }
  function close_block() {
    if (in_block) {
      if (!saw_identity) print "\tIdentityFile " key
      if (!saw_identities_only) print "\tIdentitiesOnly yes"
      flush_blanks()
    }
    in_block = 0
    saw_identity = 0
    saw_identities_only = 0
  }
  BEGIN {
    in_block = 0
    saw_identity = 0
    saw_identities_only = 0
    found = 0
    blank_count = 0
  }
  {
    if ($0 ~ /^[[:space:]]*[Hh][Oo][Ss][Tt][[:space:]]+/) {
      close_block()
      line = $0
      sub(/^[[:space:]]*[Hh][Oo][Ss][Tt][[:space:]]+/, "", line)
      count = split(line, patterns, /[[:space:]]+/)
      for (i = 1; i <= count; i++) {
        if (patterns[i] == "github.com") {
          in_block = 1
          found = 1
          break
        }
      }
      print
      next
    }
    if ($0 ~ /^[[:space:]]*[Mm][Aa][Tt][Cc][Hh][[:space:]]+/) {
      close_block()
      print
      next
    }
    if (in_block) {
      if ($0 ~ /^[[:space:]]*$/) {
        blank_count++
        next
      }
      flush_blanks()
      if ($0 ~ /^[[:space:]]*[Ii]dentity[Ff]ile[[:space:]]+/) {
        if (!saw_identity) {
          print "\tIdentityFile " key
          saw_identity = 1
        }
        next
      }
      if ($0 ~ /^[[:space:]]*[Ii]dentities[Oo]nly[[:space:]]+/) {
        if (!saw_identities_only) {
          print "\tIdentitiesOnly yes"
          saw_identities_only = 1
        }
        next
      }
    }
    print
  }
  END {
    close_block()
    if (!found) {
      print ""
      print "Host github.com"
      print "\tHostName github.com"
      print "\tIdentityFile " key
      print "\tIdentitiesOnly yes"
    }
  }
' "$CONFIG" > "$tmp_config"

cp "$tmp_config" "$CONFIG"
rm -f "$tmp_config"
trap - EXIT
info "updated $CONFIG: github.com -> $(basename "$AUTH_KEY")"

github_config=$(ssh -G -F "$CONFIG" github.com 2>/dev/null || true)
if grep -q "identityfile .*$(basename "$AUTH_KEY")\$" <<< "$github_config"; then
  info "verified: github.com uses $(basename "$AUTH_KEY")"
else
  warn "could not verify that github.com uses $(basename "$AUTH_KEY"); check $CONFIG"
fi
personal_config=$(ssh -G -F "$CONFIG" personal.github.com 2>/dev/null || true)
if grep -q 'identityfile .*ben_personal' <<< "$personal_config"; then
  info "verified: personal.github.com still uses ben_personal"
else
  warn "personal.github.com no longer shows ben_personal; check $CONFIG"
fi

# --- allowed_signers -------------------------------------------------------

touch "$ALLOWED_SIGNERS"
sign_b64=$(awk '{print $2}' "$SIGN_KEY.pub")
if grep -qF -- "$sign_b64" "$ALLOWED_SIGNERS"; then
  info "allowed_signers already contains the new signing key"
else
  printf '%s namespaces="git" %s\n' "$GIT_EMAIL" "$(cat "$SIGN_KEY.pub")" >> "$ALLOWED_SIGNERS"
  info "added $GIT_EMAIL principal to $ALLOWED_SIGNERS"
fi

# --- git signingKey --------------------------------------------------------

git config --global --replace-all user.signingkey "$SIGNING_KEY_REF"
info "set user.signingKey = $SIGNING_KEY_REF in ~/.gitconfig"
if [ -f "$HOME/.gitconfig-work" ]; then
  git config --file "$HOME/.gitconfig-work" --replace-all user.signingkey "$SIGNING_KEY_REF"
  info "set user.signingKey = $SIGNING_KEY_REF in ~/.gitconfig-work"
fi

# --- GitHub ----------------------------------------------------------------

refresh_signing_scope() {
  local original_active rc=0
  original_active=$(gh api user --jq .login 2>/dev/null || true)
  if [ -n "$original_active" ] && [ "$original_active" != "$WORK_GH_USER" ]; then
    info "Switching gh's active account to $WORK_GH_USER for the scope refresh"
    gh auth switch -h github.com -u "$WORK_GH_USER" || return 1
    trap 'gh auth switch -h github.com -u "$original_active" >/dev/null 2>&1 || true' INT TERM
  fi
  gh auth refresh -h github.com -s admin:ssh_signing_key || rc=$?
  if [ -n "$original_active" ] && [ "$original_active" != "$WORK_GH_USER" ]; then
    info "Switching gh's active account back to $original_active"
    gh auth switch -h github.com -u "$original_active" || \
      warn "could not switch gh's active account back to $original_active; run 'gh auth switch -u $original_active'"
    trap - INT TERM
  fi
  return "$rc"
}

auth_added=0
if [ "$DO_GITHUB" -eq 1 ]; then
  token=$(gh auth token -u "$WORK_GH_USER" 2>/dev/null) || \
    die "gh is not logged in as $WORK_GH_USER. Run 'gh auth login' or pass --work-user."
  [ -n "$token" ] || die "could not get a GitHub token for $WORK_GH_USER."

  info "Adding authentication key to GitHub account $WORK_GH_USER"
  if GH_TOKEN="$token" gh ssh-key add "$AUTH_KEY.pub" --type authentication --title "$AUTH_TITLE"; then
    auth_added=1
  else
    warn "could not add the authentication key to GitHub."
    warn "github.com authentication will fail until it is added: the config now points at $(basename "$AUTH_KEY")."
    warn "Retry with: gh ssh-key add $(printf '%q' "$AUTH_KEY.pub") --type authentication --title $(printf '%q' "$AUTH_TITLE")"
  fi

  scopes=$(GH_TOKEN="$token" gh api -i /user 2>/dev/null \
    | awk -F': ' 'tolower($1) == "x-oauth-scopes" { print $2 }' \
    | tr -d '\r' || true)
  scopes=${scopes// /}
  if [[ ",$scopes," != *",admin:ssh_signing_key,"* ]]; then
    warn "the $WORK_GH_USER token lacks the admin:ssh_signing_key scope."
    if [ "$ASSUME_YES" -eq 1 ]; then
      reply=y
    else
      printf 'Switch to %s, run gh auth refresh, and switch back now? [y/N] ' "$WORK_GH_USER"
      read -r reply || true
    fi
    case "$reply" in
      [yY]|[yY][eE][sS])
        if refresh_signing_scope; then
          token=$(gh auth token -u "$WORK_GH_USER" 2>/dev/null) || DO_SIGN=0
        else
          warn "scope refresh failed; skipping the signing key."
          DO_SIGN=0
        fi
        ;;
      *)
        warn "skipping the signing key. To add it later, switch to $WORK_GH_USER,"
        warn "run 'gh auth refresh -s admin:ssh_signing_key', then:"
        warn "  GH_TOKEN=\$(gh auth token -u $WORK_GH_USER) gh ssh-key add $(printf '%q' "$SIGN_KEY.pub") --type signing --title $(printf '%q' "$SIGN_TITLE")"
        DO_SIGN=0
        ;;
    esac
  fi

  if [ "$DO_SIGN" -eq 1 ]; then
    info "Adding signing key to GitHub account $WORK_GH_USER"
    if ! GH_TOKEN="$token" gh ssh-key add "$SIGN_KEY.pub" --type signing --title "$SIGN_TITLE"; then
      warn "could not add the signing key to GitHub."
      warn "Commits will be signed with a key GitHub does not know, so they will show as unverified until it is added."
      warn "Retry with: GH_TOKEN=\$(gh auth token -u $WORK_GH_USER) gh ssh-key add $(printf '%q' "$SIGN_KEY.pub") --type signing --title $(printf '%q' "$SIGN_TITLE")"
    fi
  fi

  if [ "$DO_OPEN" -eq 1 ] && command -v open >/dev/null 2>&1; then
    info "Opening GitHub SSH key settings for SSO authorization"
    open "https://github.com/settings/keys" >/dev/null 2>&1 \
      || warn "could not open the browser; visit https://github.com/settings/keys"
  fi

  cat <<EOF

GitHub next step:
  On https://github.com/settings/keys (signed in as $WORK_GH_USER), click
  "Configure SSO" next to each new key and authorize $SSO_ORG.

EOF
fi

# --- verify ----------------------------------------------------------------

if [ "$DO_VERIFY" -eq 1 ] && [ "$auth_added" -eq 1 ]; then
  info "Testing SSH authentication to github.com (passphrase prompt may appear)"
  set +e
  ssh_out=$(ssh -T -F "$CONFIG" -o StrictHostKeyChecking=accept-new git@github.com 2>&1)
  ssh_rc=$?
  set -e
  printf '%s\n' "$ssh_out"
  if grep -q 'successfully authenticated' <<< "$ssh_out"; then
    info "GitHub accepted the new authentication key."
  else
    warn "GitHub did not report successful authentication (exit $ssh_rc)."
    warn "If the key needs SSO, authorize it on https://github.com/settings/keys and retry: ssh -T git@github.com"
  fi
fi

# --- summary ---------------------------------------------------------------

cat <<EOF

Rotation $N complete.
  authentication key  $AUTH_KEY
  signing key         $SIGN_KEY (FIDO app $APP)
  ssh config          github.com -> $(basename "$AUTH_KEY")
  git signingKey      $SIGNING_KEY_REF
  allowed signers     $GIT_EMAIL

Old keys were left in place: old commits still verify against their entries in
allowed_signers, and the old auth key remains on GitHub until you remove it at
https://github.com/settings/keys.
EOF
