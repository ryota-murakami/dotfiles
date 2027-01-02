# =============================================================================
# cleanup_home - Delete leftover dirs and files under ~
# =============================================================================
#
# DESCRIPTION:
#   Removes a fixed list of scratch dirs, generated images, caches, and
#   abandoned tool config dirs from $HOME. Most targets are direct children
#   of $HOME. ~/.npm/_cacache and ~/.mcp-auth/mcp-remote-0.* are nested.
#   Missing entries are skipped. Re-running is safe.
#
# USAGE:
#   cleanup_home
#
# WHEN TO USE:
#   After trying a tool or agent that left a dot-dir or scratch folder
#   in $HOME and that tool is no longer in use. Run by hand; nothing calls it.
#
# NOTE:
#   Deletes at once with rm -rf: no prompt, no Trash.
#   ~/.mcp-auth/mcp-remote-v1 (current OAuth tokens) and ~/.npm/_npx stay.
#
# =============================================================================
function cleanup_home --description "Delete leftover scratch dirs, caches and abandoned tool dirs under ~"
    # Fixed allowlist. Paths are relative to $HOME.
    set -l targets \
        qa \
        qa-scratch \
        autoki-media \
        autoki-x-avatar-400.png \
        autoki-x-header-1500x500.png \
        ml \
        logs \
        intelephense \
        gitbox-backups \
        .tabnine \
        .tart \
        .trae \
        .tinycloud \
        .aider-desk \
        .adal \
        .bob \
        .storybook \
        .yarn \
        .zcode \
        .omp \
        .ona \
        .openhands \
        .pi \
        .pochi \
        .portless \
        .qoder \
        .qoder-cn \
        .qwen \
        .reasonix \
        .redhat \
        .roo \
        .rovodev \
        .sage \
        .snowflake \
        .kiro \
        .voiceos-claude \
        .tig_history \
        .smart-whisper \
        .opencodereview \
        .openclaw.update-captures \
        .pencil \
        .sentry \
        .codeown \
        .finicky.js \
        .emulator_console_auth_token \
        .crit \
        .cline \
        .android \
        .claude.json.backup \
        .electron-gyp \
        .expo \
        .maestro \
        .next-devtools-mcp \
        .nx \
        .clean-my-mac \
        .kube \
        .bundle \
        .pnpm-state \
        .gnupg \
        .shell-ai \
        .npm/_cacache \
        .matplotlib

    # Old per-version mcp-remote stores. mcp-remote-v1 is live and does not match.
    for old_store in $HOME/.mcp-auth/mcp-remote-0.*
        set -a targets (string replace -- "$HOME/" "" $old_store)
    end

    set -l removed 0
    set -l absent 0
    set -l failed 0

    # One exact path under $HOME per name. No nested search.
    for name in $targets
        # Refuse empty, absolute, "." and ".." paths so rm stays inside $HOME.
        if test -z "$name"
            or string match -q -r '^/|/$|(^|/)\.\.?(/|$)' -- $name
            echo "cleanup_home: refusing unsafe name: $name" >&2
            return 1
        end

        set -l path "$HOME/$name"

        # -L keeps a dangling symlink in scope; -e alone would miss it.
        if test -e $path -o -L $path
            command rm -rf -- $path
            if test -e $path -o -L $path
                echo "failed  $path" >&2
                set failed (math $failed + 1)
            else
                echo "removed $path"
                set removed (math $removed + 1)
            end
        else
            echo "absent  $path"
            set absent (math $absent + 1)
        end
    end

    echo "cleanup_home: removed $removed, absent $absent, failed $failed"
    if test $failed -gt 0
        return 1
    end
end
