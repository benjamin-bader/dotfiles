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
| `ssh` | `ssh-agent` launchd job and its start script, plus `allowed_signers` for verifying SSH-signed commits |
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

The `ssh` package is currently the only one that ships a launch agent:
`com.homebrew.ssh-agent`, which runs Homebrew's `ssh-agent` on a fixed socket at
`~/.ssh/agent.sock`.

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
