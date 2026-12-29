# ツール設定（Fish shellから移植）
export BUN_INSTALL="$HOME/.bun"

# Cargo環境設定
. "$HOME/.cargo/env"

# Vite+ bin (https://viteplus.dev)
. "$HOME/.vite-plus/env"

# Add ~/.local/bin to PATH so commands there (openclaw, claude, etc.) can run.
# Interactive shells get it from ~/.path; this covers scripts and `zsh -c`.
case ":$PATH:" in
	*":$HOME/.local/bin:"*) ;;
	*) export PATH="$PATH:$HOME/.local/bin" ;;
esac

# Words starting with "=" (e.g. echo ======) stay literal instead of expanding to a command path.
setopt NO_EQUALS
