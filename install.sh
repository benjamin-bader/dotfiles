#!/usr/bin/env zsh
# Stow all packages in this repo.
# Usage: ./install.sh

set -euo pipefail
cd "$(dirname "$0")"

packages=(*/(:t))

if (( ${#packages} == 0 )); then
  echo "No packages found."
  exit 0
fi

stow --target="$HOME" "${packages[@]}"
echo "Stowed: ${packages[*]}"
