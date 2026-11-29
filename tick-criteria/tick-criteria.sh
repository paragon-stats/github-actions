#!/usr/bin/env bash
# Ticks the acceptance-criteria boxes of every issue a merged pull request
# closes. Inputs arrive as env: GH_TOKEN, REPO (owner/name), PR_NUMBER, MERGED,
# IS_FORK, HEADING. Prints one line per issue and appends `edited` to
# $GITHUB_OUTPUT. One issue failing does not stop the others; the exit is then 1.
set -euo pipefail

: "${GITHUB_OUTPUT:=/dev/stdout}"
IS_FORK="${IS_FORK:-false}"
# GitHub closes the issue as part of the merge, but its docs promise no ordering
# against the `closed` event, so an open issue is re-read a few times (bounded).
TRIES="${TRIES:-3}"
RETRY_DELAY="${RETRY_DELAY:-5}"

if [ "$MERGED" != "true" ]; then
  echo "pull request #$PR_NUMBER was not merged; nothing to tick"
  echo "edited=" >> "$GITHUB_OUTPUT"
  exit 0
fi
if [ "$IS_FORK" = "true" ]; then
  echo "pull request #$PR_NUMBER comes from a fork: criteria were not ticked because the token cannot write"
  echo "edited=" >> "$GITHUB_OUTPUT"
  exit 0
fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
owner="${REPO%%/*}"
name="${REPO#*/}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
edited=""

# Runs inside an `if`, where `set -e` is off: every step returns on failure itself.
tick_issue() {
  local number="$1" attempt=1 state rc=0
  while :; do
    gh api "repos/$REPO/issues/$number" > "$work/issue.json" || return 1
    state="$(jq -r .state "$work/issue.json")" || return 1
    [ "$state" = "closed" ] && break
    if [ "$attempt" -ge "$TRIES" ]; then
      echo "#$number: skipped (still open)"
      return 0
    fi
    attempt=$((attempt + 1))
    sleep "$RETRY_DELAY"
  done
  # jq -j writes the body without the trailing newline `--jq` would add.
  jq -j '.body // ""' "$work/issue.json" > "$work/body.md" || return 1
  HEADING="$HEADING" perl "$here/tick.pl" < "$work/body.md" > "$work/new.md" || rc=$?
  case "$rc" in
    0) ;;
    3)
      echo "#$number: no \"$HEADING\" section"
      return 0
      ;;
    *)
      echo "::error::#$number: tick.pl failed with exit $rc"
      return 1
      ;;
  esac
  if cmp -s "$work/body.md" "$work/new.md"; then
    echo "#$number: already ticked"
    return 0
  fi
  # Narrow the read-modify-write window: write only over the body that was read.
  gh api "repos/$REPO/issues/$number" | jq -j '.body // ""' > "$work/again.md" || return 1
  if ! cmp -s "$work/body.md" "$work/again.md"; then
    echo "#$number: skipped (body changed since it was read)"
    return 0
  fi
  jq -Rs '{body: .}' < "$work/new.md" | gh api -X PATCH "repos/$REPO/issues/$number" --input - --silent \
    || { echo "::error::#$number: could not edit the issue"; return 1; }
  echo "#$number: edited"
  edited="${edited:+$edited,}$number"
}

query='query($owner: String!, $name: String!, $pr: Int!, $endCursor: String) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $pr) {
      closingIssuesReferences(first: 100, after: $endCursor) {
        pageInfo { hasNextPage endCursor }
        nodes { number repository { nameWithOwner } }
      }
    }
  }
}'
gh api graphql --paginate -f query="$query" -f owner="$owner" -f name="$name" -F pr="$PR_NUMBER" \
  --jq '.data.repository.pullRequest.closingIssuesReferences.nodes[] | "\(.number)\t\(.repository.nameWithOwner)"' \
  > "$work/issues.tsv"

if [ ! -s "$work/issues.tsv" ]; then
  echo "pull request #$PR_NUMBER closes no issues"
fi

failed=0
# fd 3, so nothing inside the loop can read the list from stdin.
while IFS=$'\t' read -r -u 3 number issue_repo; do
  if [ "$issue_repo" != "$REPO" ]; then
    echo "#$number: skipped (other repository: $issue_repo)"
    continue
  fi
  if ! tick_issue "$number"; then
    failed=1
  fi
done 3< "$work/issues.tsv"

echo "edited=$edited" >> "$GITHUB_OUTPUT"
exit "$failed"
