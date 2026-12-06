# =============================================================================
# sync_claude_skill_name_only - Sync Claude Code skills into name-only overrides
# =============================================================================
#
# DESCRIPTION:
#   Synchronizes ~/.claude/settings.json skillOverrides with the user skills
#   and commands that actually exist under ~/.claude. New skills are added as
#   "name-only", and stale "name-only" entries for deleted skills are removed.
#
# USAGE:
#   sync_claude_skill_name_only                         # dry run
#   sync_claude_skill_name_only --apply                 # write settings.json
#   sync_claude_skill_name_only --apply --keep doctor   # keep bundled entry
#
# NOTES:
#   This is a fish wrapper for the tested sync.py shipped with the
#   claude-skill-name-only skill in laststance/skills.
#
# RELATED:
#   - https://github.com/laststance/skills/tree/main/skills/claude-skill-name-only
#
# =============================================================================
function sync_claude_skill_name_only --description "Sync Claude Code skills/commands with name-only skillOverrides"
    set -l sync_script "$HOME/.claude/skills/claude-skill-name-only/scripts/sync.py"

    # Fall back to the local laststance/skills checkout when not installed under ~/.claude.
    if not test -f $sync_script
        set sync_script "$HOME/laststance/skills/skills/claude-skill-name-only/scripts/sync.py"
    end

    if not test -f $sync_script
        echo "sync_claude_skill_name_only: sync.py not found" >&2
        return 1
    end

    command python3 -I $sync_script $argv
end
