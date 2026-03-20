#!/usr/bin/env zsh
# Bootstrap a fresh macOS machine from a dotfiles clone.
# Usage: ./bootstrap.sh

set -euo pipefail
cd "$(dirname "$0")"

BOLD='\033[1m'
DIM='\033[2m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[0;33m'
RESET='\033[0m'

step() { echo "\n${CYAN}▸${RESET} ${BOLD}$1${RESET}" }
ok()   { echo "  ${GREEN}✔${RESET} $1" }
skip() { echo "  ${DIM}⏭ $1${RESET}" }

echo ""
echo "${BOLD}  ┌───────────────────────────────────┐${RESET}"
echo "${BOLD}  │   ${CYAN}🏠 dotfiles bootstrap${RESET}${BOLD}           │${RESET}"
echo "${BOLD}  │${RESET}   Making this Mac feel like home  ${BOLD}│${RESET}"
echo "${BOLD}  └───────────────────────────────────┘${RESET}"

# Xcode CLI tools (needed by Homebrew and git)
step "Xcode CLI tools"
if ! xcode-select -p &>/dev/null; then
  xcode-select --install
  echo "\n  ${YELLOW}⚠${RESET}  Xcode tools are installing — re-run this script when done."
  exit 0
else
  skip "Already installed"
fi

# Homebrew
step "Homebrew"
if ! command -v brew &>/dev/null; then
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  eval "$(/opt/homebrew/bin/brew shellenv zsh)"
  ok "Installed"
else
  skip "Already installed"
fi

# Brew dependencies
step "Brew dependencies"
brew bundle --file=Brewfile
ok "All packages installed"

# Claude Code
step "Claude Code"
if ! command -v claude &>/dev/null; then
  curl -fsSL https://claude.ai/install.sh | sh
  ok "Installed"
else
  skip "Already installed"
fi

# Stow all packages
step "Stowing dotfiles"
./install.sh

fireworks() {
  local HEIGHT=9
  local WIDTH=45

  # Each frame is HEIGHT lines, separated by entries in the array.
  # We store all lines for a frame as a single newline-delimited string.
  local frames=(
    # Frame 1: empty
    "$(printf '%0.s\n' {1..9})"

    # Frame 2: single spark rising
    "$(cat <<'FRAME'







                     .
                     |
FRAME
)"

    # Frame 3: spark higher
    "$(cat <<'FRAME'





                     .
                     |


FRAME
)"

    # Frame 4: spark near top
    "$(cat <<'FRAME'



                     .
                     |




FRAME
)"

    # Frame 5: small burst
    "$(cat <<'FRAME'


                     *
                    *|*
                     *




FRAME
)"

    # Frame 6: medium burst
    "$(cat <<'FRAME'

                    \|/
                  -- * --
                    /|\





FRAME
)"

    # Frame 7: full burst + second spark rising
    "$(cat <<'FRAME'
                   ' | '
                 ' \\   / '
                --   *   --
                 ' /   \\ '
                   ' | '


                              .
                              |
FRAME
)"

    # Frame 8: fading + second spark rising
    "$(cat <<'FRAME'
                  .  .  .
                .         .
               .     .     .
                .         .
                  .  .  .

                              .
                              |

FRAME
)"

    # Frame 9: faded + second burst
    "$(cat <<'FRAME'

                  .     .
                     .
                  .     .

                             *
                            *|*
                             *

FRAME
)"

    # Frame 10: gone + second full burst
    "$(cat <<'FRAME'




                            ' | '
                          ' \\   / '
                         --   *   --
                          ' /   \\ '
                            ' | '
FRAME
)"

    # Frame 11: second fading + third spark
    "$(cat <<'FRAME'




                           .  .  .
                         .         .
          .             .     .     .
          |              .         .
                           .  .  .
FRAME
)"

    # Frame 12: third burst
    "$(cat <<'FRAME'





          .
         *|*                  .
          *

FRAME
)"

    # Frame 13: third full burst
    "$(cat <<'FRAME'




        ' | '
      ' \\   / '
     --   *   --
      ' /   \\ '
        ' | '
FRAME
)"

    # Frame 14: all fading
    "$(cat <<'FRAME'




       .  .  .
     .         .
    .     .     .
     .         .
       .  .  .
FRAME
)"

    # Frame 15: sparkles
    "$(cat <<'FRAME'


                  .                .

                         .
     .         .
                     .              .
          .
                            .
FRAME
)"

    # Frame 16: empty
    "$(printf '%0.s\n' {1..9})"
  )

  tput civis  # hide cursor

  # Print blank lines to reserve space
  for i in {1..$HEIGHT}; do echo ""; done

  for frame in "${frames[@]}"; do
    # Move cursor up HEIGHT lines
    printf "\033[${HEIGHT}A"
    # Split frame into lines, pad or truncate to exactly HEIGHT lines
    local -a lines=("${(@f)frame}")
    for i in {1..$HEIGHT}; do
      printf "  ${YELLOW}%-${WIDTH}s${RESET}\n" "${lines[$i]:-}"
    done
    sleep 0.1
  done

  # Move back up and clear the animation area
  printf "\033[${HEIGHT}A"
  for i in {1..$HEIGHT}; do
    printf "%-$(( WIDTH + 2 ))s\n" ""
  done
  printf "\033[${HEIGHT}A"

  tput cnorm  # show cursor
}

fireworks

echo ""
echo "  ${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo "  ${GREEN}🎉 All done!${RESET} Open a new shell to"
echo "  pick up your fresh config. ${GREEN}Welcome home!${RESET}"
echo "  ${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo ""

while true; do
  fireworks
  sleep 5
done
