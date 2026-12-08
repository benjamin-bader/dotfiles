# dotfiles

My macOS dotfiles, managed with [GNU Stow](https://www.gnu.org/software/stow/).

## Quick Start

On a fresh machine:

```bash
git clone git@personal.github.com:benjamin-bader/dotfiles.git ~/Development/dotfiles
cd ~/Development/dotfiles
./bootstrap.sh
```

This installs Xcode CLI tools, Homebrew, brew dependencies, and stows all packages into `$HOME`.

## What's Included

| Package | Contents |
|---|---|
| `zsh` | `.zshrc` — shell config, aliases, tool initialization |
| `git` | `.gitconfig`, plus `.gitconfig-work` included conditionally for `togethercomputer`/`togethersecured` remotes (work identity and SSH commit signing), and `git-ssh-keygen-notify` for signing notifications |
| `ghostty` | Ghostty terminal config |
| `ssh` | `ssh-agent` launchd jobs — the agent itself, a restart-on-openssh-upgrade job, and a socket-level watchdog — plus `allowed_signers` for verifying SSH-signed commits and `rotate-github-keys.sh` |
| `claude` | Claude Code `settings.json` |

## Usage

### Already set up, just want to re-stow

```bash
./install.sh
```

### Git SSH signing notifications

`git/.local/bin/git-ssh-keygen-notify` is installed as `gpg.ssh.program` in
`.gitconfig-work`, so Git invokes it instead of `ssh-keygen` for SSH signing. On
`-Y sign` it notifies, then execs Homebrew's `ssh-keygen` unchanged. Verification
operations pass through silently.

On Ghostty it uses `terminal-notifier`, so the banner appears even while the
terminal surface is focused (Ghostty suppresses OSC 9/777 notifications for a
focused surface). Clicking the banner runs Ghostty's AppleScript `focus` command
for the terminal whose tty owns the git process. Other terminals fall back to an
OSC 9/777 notification written to the nearest ancestor pty. No `osascript`
notification is used.

Because the trigger is the actual signing operation rather than a predicted git
command, it covers Claude Code, shells, IDEs, rebases, cherry-picks, and tags
alike. The process-tree walk goes all the way to PID 1, so deeper shells and
wrappers still resolve to the owning terminal.

**If notifications go silent, check macOS notification permission for
`terminal-notifier`** (and for Ghostty when using the OSC fallback). A revoked
permission is indistinguishable from a broken notification path. `cmd+shift+,`
(`reload_config`) is a quick independent Ghostty check, since Ghostty notifies
on config reload by default.

Two things this package deliberately does *not* do. `~/.claude/hooks/nono-hook.sh`
is referenced by `settings.json` but isn't tracked: nono installs it itself for
the claude-code profile, and it no-ops unless `$NONO_CAP_FILE` is set, so a
missing copy is harmless. And `settings.json` is rewritten by Claude Code itself
— changing the theme or effort level will turn up as a diff here.

### Rotating GitHub SSH keys

`ssh/.ssh/rotate-github-keys.sh` rotates the `github.com` authentication key and
the YubiKey-resident signing key in one pass:

```bash
~/.ssh/rotate-github-keys.sh
```

It generates `~/.ssh/id_gh<N>` (ed25519, passphrase) and
`~/.ssh/id_github_sk_<N>` (ed25519-sk, resident, FIDO app `ssh:github<N>`), points
the `Host github.com` block at the new auth key, appends the signing key to
`allowed_signers`, and updates `user.signingKey` in both git configs. `N` is one
past the highest `id_gh*`/`id_github_sk*` number in `~/.ssh`, and
`personal.github.com` is left alone.

With the default options it also adds both public keys to the work GitHub account
(`bendb-togetherai`) and opens the SSH key settings page for SSO authorization.
Adding a signing key needs the `admin:ssh_signing_key` token scope; the script
offers to switch accounts, run `gh auth refresh`, and switch back. Use
`--no-github` for a local-only rotation, or `--help` for the rest.

Old keys are left in place: old commits still verify through their existing
`allowed_signers` entries, and the old auth key stays on GitHub until you remove
it.

### launchd agents

The `ssh` package is currently the only one that ships launch agents:
`com.homebrew.ssh-agent`, which runs Homebrew's `ssh-agent` on a fixed socket at
`~/.ssh/agent.sock`; `com.homebrew.ssh-agent-restart`, which restarts it when
Homebrew's openssh binaries change; and `com.ben.ssh-agent-watchdog`, which
alerts when the agent's socket dies or the agent restarts empty.

#### The ssh-agent restart job

**Why it exists.** A running `ssh-agent` keeps its own binary in memory but loads
`ssh-sk-helper` from disk. After `brew upgrade openssh` the two no longer match
and every FIDO (`-sk`) signature fails with "agent refused operation" until the
agent is restarted. Apple's built-in launchd agent cannot drive an `-sk` key at
all — it ships no `ssh-sk-helper` — which is why the Homebrew agent is used here.

**Why it is guarded.** The job is triggered by `WatchPaths` on
`/opt/homebrew/Cellar/openssh`, and that fires on *any* event under that path —
Spotlight indexing, `brew cleanup`, even a metadata-only touch — not only on an
upgrade. Acting on the event alone restarted healthy agents, which costs a
hardware-key touch and can cut an in-flight signature in half, itself a way to
produce "agent refused operation". So the event is a hint only:
`ssh-agent-restart.sh` restarts the agent solely when the SHA-256 of `ssh-agent`
differs from the fingerprint that `ssh-agent.sh` recorded when the running agent
started. Spurious events are logged and otherwise do nothing.

Every decision is logged to `~/.ssh/agent-restart.log` — read that first if
signing misbehaves. `openssh unchanged (…)` means the job fired and correctly
did nothing; `openssh changed … restarting agent` means it acted.

To reload just this job after editing its plist:

```bash
launchctl bootout   gui/$(id -u)/com.homebrew.ssh-agent-restart
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.homebrew.ssh-agent-restart.plist
```

Editing `ssh-agent.sh` or `ssh-agent-restart.sh` needs no plist reload — launchd
reads the script at each run. A change to `ssh-agent.sh` takes effect the next
time the agent starts; applying it to the *already-running* agent means restarting
that agent, which drops its keys and costs one hardware-key touch.

Stowing only creates the symlink in `~/Library/LaunchAgents/`. launchd picks new
agents up at the next login — to load one now without logging out:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.homebrew.ssh-agent.plist
```

To unload:

```bash
launchctl bootout gui/$(id -u)/com.homebrew.ssh-agent
```

To restart after editing a plist *or the script it runs* — launchd caches the job
definition, so edits don't take effect until it's reloaded:

```bash
launchctl bootout   gui/$(id -u)/com.homebrew.ssh-agent
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.homebrew.ssh-agent.plist
```

To inspect:

```bash
launchctl list  com.homebrew.ssh-agent               # PID and last exit status
launchctl print gui/$(id -u)/com.homebrew.ssh-agent  # full job state, sockets, env
```

#### The ssh-agent watchdog

**Why it exists.** `KeepAlive` on the agent job restarts the *process*, but the
failure that actually happens is socket-level: `~/.ssh/agent.sock` goes dead
(`Connection refused`) or is hijacked by a stray second run of `ssh-agent.sh`
while launchd's process stays up. KeepAlive sees a healthy process and does
nothing; every SSH consumer fails anyway. First observed 2026-11-24 — ~90
minutes of dead auth with the agent "running".

**What it does.** Every 120s, `agent-watchdog.sh` probes the *socket*
(`ssh-add -l`) and acts only on transitions: `dead` (socket unreachable),
`empty` (agent alive, no keys), `ok`. Transitions append
`~/.ssh/agent-watchdog.log` and post a desktop notification; death entries also
capture the socket's `lsof` holders and a process snapshot, so the next
incident names its cause. Read the log first when SSH auth misbehaves.

The notification uses `osascript`, not the OSC 777 escape the `claude` package
prefers — a launchd job has no pty to write the sequence to, so Script Editor
attribution is the only option here.

Related hardening: `ssh-agent.sh` refuses to replace a live agent — if the
socket already answers, it exits 0 instead of deleting the socket from under
running clients. Only launchd should ever run that script; the guard makes
stray invocations (manual debugging, a second copy) harmless. If launchd spawns
it while a *foreign* live agent owns the socket, it exits 0 and KeepAlive
retries on its normal throttle — the watchdog alerts in the meantime.

Reload after editing the plist (script edits need none, as with the other jobs):

```bash
launchctl bootout   gui/$(id -u)/com.ben.ssh-agent-watchdog
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.ben.ssh-agent-watchdog.plist
```

Notes:

- **Anything a job invokes needs an absolute path.** launchd runs jobs with a minimal
  `PATH` (`/usr/bin:/bin:/usr/sbin:/sbin`), not your shell's. A bare command name that
  works interactively fails with `command not found` — silently, if the job sends
  stderr somewhere you never look. This killed an earlier theme-sync agent for
  ~15k consecutive runs before anyone read the log.
- `gui/$(id -u)` is the per-user GUI domain. Agents there run only while you're
  logged in, and share the session environment that `launchctl setenv` writes to.
- `launchctl load`/`unload` are the deprecated spellings of `bootstrap`/`bootout`.
  Most search results still show them; the modern forms give real error messages.
- `bootout` on a job that isn't loaded exits 3 (`No such process`) — harmless
  interactively, but it will trip `set -e` in a script.
- The ssh agent publishes `SSH_AUTH_SOCK` to the GUI session via `launchctl setenv`,
  so apps launched from the Dock or Spotlight find it. `.zshrc` exports the same path
  as a fallback for shells whose parent process predates the agent — existing terminal
  windows, tmux servers, and remote logins, none of which see the GUI session env.

### Adding a new package

Create a directory whose structure mirrors `$HOME`:

```
new-package/
└── .config/
    └── some-tool/
        └── config.toml
```

Then run `./install.sh` to symlink everything.

### Brew dependencies

Dependencies are declared in `Brewfile`. To install them:

```bash
brew bundle --file=Brewfile
```

Add new dependencies there rather than installing ad-hoc with `brew install`.
