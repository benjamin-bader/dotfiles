# Claude Code, and others
export PATH="$HOME/.local/bin:$PATH"

# Homebrew
eval "$(/opt/homebrew/bin/brew shellenv zsh)"

export PATH="$(brew --prefix)/bin:$(brew --prefix)/sbin:$PATH"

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
