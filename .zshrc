# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:/usr/local/bin:$PATH

# User configuration

# export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
# if [[ -n $SSH_CONNECTION ]]; then
#   export EDITOR='vim'
# else
#   export EDITOR='mvim'
# fi

# Compilation flags
# export ARCHFLAGS="-arch x86_64"

# Aliases
alias zshconfig="mate ~/.zshrc"
alias c="clear"
alias chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --guest"
alias clone="cd ~/clone"
alias dotfiles="cd ~/dotfiles"
alias exp="cd ~/react-experimental-workspace"
alias fork="cd ~/fork"
alias geek="cd ~/laststance/geek-infiltration"
alias home="cd ~"
alias last="cd ~/laststance"
alias lf="perl -pe 's/n/nn/g'"
alias npbp="npm outdated | grep -v Package | awk '{print \$1}' | xargs -I% npm install --force %@latest"
alias nsx="cd ~/nsx"
alias pr="~/pr"
alias repo="cd ~/repository"
alias utils="cd ~/utils"
alias v8="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --auto-open-devtools-for-tabs --incognito --unsafely-disable-devtools-self-xss-warnings"
alias vi="/usr/bin/vim"
alias vscode-conf-dir="cd $HOME/Library/Application Support/Code/User"
alias wanip="curl https://ipinfo.io/ip"

# =============================================================================
# SHARED PATH CONFIGURATION (synchronized with .bash_profile and fish config.fish)
# =============================================================================
[ -r ~/.path ] && source ~/.path

# =============================================================================
# SHARED FUNCTIONS (synchronized with .bashrc and fish functions/)
# =============================================================================
[ -r ~/.functions ] && source ~/.functions

# =============================================================================
# SOCKET FIREWALL ALIASES (synchronized with fish conf.d/21-sfw.fish)
# =============================================================================
[ -r ~/.aliases-sfw ] && source ~/.aliases-sfw

# Fish shellから移植された環境変数
export LSCOLORS="CxGxBxDxCxEgEdxbxgxcxd"
export EZA_COLORS="di=1;32"
export LESS="-R"

# FZF設定（Fish shellから移植）
export FZF_DEFAULT_COMMAND="fd --hidden --strip-cwd-prefix --exclude .git"
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND="fd --type=d --hidden --strip-cwd-prefix --exclude .git"

# Enabile autocomplete
autoload -U compinit; compinit

[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh

# ツール初期化（Fish shellから移植）
eval "$(direnv hook zsh)"
eval "$(zoxide init zsh)"

[[ "$TERM_PROGRAM" == "kiro" ]] && . "$(kiro --locate-shell-integration-path zsh)"

# source ~/.safe-chain/scripts/init-posix.sh # Safe-chain Zsh initialization script

# Vite+ bin (https://viteplus.dev)
. "$HOME/.vite-plus/env"

# 1Password Shell Plugins: doctl reads its DigitalOcean token from 1Password (Touch ID) instead of a saved config
[ -f ~/.config/op/plugins.sh ] && source ~/.config/op/plugins.sh

# Load the local 21st MCP credential.
[[ ! -r "$HOME/.config/21st/credentials.zsh" ]] || source "$HOME/.config/21st/credentials.zsh"
