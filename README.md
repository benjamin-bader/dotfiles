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
| `git` | `.gitconfig`, plus `.gitconfig-work` included conditionally for `togethercomputer`/`togethersecured` remotes (work identity and SSH commit signing) |
| `ghostty` | Ghostty terminal config |
| `ssh` | `ssh-agent` launchd jobs — the agent itself, a restart-on-openssh-upgrade job, and a socket-level watchdog — plus `allowed_signers` for verifying SSH-signed commits |
| `claude` | Claude Code `settings.json`, plus the `git-sign-notify.sh` hook that warns before a git command needing a hardware-key signature |

## Usage

### Already set up, just want to re-stow

```bash
./install.sh
```

### Claude Code signing notifications

`claude/.claude/hooks/git-sign-notify.sh` runs as a `PreToolUse`/`Bash` hook and
posts a desktop notification before Claude Code runs a git command that will ask
the YubiKey for a signature, so there's time to touch it. It fires on
`commit`/`revert`/`merge`/`cherry-pick`/`rebase` when `commit.gpgsign` is true
(and on `tag` when `tag.gpgsign` is), honors an explicit `-S`, and stays quiet on
`--no-gpg-sign` and in repos that don't sign — so it's silent in this repo, whose
personal remote doesn't match the work `includeIf`. It always exits 0 and can
never block a commit.

The notification is an OSC 777 escape sequence written to the pty of the `claude`
process that spawned the hook, not an `osascript` call. That matters twice over:
the sequence is bound to the terminal surface it came from, so clicking the
notification focuses *that tab*, whereas an `osascript` notification is
attributed to Script Editor and clicking one focuses Script Editor. Set
`GIT_SIGN_NOTIFY_MODE=osascript` (or `both`) to override.

**If notifications ever go silent, check the terminal's macOS notification
permission before suspecting the escape sequence.** The two are
indistinguishable from the outside — Ghostty parses the sequence and then posts
nothing at all. `cmd+shift+,` (`reload_config`) is the quick independent check,
since Ghostty notifies on config reload by default.

Two things this package deliberately does *not* do. `~/.claude/hooks/nono-hook.sh`
is referenced by `settings.json` but isn't tracked: nono installs it itself for
the claude-code profile, and it no-ops unless `$NONO_CAP_FILE` is set, so a
missing copy is harmless. And `settings.json` is rewritten by Claude Code itself
— changing the theme or effort level will turn up as a diff here.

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
