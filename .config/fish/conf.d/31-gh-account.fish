# gh のアカウントをフォルダで固定する。~/factbase 以下は ryotamurakami2fb、
# それ以外は ryota-murakami（~/.config/gh）。gh auth switch は不要。
# zsh 側は .zshenv の _gh_account_by_dir。
function __gh_account_by_dir --on-variable PWD
    if string match -q -- "$HOME/factbase/*" (realpath $PWD)/
        set -gx GH_CONFIG_DIR $HOME/.config/gh-factbase
    else if test "$GH_CONFIG_DIR" = "$HOME/.config/gh-factbase"
        set -e GH_CONFIG_DIR
    end
end
__gh_account_by_dir
