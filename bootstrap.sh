#!/usr/bin/env zsh
# Bootstrap a fresh macOS machine from a dotfiles clone.
# Usage: ./bootstrap.sh

set -euo pipefail
cd "$(dirname "$0")"

# Xcode CLI tools (needed by Homebrew and git)
if ! xcode-select -p &>/dev/null; then
  echo "Installing Xcode CLI tools..."
  xcode-select --install
  echo "Re-run this script after the install completes."
  exit 0
fi

# Homebrew
if ! command -v brew &>/dev/null; then
  echo "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  eval "$(/opt/homebrew/bin/brew shellenv zsh)"
fi

# Brew dependencies
echo "Installing brew dependencies..."
brew bundle --file=Brewfile

# Claude Code
if ! command -v claude &>/dev/null; then
  echo "Installing Claude Code..."
  curl -fsSL https://claude.ai/install.sh | sh
fi

# Stow all packages
echo "Stowing dotfiles..."
./install.sh

echo "Done! Open a new shell to pick up changes."
