"""Migrate one user's Vite+ Node.js installations. Called by node_upgrade.fish."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time

HOME = Path.home()
VP = Path(os.environ.get("VP_HOME", HOME / ".vite-plus"))
ROOT = VP / "js_runtime/node"
VERSION = r"[0-9]+\.[0-9]+\.[0-9]+"
BIN = re.compile(re.escape(str(ROOT)) + rf"/({VERSION})/bin(?=[:/'\"\s]|$)")
DOMAIN = f"gui/{os.getuid()}"
GATEWAY = "ai.openclaw.gateway"
NODE_HOST = "ai.openclaw.node"
MCP = (".claude.json", ".gemini/config/mcp_config.json", ".gemini/config/mcp_config.example.json")


def report(*args):
    """Keep progress out of fish's version substitution."""
    print(*args, file=sys.stderr, flush=True)


def run(*args, capture=False):
    """Run a checked command outside the caller's project without sending it interactive input."""
    return subprocess.run(args, cwd=HOME, check=True, text=True, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE if capture else sys.stderr).stdout


def version_key(version):
    """Compare release numbers numerically and reject aliases before uninstalling anything."""
    if not re.fullmatch(VERSION, version):
        raise ValueError(f"Invalid Node.js release {version!r}")
    return tuple(map(int, version.split(".")))


def save(path, before, after):
    """Atomically replace a known config, preserving permissions and concurrent edits."""
    if before == after:
        return
    if path.is_symlink() or path.stat().st_uid != os.getuid():
        raise ValueError(f"Refusing to replace {path}")
    with tempfile.TemporaryDirectory(dir=path.parent) as folder:
        tmp = Path(folder) / path.name
        tmp.write_bytes(after)
        shutil.copymode(path, tmp)
        if path.read_bytes() != before:
            raise RuntimeError(f"{path} changed. Rerun node_upgrade.")
        os.replace(tmp, path)


def npm_globals(versions, target, apply):
    """Preserve npm globals stored inside old runtimes before removing their prefixes."""
    dest = ROOT / target
    wanted = {}
    for version in versions:
        modules = ROOT / version / "lib/node_modules"
        if not modules.exists():
            continue
        # npm and Corepack belong to the runtime. Migrate user packages at exact versions.
        for package in modules.glob("*"):
            if package.name in ("npm", "corepack", ".package-lock.json"):
                continue
            for path in package.iterdir() if package.name.startswith("@") else [package]:
                if package.is_symlink() or path.is_symlink():
                    raise ValueError(f"Move linked package first: {path}")
                data = json.loads((path / "package.json").read_bytes())
                name = str(path.relative_to(modules))
                if data["name"] != name or name.startswith("-"):
                    raise ValueError(f"Unexpected npm package at {path}")
                version_spec = data["version"]
                if wanted.setdefault(name, version_spec) != version_spec:
                    raise ValueError(f"Different copies of {name} need manual review.")
    missing = []
    for name, version in wanted.items():
        manifest = dest / "lib/node_modules" / name / "package.json"
        if not manifest.exists():
            missing.append(f"{name}@{version}")
        elif json.loads(manifest.read_bytes())["version"] != version:
            raise ValueError(f"Keep both runtimes until you reconcile {name}@{version}.")
    if missing:
        report("npm globals:", *missing)
        if apply:
            run(dest / "bin/node", dest / "lib/node_modules/npm/bin/npm-cli.js",
                "install", "--global", "--prefix", dest, *missing)
            for name, version in wanted.items():
                manifest = dest / "lib/node_modules" / name / "package.json"
                if json.loads(manifest.read_bytes())["version"] != version:
                    raise RuntimeError(f"Failed to migrate {name}")


def globals_for_node(target, apply):
    """Ask Vite+ to reinstall mismatches. Keep OpenClaw's installId used by native hosts."""
    packages = json.loads(run("vp", "list", "-g", "--json", capture=True))
    names = [p["name"] for p in packages if p["platform"]["node"] != target
             and p["name"] != "openclaw"]
    if names:
        report("vp update -g --reinstall-node-mismatch", *names)
        if apply:
            run("vp", "update", "-g", "--reinstall-node-mismatch", *names)
            updated = json.loads(run("vp", "list", "-g", "--json", capture=True))
            if not set(names) <= {p["name"] for p in updated if p["platform"]["node"] == target}:
                raise RuntimeError("Vite+ did not migrate every package.")

    # Reinstalling OpenClaw can remove the exact entrypoint used by launchd and Chrome.
    # npm-owned commands also have separate Vite+ bin records and direct symlinks.
    for path in [VP / "packages/openclaw.json", *sorted((VP / "bins").glob("*.json"))]:
        if not path.exists():
            continue
        before = path.read_bytes()
        data = json.loads(before)
        is_package = path.parent.name == "packages"
        record, key = (data["platform"], "node") if is_package else (data, "nodeVersion")
        if record[key] != target:
            report(path.relative_to(VP), record[key], "→", target)
            if apply:
                if not is_package and data["package"] != "openclaw" and data["source"] != "npm":
                    raise RuntimeError(f"Vite+ left a mismatched command: {path.stem}")
                record[key] = target
                save(path, before, json.dumps(data, indent=2).encode())

    for link in (VP / "bin").iterdir():
        if not link.is_symlink():
            continue
        old = os.readlink(link)
        new = BIN.sub(str(ROOT / target / "bin"), old)
        if old != new:
            report("Relink", link.name, "→", new)
            if apply:
                if not os.access(new, os.X_OK):
                    raise RuntimeError(f"Missing executable {new}")
                with tempfile.TemporaryDirectory(dir=link.parent) as folder:
                    tmp = Path(folder) / link.name
                    tmp.symlink_to(new)
                    os.replace(tmp, link)


def mcp_commands(node, apply):
    """Update only direct Vite+ Node.js commands in Claude Code and Gemini."""
    for filename in MCP:
        path = HOME / filename
        if not path.exists():
            continue
        before = path.read_bytes()
        data = json.loads(before)
        after = before
        for name, server in data.get("mcpServers", {}).items():
            cmd = server.get("command", "")
            if cmd != str(node) and cmd.endswith("/node") and BIN.fullmatch(cmd[:-5]):
                report(filename, name, "→", node)
                server["command"] = str(node)
                after = after.replace(cmd.encode(), str(node).encode())
        if apply and before != after:
            if json.loads(after) != data:
                raise RuntimeError(f"Unexpected path outside mcpServers in {path}")
            save(path, before, after)


def loaded_service(label):
    """Read the in-memory definition so a retry also repairs a partially completed reload."""
    result = subprocess.run(["launchctl", "print", f"{DOMAIN}/{label}"], text=True,
                            capture_output=True)
    if result.returncode and result.returncode != 113 and "Could not find service" not in result.stderr:
        raise RuntimeError(f"Could not inspect {label}: {result.stderr.strip()}")
    return result.stdout


def services(node, apply):
    """Migrate user LaunchAgents and OpenClaw PATH entries. Reload only registered jobs."""
    bindir = str(node.parent)
    directory = HOME / "Library/LaunchAgents"
    for path in sorted(directory.glob("*.plist")):
        before = path.read_bytes()
        if str(ROOT).encode() not in before and path.stem not in (GATEWAY, NODE_HOST):
            continue
        job = plistlib.loads(before)
        label = job["Label"]
        original = job.get("ProgramArguments", []).copy()
        # Restrict changes to executable paths and PATH, preserving all other service settings.
        if original:
            job["ProgramArguments"] = [BIN.sub(bindir, arg) for arg in original]
        if "Program" in job:
            job["Program"] = BIN.sub(bindir, job["Program"])
        env = job.get("EnvironmentVariables", {})
        if "PATH" in env:
            env["PATH"] = BIN.sub(bindir, env["PATH"])
        envfile = HOME / ".openclaw/service-env" / f"{label}.env"
        old_env = envfile.read_bytes() if label in (GATEWAY, NODE_HOST) and envfile.exists() else b""
        new_env = re.sub(rb"(?m)^export PATH=.*$", lambda m: BIN.sub(bindir, m[0].decode()).encode(), old_env)
        loaded = loaded_service(label)
        if job == plistlib.loads(before) and old_env == new_env and BIN.sub(bindir, loaded) == loaded:
            continue
        report("LaunchAgent", label, "→", node)
        if not apply:
            continue
        if label == GATEWAY:
            # The Gateway stores a separate runtime pin. Let OpenClaw update it too.
            if not loaded:
                raise RuntimeError(f"{label} is not loaded. Check its runtime pin before pruning.")
            command = ["openclaw", "gateway", "install", "--force", "--runtime", "node",
                       "--runtime-path", str(node)]
            if "--port" in original:
                command.extend(["--port", original[original.index("--port") + 1]])
            run(*command)
            current = plistlib.loads(path.read_bytes())
            if str(node) not in current["ProgramArguments"]:
                raise RuntimeError("OpenClaw did not save the requested Gateway runtime.")
            for attempt in range(10):
                try:
                    status = run("openclaw", "gateway", "status", "--require-rpc", "--json", capture=True)
                    if not json.loads(status)["rpc"]["ok"]:
                        raise RuntimeError("Gateway RPC check failed")
                    break
                except subprocess.CalledProcessError:
                    if attempt == 9:
                        raise
                    time.sleep(1)
        else:
            fmt = plistlib.FMT_BINARY if before.startswith(b"bplist") else plistlib.FMT_XML
            after = plistlib.dumps(job, fmt=fmt, sort_keys=False)
            save(path, before, after)
            stopped = False
            try:
                save(envfile, old_env, new_env)
                if loaded:
                    run("launchctl", "bootout", f"{DOMAIN}/{label}")
                    stopped = True
                    run("launchctl", "bootstrap", DOMAIN, path)
            except (OSError, RuntimeError, subprocess.CalledProcessError):
                # Keep the previous service available if launchd rejects the new definition.
                save(path, after, before)
                if old_env != new_env and envfile.read_bytes() == new_env:
                    save(envfile, new_env, old_env)
                if stopped:
                    run("launchctl", "bootstrap", DOMAIN, path)
                raise
        # Keep old runtimes if a service is still pointing at one of them.
        live = loaded_service(label) if loaded else ""
        if loaded and (not live or BIN.sub(bindir, live) != live):
            raise RuntimeError(f"Check the loaded service {label}")
        if old_env:
            saved_env = envfile.read_text()
            if BIN.sub(bindir, saved_env) != saved_env:
                raise RuntimeError(f"Check the saved PATH in {envfile}")


def browser_hosts(node, apply):
    """Use OpenClaw's repair command for registered, versioned native messaging launchers."""
    folder = HOME / ".openclaw/browser/native-messaging"
    if not folder.is_dir():
        return
    command = ["openclaw", "browser", "extension", "repair", "--json"]
    inspection = json.loads(run(*command, "--dry-run", capture=True))
    entries = set()
    registered = set()
    for item in inspection["registrations"]:
        if item["state"] == "owned":
            registered.add(item["manifestPath"])
            script = Path(item["launcherPath"]).read_text()
            if BIN.sub(str(node.parent), script) != script:
                entries.add(item["nativeHostPath"])
    for entry in sorted(entries):
        report("OpenClaw native messaging →", node)
        if apply:
            result = json.loads(run(*command, "--from", entry, capture=True))
            if result["warnings"]:
                raise RuntimeError("Check openclaw browser extension repair --dry-run")
    if entries and apply:
        current = json.loads(run(*command, "--dry-run", capture=True))
        repaired = {item["manifestPath"] for item in current["registrations"]
                    if item["state"] == "owned" and str(node) in Path(item["launcherPath"]).read_text()}
        if not registered <= repaired:
            raise RuntimeError("Check OpenClaw native messaging registrations.")


def busy(version):
    """Check the executable itself because applications can rename their Node.js processes."""
    binary = ROOT / version / "bin/node"
    result = subprocess.run(["lsof", "-nP", "-t", str(binary)], capture_output=True, text=True)
    if result.returncode == 1 and not result.stdout and not result.stderr:
        return False
    if result.returncode or not result.stdout.strip():
        raise RuntimeError(f"Cannot verify open files for {binary}: {result.stderr.strip()}")
    report(f"Keep {version} until these PIDs restart:", *result.stdout.split())
    return True


def upgrade(major, apply):
    """Resolve a stable release, migrate consumers, then remove only verified idle Vite+ runtimes."""
    if major < 1:
        raise ValueError("--major must be a positive integer")
    os.environ.pop("VP_NODE_VERSION", None)
    releases = json.loads(run("vp", "env", "list-remote", "node", str(major), "--json", capture=True))
    target = max((row["version"] for row in releases["node"]
                  if row["version"].startswith(f"{major}.") and re.fullmatch(VERSION, row["version"])),
                 key=version_key, default=None)
    if not target:
        raise ValueError(f"No stable Node.js {major}.x release found")
    installed = json.loads(run("vp", "env", "list", "node", "--json", capture=True))["node"]
    old = [row["version"] for row in installed if row["version"] != target]
    for version in old:
        if version_key(version)[0] == major and version_key(version) > version_key(target):
            raise ValueError(f"Registry is behind installed Node.js {version}")
        if (ROOT / version).is_symlink() or not (ROOT / version / "bin/node").is_file():
            raise ValueError(f"Unexpected runtime directory {ROOT / version}")
    node = ROOT / target / "bin/node"
    report("Apply" if apply else "Preview", f"Node.js {target}", "→", node)
    if apply:
        if not node.is_file():
            run("vp", "env", "install", target)
        if run(node, "--version", capture=True).strip() != "v" + target:
            raise RuntimeError(f"Unexpected version at {node}")
        os.environ["VP_NODE_VERSION"] = target
        os.environ["PATH"] = f'{VP / "bin"}:{node.parent}:{os.environ["PATH"]}'

    npm_globals(old, target, apply)
    globals_for_node(target, apply)
    mcp_commands(node, apply)
    services(node, apply)
    browser_hosts(node, apply)

    if apply:
        if run("node", "-p", "process.execPath", capture=True).strip() != str(node):
            raise RuntimeError("Vite+ did not select the new Node.js executable.")
        run("vp", "env", "on", "node")
        run("vp", "env", "default", target)
        print(target, flush=True)
    pending = False
    for version in old:
        if busy(version):
            pending = True
            continue
        report("vp env uninstall", version)
        if apply:
            run("vp", "env", "uninstall", version)
            if (ROOT / version / "bin/node").exists():
                raise RuntimeError(f"Could not uninstall {version}")
    if not apply:
        report("Run node_upgrade --apply to apply these changes.")
    elif pending:
        report("Restart the listed consumers and rerun node_upgrade --apply.")
        return 1
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--major", type=int, default=24)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    try:
        # Serialize upgrades without creating a lock file in dotfiles.
        with open(__file__, "rb") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            sys.exit(upgrade(args.major, args.apply))
    except (OSError, ValueError, RuntimeError, KeyError, subprocess.CalledProcessError) as error:
        sys.exit(f"node_upgrade failed: {error}")
