#!/usr/local/bin/fish
# =============================================================================
# Fish Shell Configuration
# =============================================================================
#
# This is a minimal config.fish file. All configurations are modularized:
#
# conf.d/
#   00-env.fish     - Environment variables
#   10-path.fish    - PATH configurations
#   20-aliases.fish - Shell aliases
#   30-tools.fish   - Tool initializations (zoxide, etc.)
#   40-lazy.fish    - Lazy loading configurations
#   rustup.fish     - Rust toolchain (auto-generated)
#
# functions/
#   - Individual function files are auto-loaded by fish
#   - Each function is in its own file (e.g., awsdir.fish, genpasswd.fish)
#
# Note: Fish automatically sources conf.d/*.fish and auto-loads functions/
# =============================================================================


# Added by OrbStack: command-line tools and integration
# This won't be added again if you remove it.
source ~/.orbstack/shell/init2.fish 2>/dev/null || :

fish_add_path -gm /Users/ryotamurakami/go/bin


# The next line updates PATH for the Google Cloud SDK.
if [ -f '/Users/ryotamurakami/Downloads/google-cloud-sdk/path.fish.inc' ]; . '/Users/ryotamurakami/Downloads/google-cloud-sdk/path.fish.inc'; end

# Rust/Cargo
fish_add_path ~/.cargo/bin

# Added by Devin
fish_add_path /Users/ryotamurakami/.codeium/windsurf/bin

# Keep Homebrew's dependency-only Node out of fish even when inherited.
set -gx PATH (string match -v /opt/homebrew/opt/node/bin $PATH)

# Homebrew: disable interactive confirmation on upgrade/install prompts.
set -Ux HOMEBREW_NO_ASK 1

# Ensure ~/.local/bin is on PATH
fish_add_path "$HOME/.local/bin"

# OpenClaw Completion
test -f "/Users/ryotamurakami/.openclaw/completions/openclaw.fish"; and source "/Users/ryotamurakami/.openclaw/completions/openclaw.fish"

# 1Password Shell Plugins: doctl reads its DigitalOcean token from 1Password (Touch ID) instead of a saved config
test -f ~/.config/op/plugins.sh; and source ~/.config/op/plugins.sh

# >>> move-project >>>
if status is-interactive
    set -l move_project_root (command claude plugin list --json | python3 -Ic '
import json, sys
print(next((p["installPath"] for p in json.load(sys.stdin)
            if p["id"] == "move-project@laststance" and p["scope"] == "user" and p["enabled"]), ""))')
    if test -n "$move_project_root"; and test -r "$move_project_root/shell/claude.fish"
        source "$move_project_root/shell/claude.fish"
    end
end
# <<< move-project <<<

# conf.d より後に評価されるこの位置で最終順序を固定する
source "$HOME/.vite-plus/env.fish"
