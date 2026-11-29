#!/usr/bin/env bash
# Ticks the acceptance-criteria boxes of every issue a merged pull request
# closes. Inputs arrive as env: GH_TOKEN, REPO (owner/name), PR_NUMBER, MERGED,
# HEADING. Prints one line per issue and appends `edited` to $GITHUB_OUTPUT.
set -euo pipefail

: "${GITHUB_OUTPUT:=/dev/stdout}"

if [ "$MERGED" != "true" ]; then
  echo "pull request #$PR_NUMBER was not merged; nothing to tick"
  echo "edited=" >> "$GITHUB_OUTPUT"
  exit 0
fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
owner="${REPO%%/*}"
name="${REPO#*/}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

query='query($owner: String!, $name: String!, $pr: Int!) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $pr) {
      closingIssuesReferences(first: 100) { nodes { number repository { nameWithOwner } } }
    }
  }
}'
gh api graphql -f query="$query" -f owner="$owner" -f name="$name" -F pr="$PR_NUMBER" \
  --jq '.data.repository.pullRequest.closingIssuesReferences.nodes[] | "\(.number)\t\(.repository.nameWithOwner)"' \
  > "$work/issues.tsv"

if [ ! -s "$work/issues.tsv" ]; then
  echo "pull request #$PR_NUMBER closes no issues"
fi

edited=""
while IFS=$'\t' read -r number issue_repo; do
  if [ "$issue_repo" != "$REPO" ]; then
    echo "#$number: skipped (other repository: $issue_repo)"
    continue
  fi
  # jq -j writes the body without the trailing newline `--jq` would add.
  gh api "repos/$REPO/issues/$number" | jq -j '.body // ""' > "$work/body.md"
  rc=0
  HEADING="$HEADING" perl "$here/tick.pl" < "$work/body.md" > "$work/new.md" || rc=$?
  case "$rc" in
    0) ;;
    3)
      echo "#$number: no \"$HEADING\" section"
      continue
      ;;
    *)
      echo "::error::#$number: tick.pl failed with exit $rc"
      exit 1
      ;;
  esac
  if cmp -s "$work/body.md" "$work/new.md"; then
    echo "#$number: already ticked"
    continue
  fi
  jq -Rs '{body: .}' < "$work/new.md" | gh api -X PATCH "repos/$REPO/issues/$number" --input - --silent
  echo "#$number: edited"
  edited="${edited:+$edited,}$number"
done < "$work/issues.tsv"

echo "edited=$edited" >> "$GITHUB_OUTPUT"
