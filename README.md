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
| `claude-sync-theme` | Script + launchd plist to sync Claude Code's theme with macOS appearance |

## Usage

### Already set up, just want to re-stow

```bash
./install.sh
```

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
