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

# gh のアカウントをフォルダで固定する。~/factbase 以下は ryotamurakami2fb、
# それ以外は ryota-murakami（~/.config/gh）。gh auth switch は不要。
# fish 側は conf.d/31-gh-account.fish。
_gh_account_by_dir() {
	if [[ "${PWD:A}/" == "$HOME/factbase/"* ]]; then
		export GH_CONFIG_DIR="$HOME/.config/gh-factbase"
	elif [[ "$GH_CONFIG_DIR" == "$HOME/.config/gh-factbase" ]]; then
		unset GH_CONFIG_DIR
	fi
}
typeset -ga chpwd_functions
chpwd_functions+=(_gh_account_by_dir)
_gh_account_by_dir

# Claude Code の Bash tool だけ、bash と同じく、一致しない * をそのまま渡す。
# zsh の標準では、その命令が "no matches found" で実行されずに終わる。
[[ -n "$CLAUDECODE" ]] && setopt no_nomatch
