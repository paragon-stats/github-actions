#!/usr/bin/env bash
# Tests for tick.pl (the text transform) and tick-criteria.sh (the GitHub path,
# against a fake `gh` that serves canned responses). Transform cases are: name,
# input body, expected body, heading, expected exit. Strings are $'..' so \r and
# \n are real bytes, and every comparison is byte for byte. The GitHub cases need
# jq: they are skipped with a message when it is missing, unless CI is true or 1.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
rc=0

pass() { echo "OK: $1"; }
fail() { echo "::error::$1"; rc=1; }

check() {
  local name="$1" input="$2" expected="$3" heading="${4:-Acceptance criteria}" want_exit="${5:-0}" got=0
  printf '%s' "$input" > "$work/in"
  printf '%s' "$expected" > "$work/want"
  HEADING="$heading" perl "$here/tick.pl" < "$work/in" > "$work/out" || got=$?
  if [ "$got" = "$want_exit" ] && cmp -s "$work/out" "$work/want"; then
    pass "$name"
  else
    fail "$name: exit $got (want $want_exit) or output differs"
    diff <(od -c "$work/want") <(od -c "$work/out") || true
  fi
}

AC=$'### Acceptance criteria\n'

check all-unticked \
  $'## Objective\nx\n\n### Acceptance criteria\n\n- [ ] one\n- [ ] two\n\n### Out of scope\n- [ ] untouched\n' \
  $'## Objective\nx\n\n### Acceptance criteria\n\n- [x] one\n- [x] two\n\n### Out of scope\n- [ ] untouched\n'

check some-ticked \
  $'### Acceptance criteria\n- [x] done\n- [ ] todo\n- [X] Done too\n' \
  $'### Acceptance criteria\n- [x] done\n- [x] todo\n- [X] Done too\n'

check no-section \
  $'### TDD Requirements\n- [ ] a\n' \
  $'### TDD Requirements\n- [ ] a\n' 'Acceptance criteria' 3

check second-checkbox-section-untouched \
  $'### TDD Requirements\n- [ ] before\n### Acceptance criteria\n- [ ] in\n### TDD Requirements\n- [ ] after\n' \
  $'### TDD Requirements\n- [ ] before\n### Acceptance criteria\n- [x] in\n### TDD Requirements\n- [ ] after\n'

check section-last-no-final-newline \
  $'### Deliverables\n- [ ] d\n\n### Acceptance criteria\n- [ ] last' \
  $'### Deliverables\n- [ ] d\n\n### Acceptance criteria\n- [x] last'

check crlf \
  $'### Acceptance criteria\r\n\r\n- [ ] one\r\n- [ ] two\r\n\r\n### Other\r\n- [ ] no\r\n' \
  $'### Acceptance criteria\r\n\r\n- [x] one\r\n- [x] two\r\n\r\n### Other\r\n- [ ] no\r\n'

check special-characters \
  $'### Acceptance criteria\n- [ ] `a` and $HOME and "q" and \'s\' | pipe \\ back $(x)\n' \
  $'### Acceptance criteria\n- [x] `a` and $HOME and "q" and \'s\' | pipe \\ back $(x)\n'

# Decision: a line inside a fenced code block is an example, not a criterion.
check fenced-block-left-alone \
  $'### Acceptance criteria\n- [ ] real\n```md\n- [ ] example\n```\n- [ ] also real\n~~~\n- [ ] tilde example\n~~~\n' \
  $'### Acceptance criteria\n- [x] real\n```md\n- [ ] example\n```\n- [x] also real\n~~~\n- [ ] tilde example\n~~~\n'

check heading-inside-fence-is-not-a-heading \
  $'### Acceptance criteria\n```\n### Other\n```\n- [ ] still in section\n' \
  $'### Acceptance criteria\n```\n### Other\n```\n- [x] still in section\n'

check other-heading-level \
  $'# Acceptance criteria\n- [ ] h1\n## Next\n- [ ] no\n' \
  $'# Acceptance criteria\n- [x] h1\n## Next\n- [ ] no\n'

check heading-internal-spacing-must-match \
  $'#### ACCEPTANCE   Criteria ####\n- [ ] x\n' \
  $'#### ACCEPTANCE   Criteria ####\n- [ ] x\n' 'Acceptance criteria' 3

check heading-case-insensitive \
  $'#### ACCEPTANCE CRITERIA ####\n- [ ] x\n' \
  $'#### ACCEPTANCE CRITERIA ####\n- [x] x\n'

check bullets-and-indent \
  $'### Acceptance criteria\n* [ ] star\n  - [ ] nested\n-  [ ] two spaces\n- [ ]\ttab after\n- [ ]\nplain - [ ] mid line\n1. [ ] numbered\n' \
  $'### Acceptance criteria\n* [x] star\n  - [x] nested\n-  [x] two spaces\n- [x]\ttab after\n- [x]\nplain - [ ] mid line\n1. [ ] numbered\n'

# GitHub renders a task list item only when whitespace or the end of the line follows "]".
check no-space-after-bracket-is-not-a-task \
  $'### Acceptance criteria\n- [ ]no space\n- [ ]x\n' \
  $'### Acceptance criteria\n- [ ]no space\n- [ ]x\n'

check custom-heading \
  $'### Done when\n- [ ] x\n### Acceptance criteria\n- [ ] y\n' \
  $'### Done when\n- [x] x\n### Acceptance criteria\n- [ ] y\n' 'Done when'

check empty-body '' '' 'Acceptance criteria' 3

# Fences: the opening fence's character and length decide what closes it.
check inline-code-span-at-line-start-is-not-a-fence \
  "$AC"$'```x``` here\n- [ ] a\n' \
  "$AC"$'```x``` here\n- [x] a\n'

check four-backtick-fence-holds-a-three-backtick-block \
  "$AC"$'````md\n```\n- [ ] in\n```\n- [ ] still in\n````\n- [ ] out\n' \
  "$AC"$'````md\n```\n- [ ] in\n```\n- [ ] still in\n````\n- [x] out\n'

check tilde-line-inside-a-backtick-fence-does-not-close-it \
  "$AC"$'```\n~~~\n- [ ] in\n```\n- [ ] out\n' \
  "$AC"$'```\n~~~\n- [ ] in\n```\n- [x] out\n'

check shorter-fence-does-not-close \
  "$AC"$'````\n```\n- [ ] in\n' \
  "$AC"$'````\n```\n- [ ] in\n'

check closing-fence-has-no-info-string \
  "$AC"$'```\n```js\n- [ ] in\n```\n- [ ] out\n' \
  "$AC"$'```\n```js\n- [ ] in\n```\n- [x] out\n'

check unclosed-fence-leaves-the-rest \
  "$AC"$'- [ ] a\n```\n- [ ] b\n- [ ] c\n' \
  "$AC"$'- [x] a\n```\n- [ ] b\n- [ ] c\n'

# Headings other than ATX.
check setext-heading-ends-the-section \
  "$AC"$'- [ ] a\n\nOut of scope\n---\n- [ ] no\n' \
  "$AC"$'- [x] a\n\nOut of scope\n---\n- [ ] no\n'

check setext-equals-heading-ends-the-section \
  "$AC"$'- [ ] a\n\nOut of scope\n===\n- [ ] no\n' \
  "$AC"$'- [x] a\n\nOut of scope\n===\n- [ ] no\n'

check setext-heading-can-be-the-section \
  $'Acceptance criteria\n===\n- [ ] a\n' \
  $'Acceptance criteria\n===\n- [x] a\n'

check setext-heading-with-another-title-is-not-the-section \
  $'Other\n---\n- [ ] a\n' \
  $'Other\n---\n- [ ] a\n' 'Acceptance criteria' 3

# Decision: a thematic break (--- after a blank line or a list item) is not a
# heading and does not end the section; --- right under a text line is.
check thematic-break-after-blank-line-does-not-end-the-section \
  "$AC"$'- [ ] a\n\n---\n- [ ] b\n' \
  "$AC"$'- [x] a\n\n---\n- [x] b\n'

check thematic-break-after-list-item-does-not-end-the-section \
  "$AC"$'- [ ] a\n---\n- [ ] b\n' \
  "$AC"$'- [x] a\n---\n- [x] b\n'

check empty-atx-heading-ends-the-section \
  "$AC"$'- [ ] a\n###\n- [ ] no\n' \
  "$AC"$'- [x] a\n###\n- [ ] no\n'

# HTML comments hide their content.
check multi-line-html-comment \
  "$AC"$'<!--\n- [ ] example\n-->\n- [ ] real\n' \
  "$AC"$'<!--\n- [ ] example\n-->\n- [x] real\n'

check html-comment-opened-after-text \
  "$AC"$'note <!-- start\n- [ ] x\nend -->\n- [ ] y\n' \
  "$AC"$'note <!-- start\n- [ ] x\nend -->\n- [x] y\n'

check line-with-a-comment-is-never-ticked \
  "$AC"$'- [ ] a <!-- note -->\n- [ ] b\n' \
  "$AC"$'- [ ] a <!-- note -->\n- [x] b\n'

check heading-with-a-comment-still-ends-the-section \
  "$AC"$'- [ ] a\n### Out of scope <!-- x -->\n- [ ] no\n' \
  "$AC"$'- [x] a\n### Out of scope <!-- x -->\n- [ ] no\n'

check comment-marker-inside-a-fence-opens-nothing \
  "$AC"$'```\n<!--\n```\n- [ ] y\n' \
  "$AC"$'```\n<!--\n```\n- [x] y\n'

# Decision: indented four or more columns (or by a tab) is code and is never
# ticked; any fence-looking line opens a fence, at any indent, so a fence inside
# a list item is recognised.
check indented-code-is-not-ticked \
  "$AC"$'    - [ ] code\n\t- [ ] tab code\n- [ ] real\n' \
  "$AC"$'    - [ ] code\n\t- [ ] tab code\n- [x] real\n'

check fence-inside-a-list-item \
  "$AC"$'- item\n  ```\n  - [ ] in\n  ```\n- [ ] out\n' \
  "$AC"$'- item\n  ```\n  - [ ] in\n  ```\n- [x] out\n'

check indented-fence-line-opens-a-fence-conservatively \
  "$AC"$'    ```\n- [ ] a\n' \
  "$AC"$'    ```\n- [ ] a\n'

# A byte-order mark is kept and does not hide the heading.
check byte-order-mark \
  $'\xef\xbb\xbf### Acceptance criteria\n- [ ] a\n' \
  $'\xef\xbb\xbf### Acceptance criteria\n- [x] a\n'

# Decision: only the first matching section is ticked.
check heading-twice-ticks-the-first-only \
  "$AC"$'- [ ] a\n### Other\n'"$AC"$'- [ ] b\n' \
  "$AC"$'- [x] a\n### Other\n'"$AC"$'- [ ] b\n'

# --- the GitHub path, against a fake gh ---------------------------------

have_jq=0
if command -v jq > /dev/null 2>&1; then have_jq=1; fi

fake_new() {
  fake="$(mktemp -d "$work/fake.XXXXXX")"
  mkdir "$fake/bin"
  cp "$here/fake-gh.sh" "$fake/bin/gh"
  chmod +x "$fake/bin/gh"
  : > "$fake/out"
}

# fake_graph "11:o/r" "13:x/y" ... : the closing issues the pull request has.
fake_graph() {
  jq -n '{data: {repository: {pullRequest: {closingIssuesReferences: {nodes:
    [$ARGS.positional[] | split(":") | {number: (.[0] | tonumber), repository: {nameWithOwner: .[1]}}]}}}}}' --args "$@" > "$fake/graphql.json"
}

# fake_issue NUMBER STATE BODY [SUFFIX]
fake_issue() {
  jq -n --arg s "$2" --arg b "$3" '{state: $s, body: $b}' > "$fake/issue-$1${4:+.$4}.json"
}

run_tick() {
  tick_rc=0
  tick_out="$(env PATH="$fake/bin:$PATH" FAKE_DIR="$fake" MERGED="${MERGED:-true}" IS_FORK="${IS_FORK:-false}" \
    PR_NUMBER=7 REPO=o/r HEADING='Acceptance criteria' RETRY_DELAY=0 GITHUB_OUTPUT="$fake/out" \
    bash "$here/tick-criteria.sh" 2>&1)" || tick_rc=$?
}

expect_line() { # name text
  if [[ "$tick_out" == *"$2"* ]]; then pass "$1"; else fail "$1: no \"$2\" in output: $tick_out"; fi
}
expect_exit() { # name want
  if [ "$tick_rc" = "$2" ]; then pass "$1"; else fail "$1: exit $tick_rc, want $2: $tick_out"; fi
}
expect_output() { # name want
  if grep -qxF "edited=$2" "$fake/out"; then pass "$1"; else fail "$1: GITHUB_OUTPUT is $(cat "$fake/out"), want edited=$2"; fi
}
expect_no_patch() { # name number
  if [ ! -e "$fake/patch-$2.json" ]; then pass "$1"; else fail "$1: issue $2 was patched"; fi
}
expect_patch_body() { # name number expected
  printf '%s' "$3" > "$work/want"
  rm -f "$work/got"
  if [ -e "$fake/patch-$2.json" ] && jq -j .body "$fake/patch-$2.json" > "$work/got" && cmp -s "$work/got" "$work/want"; then
    pass "$1"
  else
    fail "$1: recorded body differs"
    [ ! -e "$work/got" ] || diff <(od -c "$work/want") <(od -c "$work/got") || true
  fi
}

if [ "$have_jq" = 0 ] && { [ "${CI:-}" = true ] || [ "${CI:-}" = 1 ]; }; then
  fail "jq is missing and CI is set: the GitHub-path cases must run"
elif [ "$have_jq" = 0 ]; then
  echo "SKIP: the GitHub-path cases need jq, which is not installed here (CI runs them)"
else
  # Not merged and fork run with no gh data at all: a call would fail.
  fake_new
  MERGED=false run_tick
  expect_exit not-merged-exits-0 0
  expect_line not-merged-says-so "pull request #7 was not merged; nothing to tick"
  expect_output not-merged-writes-empty-output ""

  fake_new
  IS_FORK=true run_tick
  expect_exit fork-exits-0 0
  expect_line fork-says-why "comes from a fork: criteria were not ticked because the token cannot write"
  expect_output fork-writes-empty-output ""

  # One run covering the edit path and every skip line.
  fake_new
  fake_graph 11:o/r 12:o/r 13:x/y 14:o/r 15:o/r 16:o/r
  body11=$'@leader\n\n### Acceptance criteria\n- [ ] a\n\n'
  body12=$'### Acceptance criteria\r\n- [ ] say "hi" \\ $HOME `x` | y \'z\'\r\n\r\n### TDD Requirements\r\n- [ ] keep\r\n'
  fake_issue 11 closed "$body11"
  fake_issue 12 closed "$body12"
  fake_issue 14 open $'### Acceptance criteria\n- [ ] a\n'
  fake_issue 15 closed $'### Other\n- [ ] a\n'
  fake_issue 16 closed $'### Acceptance criteria\n- [x] a\n'
  run_tick
  expect_exit github-path-exits-0 0
  expect_patch_body body-with-leading-at-and-two-trailing-newlines 11 $'@leader\n\n### Acceptance criteria\n- [x] a\n\n'
  expect_patch_body body-with-quotes-backslash-dollar-and-crlf 12 $'### Acceptance criteria\r\n- [x] say "hi" \\ $HOME `x` | y \'z\'\r\n\r\n### TDD Requirements\r\n- [ ] keep\r\n'
  expect_output edited-lists-the-edited-issues "11,12"
  expect_line edited-line "#11: edited"
  expect_line other-repository-line "#13: skipped (other repository: x/y)"
  expect_line still-open-line "#14: skipped (still open)"
  expect_line no-section-line "#15: no \"Acceptance criteria\" section"
  expect_line already-ticked-line "#16: already ticked"
  for n in 13 14 15 16; do expect_no_patch "issue-$n-is-not-patched" "$n"; done
  if [ "$(cat "$fake/count-14")" = 3 ]; then pass open-issue-is-retried-three-times; else fail "open issue fetched $(cat "$fake/count-14") times, want 3"; fi

  # A failed PATCH does not stop the other issues; the job still fails.
  fake_new
  fake_graph 21:o/r 22:o/r
  fake_issue 21 closed $'### Acceptance criteria\n- [ ] a\n'
  fake_issue 22 closed $'### Acceptance criteria\n- [ ] b\n'
  : > "$fake/fail-21"
  run_tick
  expect_exit failed-patch-exits-non-zero 1
  expect_output failed-patch-still-writes-edited "22"
  expect_patch_body later-issue-is-still-edited 22 $'### Acceptance criteria\n- [x] b\n'
  expect_line failed-patch-is-reported "#21"

  # The body changed between the read and the write: leave it alone.
  fake_new
  fake_graph 31:o/r
  fake_issue 31 closed $'### Acceptance criteria\n- [ ] a\n' 1
  fake_issue 31 closed $'### Acceptance criteria\n- [ ] a\n- [ ] added meanwhile\n' 2
  run_tick
  expect_exit changed-body-exits-0 0
  expect_line changed-body-line "#31: skipped (body changed since it was read)"
  expect_no_patch changed-body-is-not-patched 31
  expect_output changed-body-edits-nothing ""

  # GitHub may close the issue a moment after the event: a bounded retry.
  fake_new
  fake_graph 41:o/r
  fake_issue 41 open $'### Acceptance criteria\n- [ ] a\n' 1
  fake_issue 41 closed $'### Acceptance criteria\n- [ ] a\n' 2
  fake_issue 41 closed $'### Acceptance criteria\n- [ ] a\n' 3
  run_tick
  expect_output issue-closed-after-a-retry-is-edited "41"
  expect_patch_body issue-closed-after-a-retry-body 41 $'### Acceptance criteria\n- [x] a\n'

  # No closing issues at all.
  fake_new
  fake_graph
  run_tick
  expect_exit no-issues-exits-0 0
  expect_line no-issues-line "closes no issues"
fi

exit "$rc"
