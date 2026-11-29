#!/usr/bin/env bash
# Re-records the canned renders the tests serve. For each <case>.old.md here (or
# each case named as an argument) it makes the candidate edit (<case>.new.md) for
# the heading in <case>.heading (default "Acceptance criteria") and asks GitHub's
# live renderer for the HTML of both (<case>.old.html, <case>.new.html), in the
# shape the action uses: JSON with text, mode and context on stdin. Needs gh,
# logged in, and jq; makes two read-only POST /markdown calls per case, one a
# second. Case bodies are made-up text, never a real issue.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cases=("$@")
if [[ "${#cases[@]}" == 0 ]]; then
  for old in "$here"/*.old.md; do cases+=("$(basename "$old" .old.md)"); done
fi
for c in "${cases[@]}"; do
  heading="Acceptance criteria"
  [[ ! -e "$here/$c.heading" ]] || IFS= read -r heading < "$here/$c.heading"
  rc=0
  HEADING="$heading" perl "$here/../candidate.pl" "$here/$c.new.md" < "$here/$c.old.md" > "$here/.count" || rc=$?
  [[ "$rc" == 0 ]] || [[ "$rc" == 3 ]] || exit "$rc"
  for v in old new; do
    jq -Rs --arg c paragon-stats/github-actions '{text: ., mode: "gfm", context: $c}' < "$here/$c.$v.md" \
      | gh api -X POST markdown --input - > "$here/$c.$v.html"
    sleep 1
  done
  echo "recorded $c"
done
rm -f "$here/.count"
