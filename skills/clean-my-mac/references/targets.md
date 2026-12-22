# Targets

Check, then delete with the command shown. "Ask" means the data cannot be fetched again, or costs real time to rebuild.

| Target | Check first | Delete with | Watch out |
|---|---|---|---|
| macOS VMs (`~/.lume`, Cua) | `lume ls`, `cua sb ls`, last write of `disk.img`; another agent session may use the VM | Cua `delete_space`; `cua sb checkpoints rm <name>` for a checkpoint; `lume delete <name>` for the rest | Ask. Keep the base image that new VMs are cloned from |
| Docker / OrbStack | `docker ps -a`, `docker system df` | `docker image prune -a -f`, `docker builder prune -a -f` | Ask: local images need a rebuild. Never prune volumes |
| npm | no running install | `command npm cache clean --force` | Leaves `~/.npm/_npx`, which running MCP servers may use |
| pnpm store | `pnpm --version` and `pnpm store path` match the store you mean | `command pnpm store prune`, run once per store version, from a repo that pins that pnpm | When `node_modules` are APFS clones, prune can empty the store; the next install downloads again |
| uv | `ps` for `uvx` processes and `~/.cache/uv/archive-v0` paths | `uv cache prune` | Removes cached environments. Skip while a `uvx` MCP server runs. Never `--force` |
| Homebrew | no running `brew` | `brew cleanup`; for downloads, empty `~/Library/Caches/Homebrew/downloads` | `brew cleanup -s --prune=all` also deletes logs |
| Playwright browsers | revisions in `browsers.json` of each path listed in `ms-playwright/.links/` | delete only revisions no install wants | `ms-playwright/daemon` holds browser profiles with sign-ins: ask |
| JetBrains | versions of the installed IDEs | settings folders of older versions in `~/Library/Application Support/JetBrains` | Caches rebuild, but indexing takes time |
| Simulators | `xcrun simctl list runtimes` | `xcrun simctl delete unavailable` | With no runtime installed, this deletes every device and its app data: ask |
| Git worktrees | `git status --porcelain`, `git log HEAD --not --remotes`, `gh pr list --head <branch>` | `git worktree remove` | Ask before `--force`: it drops uncommitted files |
| Model caches, agent scratch folders | list everything that is not a model or raw output | delete only the models or raw output | Scripts, data and notes often sit beside them |
| Review or QA records | sizes by file type | delete images, videos and traces | Keep text: decisions, todos, logs |
| Videos, Downloads | names and dates | exact name pattern, never the folder | Ask |
| `code_sign_clone` in `/private/var/folders` | Chrome is running | leave it | APFS clones, so deleting frees almost nothing |

## Small leftovers

- `~/Library/Preferences/<Suite>.<UUID>.plist`: tests that call `UserDefaults(suiteName:)` without cleanup leave one file per run. There can be thousands.
- Match app data to installed apps by bundle ID, not by name. Command-line tools keep data in `~/Library/Application Support` too, so check `command -v` before you call a folder unused.
- Empty `{}` plists in `~/Library/LaunchAgents` can be placeholders an updater wrote on purpose. Keep them.
- `Singleton*` links in Electron and Chrome profiles look broken while the app runs. Keep them.
- Leave `com.apple.*`, `~/Library/Application Scripts` and `~/Library/Containers` to macOS.
