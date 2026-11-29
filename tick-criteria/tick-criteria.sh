#!/usr/bin/env bash
# Ticks the acceptance-criteria boxes of every issue a merged pull request
# closes. candidate.pl makes a deliberately simple edit; proof.pl accepts it only
# when GitHub's renderer shows it as nothing but ticked boxes of the section.
# Inputs arrive as env: GH_TOKEN, REPO (owner/name), PR_NUMBER, MERGED,
# HEAD_REPO (the head repository's full name; empty when it is gone), MERGED_AT
# (the merge time, ISO 8601), HEADING. Prints one line per issue and appends
# `edited` to $GITHUB_OUTPUT. One issue failing does not stop the others; the exit is then 1.
set -euo pipefail

readonly EMPTY_EDITED="edited="
: "${GITHUB_OUTPUT:=/dev/stdout}"
HEAD_REPO="${HEAD_REPO:-}"
# GitHub closes the issue as part of the merge, but its docs promise no ordering
# against the `closed` event, so an open issue is re-read a few times (bounded).
TRIES="${TRIES:-3}"
RETRY_DELAY="${RETRY_DELAY:-5}"

# Both feed `[[ -ge ]]` or `sleep`: `[[ ]]` evaluates an operand as arithmetic, so
# anything but plain digits could run an expression, and a leading zero reads as
# octal. The message is fixed text; the rejected value is never echoed.
readonly WHOLE_NUMBER='^(0|[1-9][0-9]{0,8})$'
require_whole_number() {
  local var_name="$1" var_value="$2"
  if [[ ! "$var_value" =~ $WHOLE_NUMBER ]]; then
    echo "::error::$var_name must be a whole number of at most nine digits, without a sign or a leading zero"
    echo "$EMPTY_EDITED" >> "$GITHUB_OUTPUT"
    exit 2
  fi
}
require_whole_number TRIES "$TRIES"
require_whole_number RETRY_DELAY "$RETRY_DELAY"

if [[ -z "${HEADING//[[:space:]]/}" ]]; then
  echo "::error::the heading input must not be empty"
  echo "$EMPTY_EDITED" >> "$GITHUB_OUTPUT"
  exit 2
fi
# The heading is printed in log lines: a control character could carry a newline
# and start a workflow command on a line of its own.
if [[ "$HEADING" == *[[:cntrl:]]* ]]; then
  echo "::error::the heading input must not contain a control character"
  echo "$EMPTY_EDITED" >> "$GITHUB_OUTPUT"
  exit 2
fi
if [[ "$MERGED" != "true" ]]; then
  echo "pull request #$PR_NUMBER was not merged; nothing to tick"
  echo "$EMPTY_EDITED" >> "$GITHUB_OUTPUT"
  exit 0
fi
# A fork's pull_request token is read-only. A deleted fork has no head repository
# (empty here), so anything but this repository counts as a fork.
if [[ "${HEAD_REPO,,}" != "${REPO,,}" ]]; then
  echo "pull request #$PR_NUMBER: its head repository '$HEAD_REPO' is not $REPO (a fork or a deleted repository): criteria were not ticked because the token cannot write"
  echo "$EMPTY_EDITED" >> "$GITHUB_OUTPUT"
  exit 0
fi

# The merge time, in epoch seconds; empty when MERGED_AT is missing or unparsable.
merged_s="$(jq -nr --arg t "${MERGED_AT:-}" '$t | fromdateiso8601')" || merged_s=""
# An issue this merge closed is closed at the merge; a minute of slack covers
# clock skew and rounding between the two timestamps.
SLACK=60

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
owner="${REPO%%/*}"
name="${REPO#*/}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
edited=""

# render FILE OUT: GitHub's HTML for the Markdown in FILE. The text goes through
# stdin as JSON, never as an argument, so any content is safe.
render() {
  local source_file="$1" out_file="$2"
  jq -Rs --arg c "$REPO" '{text: ., mode: "gfm", context: $c}' < "$source_file" \
    | gh api -X POST markdown --input - > "$out_file"
}

# Runs inside an `if`, where `set -e` is off: every step returns on failure itself.
tick_issue() {
  local number="$1" attempt=1 state reason closed_s changed why rc=0
  while :; do
    if ! gh api "repos/$REPO/issues/$number" > "$work/issue.json"; then
      echo "::error::#$number: could not read the issue"
      return 1
    fi
    state="$(jq -r .state "$work/issue.json")" \
      || { echo "::error::#$number: could not read the state of the issue"; return 1; }
    [[ "$state" == "closed" ]] && break
    if [[ "$attempt" -ge "$TRIES" ]]; then
      echo "#$number: skipped (still open)"
      return 0
    fi
    attempt=$((attempt + 1))
    sleep "$RETRY_DELAY"
  done
  # Closed is not enough: it must be this merge that closed it as completed. An
  # issue closed earlier, or as not planned, and only named by "Closes #N" is left.
  reason="$(jq -r '.state_reason // ""' "$work/issue.json")" \
    || { echo "::error::#$number: could not read the state of the issue"; return 1; }
  case "$reason" in
    completed) ;;
    not_planned)
      echo "#$number: skipped (closed as not planned)"
      return 0
      ;;
    *)
      echo "#$number: skipped (not closed as completed)"
      return 0
      ;;
  esac
  closed_s="$(jq -r '.closed_at | fromdateiso8601' "$work/issue.json")" || closed_s=""
  if [[ -z "$merged_s" ]] || [[ -z "$closed_s" ]]; then
    echo "#$number: skipped (cannot compare the close time with the merge time)"
    return 0
  fi
  if [[ "$closed_s" -lt $((merged_s - SLACK)) ]]; then
    echo "#$number: skipped (closed before this merge)"
    return 0
  fi
  # jq -j writes the body without the trailing newline `--jq` would add.
  jq -j '.body // ""' "$work/issue.json" > "$work/body.md" \
    || { echo "::error::#$number: could not read the body of the issue"; return 1; }
  changed="$(HEADING="$HEADING" perl "$here/candidate.pl" "$work/new.md" < "$work/body.md")" || rc=$?
  case "$rc" in
    0) ;;
    3)
      echo "#$number: no \"$HEADING\" section"
      return 0
      ;;
    *)
      echo "::error::#$number: candidate.pl failed with exit $rc"
      return 1
      ;;
  esac
  if cmp -s "$work/body.md" "$work/new.md"; then
    echo "#$number: already ticked"
    return 0
  fi
  # The candidate edit knows no Markdown. GitHub's renderer decides whether it
  # ticked only task boxes of the section; if not, the issue is left alone.
  if ! render "$work/body.md" "$work/old.html" || ! render "$work/new.md" "$work/new.html"; then
    echo "::error::#$number: could not render the issue body"
    return 1
  fi
  if ! why="$(perl "$here/proof.pl" "$HEADING" "$changed" "$work/old.html" "$work/new.html" 2>&1)"; then
    echo "::warning::#$number: skipped (GitHub does not render the edit as only ticked boxes in the section)"
    # The reason is made of fixed text; control characters are dropped anyway so
    # nothing from an issue can start a workflow command on a log line.
    why="$(printf '%s' "$why" | tr -d '[:cntrl:]')"
    echo "#$number: $why"
    return 0
  fi
  # Narrow the read-modify-write window: write only over the body that was read.
  gh api "repos/$REPO/issues/$number" | jq -j '.body // ""' > "$work/again.md" \
    || { echo "::error::#$number: could not re-read the issue before editing"; return 1; }
  if ! cmp -s "$work/body.md" "$work/again.md"; then
    echo "#$number: skipped (body changed since it was read)"
    return 0
  fi
  jq -Rs '{body: .}' < "$work/new.md" | gh api -X PATCH "repos/$REPO/issues/$number" --input - --silent \
    || { echo "::error::#$number: could not edit the issue"; return 1; }
  echo "#$number: edited"
  edited="${edited:+$edited,}$number"
}

# The quoted here-document keeps the GraphQL $names literal.
query="$(cat <<'GRAPHQL'
query($owner: String!, $name: String!, $pr: Int!, $endCursor: String) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $pr) {
      closingIssuesReferences(first: 100, after: $endCursor) {
        pageInfo { hasNextPage endCursor }
        nodes { number repository { nameWithOwner } }
      }
    }
  }
}
GRAPHQL
)"
if ! gh api graphql --paginate -f query="$query" -f owner="$owner" -f name="$name" -F pr="$PR_NUMBER" \
  --jq '.data.repository.pullRequest.closingIssuesReferences.nodes[] | "\(.number)\t\(.repository.nameWithOwner)"' \
  > "$work/issues.tsv"; then
  echo "::error::could not read the issues pull request #$PR_NUMBER closes"
  echo "$EMPTY_EDITED" >> "$GITHUB_OUTPUT"
  exit 1
fi

if [[ ! -s "$work/issues.tsv" ]]; then
  echo "pull request #$PR_NUMBER closes no issues"
fi

failed=0
# fd 3, so nothing inside the loop can read the list from stdin.
while IFS=$'\t' read -r -u 3 number issue_repo; do
  if [[ "$issue_repo" != "$REPO" ]]; then
    echo "#$number: skipped (other repository: $issue_repo)"
    continue
  fi
  if ! tick_issue "$number"; then
    failed=1
  fi
done 3< "$work/issues.tsv"

echo "edited=$edited" >> "$GITHUB_OUTPUT"
exit "$failed"
