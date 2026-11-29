#!/usr/bin/env bash
# Re-records the canned renders the tests serve. For each <case>.old.md here it
# makes the candidate edit (<case>.new.md) and asks GitHub's live renderer for the
# HTML of both (<case>.old.html, <case>.new.html). Needs gh, logged in; makes two
# read-only POST /markdown calls per case, one a second. Case bodies are made-up
# text, never a real issue.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for old in "$here"/*.old.md; do
  c="$(basename "$old" .old.md)"
  rc=0
  HEADING="Acceptance criteria" perl "$here/../candidate.pl" "$here/$c.new.md" < "$old" > "$here/.count" || rc=$?
  [ "$rc" = 0 ] || [ "$rc" = 3 ] || exit "$rc"
  for v in old new; do
    gh api -X POST markdown -f mode=gfm -f context=paragon-stats/github-actions -F text=@"$here/$c.$v.md" > "$here/$c.$v.html"
    sleep 1
  done
  echo "recorded $c"
done
rm -f "$here/.count"
