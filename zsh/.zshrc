# together completions
fpath=(/Users/bbader/.zsh/completions $fpath)

# Claude Code, and others
export PATH="$HOME/.local/bin:$PATH"

# Homebrew
eval "$(/opt/homebrew/bin/brew shellenv zsh)"

export PATH="$(brew --prefix)/bin:$(brew --prefix)/sbin:$PATH"

# SSH Agent
# Normally we'd eval "$($(brew --prefix)/bin/ssh-agent -s)" but we have something *better* -
# a launchd agent that starts the ssh-agent and keeps it alive.
export SSH_AUTH_SOCK="$HOME/.ssh/agent.sock"

# Mise
eval "$(mise activate zsh)"

# Starship (terminal prompt)
eval "$(starship init zsh)"

alias vim=nvim

# Don't make me use nano anymore please
export EDITOR=nvim

# k9s can open shells to nodes!
export K9S_FEATURE_GATE_NODE_SHELL=true

# fzf bindings
source <(fzf --zsh)

# rbenv
eval "$(rbenv init - zsh)"

# flutter
export FLUTTER_HOME="$HOME/opt/flutter"
export PATH="$FLUTTER_HOME/bin:$PATH"

# Git, etc completions
if type brew &>/dev/null; then
  FPATH=$(brew --prefix)/share/zsh-completions:$FPATH

  autoload -Uz compinit
  compinit
fi

# Git aliases
alias gap="git add -p"
alias gb="git branch"
alias gd="git diff"
alias gdc="git diff --cached"
alias gra="git rebase --abort"
alias grc="git rebase --continue"
alias gri="git rebase --interactive"
alias gs="git status"

# Correct common git typos where the space lands in the wrong place,
# e.g. "gitp ull" / "gi tpull" / "gitpull" -> "git pull". Falls through
# to any pre-existing command_not_found_handler (e.g. brew's) otherwise.
if (( $+functions[command_not_found_handler] )) && (( ! $+functions[_prev_command_not_found_handler] )); then
  functions[_prev_command_not_found_handler]=$functions[command_not_found_handler]
fi

command_not_found_handler() {
  if (( $# >= 2 )); then
    local joined="$1$2"
    if [[ "$joined" == git?* ]]; then
      local sub="${joined#git}"
      shift 2
      print -u2 "zsh: correcting to: git $sub $*"
      git "$sub" "$@"
      return $?
    fi
  elif (( $# == 1 )) && [[ "$1" == git?* ]]; then
    local sub="${1#git}"
    print -u2 "zsh: correcting to: git $sub"
    git "$sub"
    return $?
  fi
  if (( $+functions[_prev_command_not_found_handler] )); then
    _prev_command_not_found_handler "$@"
    return $?
  fi
  print -u2 "zsh: command not found: $1"
  return 127
}

# Go stuff
export GOPATH="$HOME/go"
export GOBIN="$GOPATH/bin"
export PATH="$PATH:$GOBIN"

# pnpm
export PNPM_HOME="$HOME/Library/pnpm"
case ":$PATH:" in
  *":$PNPM_HOME:"*) ;;
  *) export PATH="$PNPM_HOME:$PATH" ;;
esac
# pnpm end

# pb utils
pbd() {
  pbpaste | base64 -D
}

pbdc() {
  pbd | pbcopy
}

if [ -f ~/.zsh_tenantctl ]; then
  source ~/.zsh_tenantctl
fi

if [ -f ~/.profile_creds ]; then
  source ~/.profile_creds
fi

# rust
if [ -f ~/.cargo/env ]; then
  source ~/.cargo/env
fi

