#!/usr/bin/env zsh
# Stow all packages in this repo.
# Usage: ./install.sh

set -euo pipefail
cd "$(dirname "$0")"

GREEN='\033[0;32m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

packages=(*/(:t))

if (( ${#packages} == 0 )); then
  echo "${DIM}No packages found.${RESET}"
  exit 0
fi

stow --target="$HOME" "${packages[@]}"

for pkg in "${packages[@]}"; do
  echo "  ${GREEN}✔${RESET} ${pkg}"
done
echo "\n  ${BOLD}${CYAN}📦 ${#packages} packages stowed${RESET}"
