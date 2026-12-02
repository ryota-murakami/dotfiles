/**
 * Dotfiles commit subjects are `[target] summary :green_apple:`.
 *
 * lefthook runs this on Git's commit-msg hook, before the commit exists.
 * Merge, fixup, squash, and amend subjects skip the check, matching the
 * previous githooks/commit-msg behavior.
 */

const SUBJECT = /^\[[^[\]]+\] .+ :green_apple:$/;

const EXAMPLE =
  "[skills] update desktop-walkthrough with checks and secret masking :green_apple:";

/**
 * First real subject line, skipping blanks and git comment lines.
 *
 * @param {string} message
 * @returns {string}
 */
function subjectOf(message) {
  const lines = String(message).split(/\r?\n/);
  for (const line of lines) {
    if (line.startsWith("#") || line.trim() === "") continue;
    return line.replace(/\s+$/, "");
  }
  return "";
}

const PASSTHROUGH = /^(Merge |fixup! |squash! |amend! )/;

export default {
  defaultIgnores: false,
  ignores: [(message) => PASSTHROUGH.test(subjectOf(message))],
  plugins: [
    {
      rules: {
        "dotfiles-subject": (parsed, when = "always") => {
          const subject = subjectOf(parsed.header ?? "");
          const matches = SUBJECT.test(subject);
          const passed = when === "never" ? !matches : matches;
          return [
            passed,
            `subject must be "[target] summary :green_apple:", for example: ${EXAMPLE}`,
          ];
        },
      },
    },
  ],
  rules: {
    "dotfiles-subject": [2, "always"],
  },
};
