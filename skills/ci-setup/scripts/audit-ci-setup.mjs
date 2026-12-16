#!/usr/bin/env node
/**
 * Static auditor for GitHub Actions CI setup and hardening posture.
 *
 * Inspects `.github/workflows/`, `.github/actions/`, repo hygiene files, and
 * `package.json` (`packageManager` integrity and `validate` script) in `process.cwd()`.
 * Exits with code 1 when any HIGH or MEDIUM finding is detected.
 */
import fs from "node:fs";
import path from "node:path";

const root = process.cwd();
const shaRef = /@[0-9a-fA-F]{40}(?:\s|$|#)/;
const useLine = /^\s*-?\s*uses:\s*([^\s#]+)/;

/**
 * Recursively collects file paths under a directory.
 *
 * @param {string} dir - Absolute directory path to traverse.
 * @returns {string[]} All file paths discovered beneath `dir`.
 */
function walk(dir) {
  if (!fs.existsSync(dir)) return [];
  const entries = fs.readdirSync(dir, { withFileTypes: true });
  return entries.flatMap((entry) => {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) return walk(full);
    return [full];
  });
}

/**
 * Reads a UTF-8 file from disk.
 *
 * @param {string} file - Absolute path to the file.
 * @returns {string} Raw file contents.
 */
function read(file) {
  return fs.readFileSync(file, "utf8");
}

const workflowDir = path.join(root, ".github", "workflows");
const actionDir = path.join(root, ".github", "actions");
const workflowFiles = walk(workflowDir).filter((file) => /\.ya?ml$/.test(file));
const actionFiles = walk(actionDir).filter((file) => /action\.ya?ml$/.test(file));
const allFiles = [...workflowFiles, ...actionFiles];

const findings = [];
let pinned = 0;
let unpinned = 0;
let localUses = 0;
let checkouts = 0;
let checkoutsNoPersist = 0;
let workflowsWithPermissions = 0;
let workflowsWithConcurrency = 0;

// Inspect workflow-level security properties and dangerous triggers.
for (const file of workflowFiles) {
  const text = read(file);
  if (/^permissions:\s*(?:\S|$)/m.test(text)) {
    workflowsWithPermissions += 1;
  } else {
    findings.push(["MEDIUM", file, "Missing top-level permissions: block."]);
  }
  if (/^concurrency:\s*$/m.test(text)) {
    workflowsWithConcurrency += 1;
  } else {
    findings.push(["LOW", file, "Missing top-level concurrency: block."]);
  }
  if (/pull_request_target/.test(text)) {
    findings.push(["HIGH", file, "pull_request_target present; review with gha-security-review before trusting."]);
  }
  if (/permissions:\s*write-all/.test(text)) {
    findings.push(["HIGH", file, "permissions: write-all grants broad token access."]);
  }
  if (/issue_comment/.test(text)) {
    findings.push(["MEDIUM", file, "issue_comment trigger present; verify author association and command gating."]);
  }
  if (/workflow_run/.test(text) && /download-artifact/.test(text)) {
    findings.push(["MEDIUM", file, "workflow_run downloads artifacts; verify artifact trust boundary."]);
  }
}

// Inspect every `uses:` reference for SHA pinning and checkout credential persistence.
for (const file of allFiles) {
  const lines = read(file).split(/\r?\n/);
  lines.forEach((line, index) => {
    const match = line.match(useLine);
    if (!match) return;
    const ref = match[1].replace(/^["']|["']$/g, "");
    if (ref.startsWith("./")) {
      localUses += 1;
    } else if (shaRef.test(ref)) {
      pinned += 1;
    } else {
      unpinned += 1;
      findings.push(["MEDIUM", file, `Unpinned action at line ${index + 1}: ${ref}`]);
    }
    if (ref.startsWith("actions/checkout@")) {
      checkouts += 1;
      // Look ahead across the checkout `with:` block for persist-credentials: false.
      const block = lines.slice(index, index + 8).join("\n");
      if (/persist-credentials:\s*false/.test(block)) {
        checkoutsNoPersist += 1;
      } else {
        findings.push(["LOW", file, `Checkout at line ${index + 1} does not set persist-credentials: false.`]);
      }
    }
  });
}

// Verify prepare composite action includes Socket Firewall when pnpm is used.
const prepareAction = path.join(actionDir, "prepare", "action.yml");
let socketFirewallInPrepare = false;
if (fs.existsSync(prepareAction)) {
  const prepareText = read(prepareAction);
  socketFirewallInPrepare = /SocketDev\/action@/i.test(prepareText);
  if (!socketFirewallInPrepare) {
    findings.push(["LOW", prepareAction, "Prepare action does not enable SocketDev/action (mode: firewall-free)."]);
  }
}

// Check package.json for validate script and pnpm packageManager integrity.
const pkgPath = path.join(root, "package.json");
let hasValidateScript = false;
let hasPackageManagerIntegrity = false;
if (fs.existsSync(pkgPath)) {
  try {
    const pkg = JSON.parse(read(pkgPath));
    hasValidateScript = Boolean(pkg.scripts && pkg.scripts.validate);
    if (!hasValidateScript) {
      findings.push(["LOW", pkgPath, "Missing scripts.validate in package.json."]);
    }
    if (typeof pkg.packageManager === "string" && pkg.packageManager.startsWith("pnpm@")) {
      hasPackageManagerIntegrity = /\+sha512\.[0-9a-fA-F]+$/.test(pkg.packageManager);
      if (!hasPackageManagerIntegrity) {
        findings.push(["LOW", pkgPath, "packageManager pnpm entry lacks +sha512 integrity hash."]);
      }
    }
  } catch {
    findings.push(["MEDIUM", pkgPath, "Failed to parse package.json."]);
  }
}

const support = {
  dependabot:
    fs.existsSync(path.join(root, ".github", "dependabot.yml")) ||
    fs.existsSync(path.join(root, ".github", "dependabot.yaml")),
  codeowners: fs.existsSync(path.join(root, ".github", "CODEOWNERS")),
  securityPolicy: fs.existsSync(path.join(root, "SECURITY.md")),
  prTemplate:
    fs.existsSync(path.join(root, ".github", "pull_request_template.md")) ||
    fs.existsSync(path.join(root, ".github", "PULL_REQUEST_TEMPLATE.md")),
};

console.log("CI setup audit");
console.log(`repo: ${root}`);
console.log(`workflows with permissions: ${workflowsWithPermissions}/${workflowFiles.length}`);
console.log(`workflows with concurrency: ${workflowsWithConcurrency}/${workflowFiles.length}`);
console.log(`actions pinned/unpinned/local: ${pinned}/${unpinned}/${localUses}`);
console.log(`checkout persist-credentials false: ${checkoutsNoPersist}/${checkouts}`);
console.log(`prepare Socket Firewall: ${socketFirewallInPrepare ? "yes" : "no"}`);
console.log(`package.json validate/integrity: ${hasValidateScript ? "yes" : "no"}/${hasPackageManagerIntegrity ? "yes" : "no"}`);
console.log(
  `support files: ${
    Object.entries(support)
      .filter(([, ok]) => ok)
      .map(([key]) => key)
      .join(", ") || "none"
  }`,
);

if (findings.length) {
  console.log("\nFindings:");
  for (const [severity, file, message] of findings) {
    console.log(`- [${severity}] ${path.relative(root, file)}: ${message}`);
  }
  process.exitCode = findings.some(([severity]) => severity === "HIGH" || severity === "MEDIUM") ? 1 : 0;
} else {
  console.log("\nNo CI setup gaps found by this static audit.");
}
