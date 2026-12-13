#!/bin/bash
# Ratchet lint gate: swift-format violations on lines ADDED or changed
# against the base ref fail the gate; pre-existing repo drift does not.
#
# Usage: scripts/lint-changed.sh <base-ref>   (default: origin/main)
set -uo pipefail

BASE_REF="${1:-origin/main}"
ROOT="$(git rev-parse --show-toplevel)"
cd "$ROOT"

fail=0
while IFS= read -r file; do
  [ -n "$file" ] || continue
  # Line numbers added or changed in the new file version.
  ranges=$(git diff -U0 "$BASE_REF"...HEAD -- "$file" \
    | awk '/^@@/ { split($3, a, "+"); split(a[2], b, ",");
              start = b[1] + 0; count = (b[2] == "" ? 1 : b[2] + 0);
              for (i = 0; i < count; i++) print start + i }')
  [ -n "$ranges" ] || continue
  # ranges goes through ENVIRON: awk -v rejects embedded newlines.
  # RANGES must bind to awk, not to xcrun: put the assignment on awk's side.
  if ! violations=$(xcrun swift-format lint "$file" 2>&1 \
    | RANGES="$ranges" awk '
        BEGIN { n = split(ENVIRON["RANGES"], r, "\n"); for (i = 1; i <= n; i++) if (r[i] != "") ok[r[i] + 0] = 1 }
        { n = index($0, ":"); if (n == 0) next;
          rest = substr($0, n + 1); m = index(rest, ":");
          if (m == 0) next;
          line = substr(rest, 1, m - 1) + 0;
          if (line in ok) print }'); then
    echo "lint gate: violation analysis failed for $file" >&2
    fail=1
    continue
  fi
  if [ -n "$violations" ]; then
    echo "lint gate: violations on changed lines in $file:" >&2
    echo "$violations" >&2
    fail=1
  fi
done < <(git diff --name-only --diff-filter=AM "$BASE_REF"...HEAD -- '*.swift')

exit $fail