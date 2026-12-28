set -g fish_greeting
# With an empty data folder fish imports ~/.bash_history, and then shows old commands as grey suggestions.
set -g fish_history ''
set -g fish_autosuggestion_enabled 0
function fish_prompt
    set_color green; echo -n (prompt_pwd); set_color normal; echo -n ' $ '
end
# Claude Code without your settings, memory, plugins or MCP servers, and without e-mail or organization on screen.
# No Bash tool: its output prints full paths, and the demo gets longer.
function claude
    IS_DEMO=1 CLAUDE_CODE_DISABLE_CLAUDE_MDS=1 CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1 \
        CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION=false ENABLE_CLAUDEAI_MCP_SERVERS=false DISABLE_AUTOUPDATER=1 \
        command claude --setting-sources project --strict-mcp-config --disable-slash-commands --tools Read,Write,Edit \
        --permission-mode acceptEdits --model sonnet --effort low --settings '{"spinnerTipsEnabled":false}' $argv
end
