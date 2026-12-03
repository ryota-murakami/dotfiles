#!/bin/bash
# check.sh — model-check how `dw explain` publishes a page while other dw explain calls and the HUD's
# explainer panel run at the same time (DwExplain.tla), and say whether the code it describes moved.
#
# Why it exists: two dw explain calls, a --clear and the panel can interleave in more orders than any
# test runs. TLC tries every order of the model's steps (4 calls and the panel), in about ten seconds.
# Called by the verify-dw-explain-protocol skill (SKILL.md), by hand, on every change to the code
# that coverage.tsv lists.
#
# Usage: check.sh            run the five checks and the drift check
#        check.sh --record   after you confirmed the model describes the code at HEAD: write the
#                            current hashes and HEAD's commit into coverage.tsv
#
# Prints one line per check (HOLDS, VIOLATED, KNOWN FINDING, CAUGHT, UNEXPECTED, STALE) and keeps TLC's
# full output (with any counterexample) in out/<check>.out. Exit 0: every check came out as expected
# and the covered code is the one the model was checked against; 1: a check came out otherwise; 2: the
# covered code changed since the sync commit, or the tools are missing.
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel) || exit 2
jar="$here/.tools/tla2tools-1.7.4.jar"
jar_sha=936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88

# The hash of one covered unit of a file, as coverage.tsv names it: fn:NAME is a shell function of
# scripts/dw (from "NAME() {" to the "}" that starts a line, or the one line of a one-line function);
# line:TEXT is every line holding TEXT; case:TEXT is a Swift case from the line holding TEXT up to the
# next "case " or "default:" line
unit_hash() {
  local file="$repo/$1" unit="$2"
  case "$unit" in
    fn:*)
      awk -v name="${unit#fn:}" '
        f == 0 && index($0, name "() {") == 1 { f = 1; print; if ($0 ~ /\}[[:space:]]*$/) exit; next }
        f { print; if ($0 ~ /^\}/) exit }' "$file" ;;
    line:*) grep -F -- "${unit#line:}" "$file" ;;
    case:*)
      awk -v text="${unit#case:}" '
        f == 0 && index($0, text) { f = 1; print; next }
        f && ($0 ~ /^[[:space:]]*case / || $0 ~ /^[[:space:]]*default:/) { exit }
        f { print }' "$file" ;;
  esac | shasum -a 256 | cut -c1-16
}

if [ "${1:-}" = --record ]; then
  head=$(git -C "$repo" rev-parse --short=12 HEAD)
  tmp=$(mktemp)
  {
    echo "# sync	$head"
    grep -v '^#' "$here/coverage.tsv" | while IFS=$'\t' read -r file unit _; do
      printf '%s\t%s\t%s\n' "$file" "$unit" "$(unit_hash "$file" "$unit")"
    done
  } > "$tmp" && mv "$tmp" "$here/coverage.tsv"
  echo "coverage.tsv: hashes of HEAD ($head) recorded"
  exit 0
fi

command -v java >/dev/null 2>&1 || { echo "check: java (17 or newer) is needed: brew install openjdk@17"; exit 2; }
if [ ! -f "$jar" ]; then
  mkdir -p "$here/.tools"
  curl -fsSL -o "$jar.part" https://github.com/tlaplus/tlaplus/releases/download/v1.7.4/tla2tools.jar \
    && mv "$jar.part" "$jar" || { rm -f "$jar.part"; echo "check: tla2tools 1.7.4 could not be downloaded"; exit 2; }
fi
[ "$(shasum -a 256 "$jar" | cut -d' ' -f1)" = "$jar_sha" ] || { echo "check: $jar is not the pinned tla2tools 1.7.4"; exit 2; }

# 1. Drift: the covered code against the hashes recorded at the sync commit
sync=$(sed -n 's/^# sync\t//p' "$here/coverage.tsv")
stale=0
while IFS=$'\t' read -r file unit want; do
  have=$(unit_hash "$file" "$unit")
  if [ "$have" != "$want" ]; then
    echo "STALE        $file $unit changed since the sync commit $sync"
    stale=1
  fi
done < <(grep -v '^#' "$here/coverage.tsv")

# 2. The checks. EXPECT is "holds" or "violated:<invariant>"
mkdir -p "$here/out"
failed=0
run() {
  local cfg="$1" expect="$2" label="$3" out result
  out="$here/out/$cfg.out"
  (cd "$here" && java -XX:+UseParallelGC -cp "$jar" tlc2.TLC -config "$cfg.cfg" -workers auto -cleanup -nowarning MC.tla) > "$out" 2>&1
  if grep -q 'No error has been found' "$out"; then result=holds
  elif grep -q 'Invariant .* is violated' "$out"; then result="violated:$(sed -n 's/.*Invariant \([A-Za-z]*\) is violated.*/\1/p' "$out" | head -1)"
  else result=error
  fi
  if [ "$result" = "$expect" ]; then
    case "$cfg" in
      holds) echo "HOLDS        $label ($(sed -n 's/.* \([0-9]*\) distinct states found.*/\1/p' "$out") states)" ;;
      ack|ack-fresh) echo "KNOWN FINDING $label: the counterexample is in out/$cfg.out" ;;
      mutant-*) echo "CAUGHT       $label" ;;
    esac
  else
    echo "UNEXPECTED   $cfg: expected $expect, got $result (out/$cfg.out)"
    failed=1
  fi
}
run holds holds "NoNumberCollision, RecordMatchesPanel"
run ack violated:AckSound "AckSound (F1: a confirmation another call removed)"
run ack-fresh violated:AckFresh "AckFresh (F2: another version's report taken as the confirmation)"
run mutant-collision violated:NoNumberCollision "lock 7 let go after numbering breaks NoNumberCollision"
run mutant-record violated:RecordMatchesPanel "lock 7 let go after numbering breaks RecordMatchesPanel"

[ "$failed" = 0 ] || exit 1
[ "$stale" = 0 ] || { echo "The model was checked against $sync; read the changes to the STALE units and the model together (SKILL.md, 'When the covered code changed')"; exit 2; }
echo "dw explain protocol: as expected (sync $sync)"
