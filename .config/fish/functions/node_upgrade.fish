# Preview a Vite+ Node.js upgrade. Run node_upgrade --apply to migrate and prune.
# The helper prints only a verified version on stdout, even when cleanup is pending.
function node_upgrade --description 'Keep one Vite+ Node.js runtime (default major 24)'
    argparse -x apply,dry-run h/help a/apply n/dry-run m/major= -- $argv
    or return 2

    if set -q _flag_help
        echo 'Usage: node_upgrade [--major 24] [--dry-run | --apply]'
        echo 'Preview by default. --apply upgrades globals, updates services and MCP, and removes unused Vite+ Node.js versions.'
        echo 'Fish will use this version even in projects with their own Node.js pins.'
        return 0
    end
    if test (count $argv) -ne 0
        echo 'Unexpected arguments. See node_upgrade --help.' >&2
        return 2
    end

    set -l options
    if set -q _flag_major
        set -a options --major "$_flag_major"
    end
    if set -q _flag_apply
        set -a options --apply
    end

    set -l target (command python3 -I (status dirname)/node_upgrade/upgrade.py $options)
    set -l result $status
    # Vite+ reads VP_NODE_VERSION before project pins. Also replace an inherited shell override.
    if set -q _flag_apply; and test (count $target) -eq 1; and string match -qr '^[0-9]+\.[0-9]+\.[0-9]+$' -- "$target"
        set -Ux VP_NODE_VERSION "$target"
        if set -qg VP_NODE_VERSION
            set -gx VP_NODE_VERSION "$target"
        end
    end
    return $result
end
