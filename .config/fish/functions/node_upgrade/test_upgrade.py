"""Run with python3 -B test_upgrade.py. All configuration and processes are fixtures."""

import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest


class NodeUpgradeTests(unittest.TestCase):
    """Drive the real fish function with a private HOME and local CLI stand-ins."""

    def setUp(self):
        """Create a private Vite+ installation with both old and newer major versions."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        self.vp = self.home / ".vite-plus"
        self.bin = self.vp / "bin"
        self.bin.mkdir(parents=True)
        self.root = self.vp / "js_runtime/node"
        self.old = self.root / "24.9.0/bin/node"
        self.new = self.root / "24.10.0/bin/node"
        for path in (self.old, self.root / "26.1.0/bin/node"):
            path.parent.mkdir(parents=True)
            path.touch()
        self.calls = self.home / "calls"
        self.calls.touch()
        self.mcp = self.home / ".claude.json"
        self.mcp.write_text(json.dumps({"mcpServers": {"rea": {"command": str(self.old)},
                                                       "other": {"command": "/usr/local/bin/node"}}}))
        self.mcp.chmod(0o600)
        self.agent = self.home / "Library/LaunchAgents/io.example.plist"
        self.agent.parent.mkdir(parents=True)
        self.agent.write_bytes(plistlib.dumps({"Label": "io.example", "ProgramArguments": [str(self.old)]}))
        # Fail closed if the updater tries to run any unexpected management command.
        stub = self.bin / "stub"
        stub.write_text(r"""#!/bin/sh
set -eu
name=${0##*/}
echo "$name $*" >> "$HOME/calls"
case "$name $*" in
    'vp env list-remote node 24 --json')
        echo '{"node":[{"version":"24.10.0"},{"version":"24.9.0"},{"version":"26.1.0"}]}' ;;
    'vp env list node --json')
        echo '{"node":[{"version":"24.9.0"},{"version":"26.1.0"}]}' ;;
    'vp env install 24.10.0')
        mkdir -p "$VP_HOME/js_runtime/node/24.10.0/bin"
        cp "$0" "$VP_HOME/js_runtime/node/24.10.0/bin/node" ;;
    'node --version') echo v24.10.0 ;;
    'node '*'/npm/bin/npm-cli.js install --global --prefix '*)
        test "$5" = "$VP_HOME/js_runtime/node/24.10.0"
        test "$6" = "peky@0.0.39"
        mkdir -p "$5/lib/node_modules/peky"
        echo '{"name":"peky","version":"0.0.39"}' > "$5/lib/node_modules/peky/package.json"
        cp "$0" "$5/bin/peky" ;;
    'vp env on node') : ;;
    'vp env default 24.10.0') : ;;
    'vp list -g --json')
        if test -f "$HOME/updated"; then v=24.10.0; else v=24.9.0; fi
        printf '[{"name":"vercel","platform":{"node":"%s"}}]' "$v" ;;
    'vp update -g --reinstall-node-mismatch vercel')
        test "$VP_NODE_VERSION" = 24.10.0
        test "${FAIL_UPDATE:-}" != 1
        touch "$HOME/updated" ;;
    'node -p process.execPath') echo "$VP_HOME/js_runtime/node/$VP_NODE_VERSION/bin/node" ;;
    'launchctl print '*) echo "state = running" ;;
    'launchctl bootout '*) : ;;
    'launchctl bootstrap '*)
        if test "${FAIL_BOOTSTRAP:-}" = 1 && ! test -f "$HOME/retry"; then
            touch "$HOME/retry"; exit 5
        fi ;;
    'openclaw gateway install --force --runtime node --runtime-path '*)
        file="$HOME/Library/LaunchAgents/ai.openclaw.gateway.plist"
        sed 's/24\.9\.0/24.10.0/g' "$file" > "$file.new"
        mv "$file.new" "$file" ;;
    'openclaw gateway status --require-rpc --json') echo '{"rpc":{"ok":true}}' ;;
    'openclaw browser extension repair --json --dry-run')
        printf '{"registrations":[{"state":"owned","manifestPath":"chrome","nativeHostPath":"/host.js","launcherPath":"%s/launcher.sh"}]}' "$HOME" ;;
    'openclaw browser extension repair --json --from /host.js')
        echo "$VP_HOME/js_runtime/node/24.10.0/bin/node" > "$HOME/launcher.sh"
        echo '{"warnings":[]}' ;;
    'lsof -nP -t '*)
        if test "${BUSY:-}" = 1 && test "$3" = "$VP_HOME/js_runtime/node/24.9.0/bin/node"; then echo 321; else exit 1; fi ;;
    'vp env uninstall 24.9.0'|'vp env uninstall 26.1.0') rm "$VP_HOME/js_runtime/node/$3/bin/node" ;;
    *) echo "Unexpected command $name $*" >&2; exit 88 ;;
esac
""")
        stub.chmod(0o700)
        for name in ("vp", "node", "launchctl", "lsof", "openclaw"):
            (self.bin / name).symlink_to(stub)

    def invoke(self, *args, **env):
        """Run a new fish process without sourcing the user's startup files."""
        function = Path(__file__).resolve().parent.parent / "node_upgrade.fish"
        return subprocess.run(
            ["fish", "--no-config", "-c",
             'source "$argv[1]"; node_upgrade $argv[2..]; set -l code $status; '
             'echo "$VP_NODE_VERSION"; exit $code', str(function), *args],
            cwd=self.home, capture_output=True, text=True,
            env={"PATH": f'{self.bin}:{os.environ["PATH"]}', "HOME": str(self.home),
                 "XDG_CONFIG_HOME": str(self.home / ".config"), "VP_HOME": str(self.vp),
                 "VP_NODE_VERSION": "24.9.0", **env})

    def test_preview_leaves_default_and_consumers_unchanged(self):
        # Arrange
        original = self.mcp.read_bytes()
        # Act
        result = self.invoke()
        # Assert
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Preview Node.js 24.10.0", result.stderr)
        self.assertEqual(result.stdout.strip(), "24.9.0")
        self.assertEqual(self.mcp.read_bytes(), original)
        self.assertNotIn("vp env install", self.calls.read_text())
        self.assertNotIn("launchctl bootout", self.calls.read_text())
        self.assertTrue(self.old.exists())

    def test_latest_patch_reaches_fish_globals_mcp_and_launchd_before_removal(self):
        # Arrange
        (self.vp / "bins").mkdir()
        pin = self.vp / "bins/openclaw.json"
        pin.write_text('{"package":"openclaw","nodeVersion":"24.9.0","source":"vp"}')
        # Act
        result = self.invoke("--apply")
        # Assert
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "24.10.0")
        self.assertEqual(json.loads(pin.read_bytes())["nodeVersion"], "24.10.0")
        commands = json.loads(self.mcp.read_bytes())["mcpServers"]
        self.assertEqual(commands["rea"]["command"], str(self.new))
        self.assertEqual(commands["other"]["command"], "/usr/local/bin/node")
        self.assertEqual(self.mcp.stat().st_mode & 0o777, 0o600)
        self.assertEqual(plistlib.loads(self.agent.read_bytes())["ProgramArguments"], [str(self.new)])
        calls = self.calls.read_text()
        self.assertLess(calls.index("launchctl bootstrap"), calls.index("vp env uninstall"))
        self.assertFalse(self.old.exists())
        self.assertTrue(self.new.exists())

    def test_failed_package_upgrade_keeps_all_runtimes(self):
        # Arrange
        original = self.agent.read_bytes()
        # Act
        result = self.invoke("--apply", FAIL_UPDATE="1")
        # Assert
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.agent.read_bytes(), original)
        self.assertNotIn("vp env uninstall", self.calls.read_text())
        self.assertNotIn("vp env default", self.calls.read_text())

    def test_npm_command_keeps_its_package_version_and_gets_a_working_symlink(self):
        # Arrange
        package = self.root / "24.9.0/lib/node_modules/peky"
        package.mkdir(parents=True)
        (package / "package.json").write_text('{"name":"peky","version":"0.0.39"}')
        (self.bin / "peky").symlink_to(self.old.parent / "peky")
        # Act
        result = self.invoke("--apply")
        # Assert
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("peky@0.0.39", self.calls.read_text())
        self.assertTrue((self.bin / "peky").samefile(self.new.parent / "peky"))

    def test_failed_bootstrap_restores_the_loaded_agent_before_exiting(self):
        # Arrange
        original = self.agent.read_bytes()
        # Act
        result = self.invoke("--apply", FAIL_BOOTSTRAP="1")
        # Assert
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.agent.read_bytes(), original)
        self.assertEqual(self.calls.read_text().count("launchctl bootstrap"), 2)
        self.assertNotIn("vp env uninstall", self.calls.read_text())

    def test_openclaw_keeps_gateway_port_and_repairs_registered_browser_hosts(self):
        # Arrange
        gateway = self.agent.with_name("ai.openclaw.gateway.plist")
        gateway.write_bytes(plistlib.dumps({"Label": "ai.openclaw.gateway",
                                            "ProgramArguments": [str(self.old), "gateway", "--port", "18789"]}))
        (self.home / ".openclaw/browser/native-messaging").mkdir(parents=True)
        launcher = self.home / "launcher.sh"
        launcher.write_text(str(self.old))
        # Act
        result = self.invoke("--apply")
        # Assert
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls.read_text()
        self.assertIn(f"--runtime-path {self.new} --port 18789", calls)
        self.assertIn("gateway status --require-rpc", calls)
        self.assertEqual(launcher.read_text().strip(), str(self.new))
        self.assertLess(calls.index("repair --json --from"), calls.index("vp env uninstall"))

    def test_busy_runtime_survives_until_consumer_restarts(self):
        # Arrange
        busy = {"BUSY": "1"}
        # Act
        result = self.invoke("--apply", **busy)
        # Assert
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("321", result.stderr)
        self.assertEqual(result.stdout.strip(), "24.10.0")
        self.assertTrue(self.old.exists())
        self.assertFalse((self.root / "26.1.0/bin/node").exists())


if __name__ == "__main__":
    unittest.main()
