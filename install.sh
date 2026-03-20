#!/usr/bin/env bash
# Stow all packages in this repo.
# Usage: ./install.sh

set -euo pipefail
cd "$(dirname "$0")"

packages=()
for dir in */; do
  packages+=("${dir%/}")
done

if [ ${#packages[@]} -eq 0 ]; then
  echo "No packages found."
  exit 0
fi

stow --target="$HOME" "${packages[@]}"
echo "Stowed: ${packages[*]}"
