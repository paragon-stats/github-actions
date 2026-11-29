#!/usr/bin/env bash
# Tests for candidate.pl (the simple edit), proof.pl (the check against GitHub's
# rendering) and tick-criteria.sh (the GitHub path, against a fake `gh`). Edit
# cases are: name, input body, expected body, expected line count, heading,
# expected exit. Strings are $'..' so \r and \n are real bytes, and every
# comparison is byte for byte. The render cases use HTML recorded from the live
# endpoint (fixtures/, made-up bodies; fixtures/record.sh re-records them). The
# cases that need jq are skipped with a message when it is missing, unless CI is
# true or 1.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fixtures="$here/fixtures"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
rc=0

pass() {
  local message="$1"
  echo "OK: $message"
}
fail() {
  local message="$1"
  echo "::error::$message"
  rc=1
}

readonly AC_HEADING='Acceptance criteria'
readonly AC_BODY=$'### Acceptance criteria\n- [ ] a\n'
readonly AC_BODY_TICKED=$'### Acceptance criteria\n- [x] a\n'
readonly AC_BODY_B=$'### Acceptance criteria\n- [ ] b\n'
readonly EDITED_9="#9: edited"

check() {
  local name="$1" input="$2" expected="$3" want_count="$4" heading="${5-$AC_HEADING}" want_exit="${6:-0}" got=0 count
  printf '%s' "$input" > "$work/in"
  printf '%s' "$expected" > "$work/want"
  count="$(HEADING="$heading" perl "$here/candidate.pl" "$work/out" < "$work/in")" || got=$?
  if [[ "$got" == "$want_exit" ]] && [[ "$count" == "$want_count" ]] && cmp -s "$work/out" "$work/want"; then
    pass "$name"
  else
    fail "$name: exit $got (want $want_exit), count $count (want $want_count) or output differs"
    diff <(od -c "$work/want") <(od -c "$work/out") || true
  fi
}

AC=$'### Acceptance criteria\n'

check all-unticked \
  $'## Objective\nx\n\n### Acceptance criteria\n\n- [ ] one\n- [ ] two\n\n### Out of scope\n- [ ] untouched\n' \
  $'## Objective\nx\n\n### Acceptance criteria\n\n- [x] one\n- [x] two\n\n### Out of scope\n- [ ] untouched\n' 2

check some-ticked \
  $'### Acceptance criteria\n- [x] done\n- [ ] todo\n- [X] Done too\n' \
  $'### Acceptance criteria\n- [x] done\n- [x] todo\n- [X] Done too\n' 1

check already-ticked \
  $'### Acceptance criteria\n- [x] a\n- [X] b\n' \
  $'### Acceptance criteria\n- [x] a\n- [X] b\n' 0

check no-section \
  $'### Objective\n- [ ] a\n' \
  $'### Objective\n- [ ] a\n' 0 "$AC_HEADING" 3

check empty-body '' '' 0 "$AC_HEADING" 3

check second-section-untouched \
  $'### Acceptance criteria\n- [ ] a\n### TDD Requirements\n- [ ] b\n' \
  $'### Acceptance criteria\n- [x] a\n### TDD Requirements\n- [ ] b\n' 1

check only-the-first-section-with-the-heading \
  $'### Acceptance criteria\n- [ ] a\n### Other\n### Acceptance criteria\n- [ ] b\n' \
  $'### Acceptance criteria\n- [x] a\n### Other\n### Acceptance criteria\n- [ ] b\n' 1

check section-last-without-final-newline \
  $'### Acceptance criteria\n- [ ] a\n- [ ] b' \
  $'### Acceptance criteria\n- [x] a\n- [x] b' 2

check box-alone-at-the-end-of-the-last-line \
  $'### Acceptance criteria\n- [ ]' \
  $'### Acceptance criteria\n- [x]' 1

check star-bullets \
  "$AC"$'* [ ] a\n- [ ] b\n* [ ]\n' \
  "$AC"$'* [x] a\n- [x] b\n* [x]\n' 3

check crlf-is-kept \
  $'### Acceptance criteria\r\n- [ ] a\r\n- [ ] b\r\n\r\n### Other\r\n- [ ] c\r\n' \
  $'### Acceptance criteria\r\n- [x] a\r\n- [x] b\r\n\r\n### Other\r\n- [ ] c\r\n' 2

check crlf-box-alone-at-the-end-of-the-line \
  "$AC"$'- [ ]\r\n' \
  "$AC"$'- [x]\r\n' 1

check mixed-line-endings-are-kept \
  $'### Acceptance criteria\r\n- [ ] a\n- [ ] b\r\n' \
  $'### Acceptance criteria\r\n- [x] a\n- [x] b\r\n' 2

check byte-order-mark-is-kept \
  $'\xEF\xBB\xBF### Acceptance criteria\n- [ ] a\n' \
  $'\xEF\xBB\xBF### Acceptance criteria\n- [x] a\n' 1

check special-characters \
  "$AC"$'- [ ] say "hi" \\ $HOME `x` | y \'z\' <b> &amp; \xC3\xA9\n' \
  "$AC"$'- [x] say "hi" \\ $HOME `x` | y \'z\' <b> &amp; \xC3\xA9\n' 1

check heading-is-case-insensitive-at-any-level \
  $'# acceptance CRITERIA\n- [ ] a\n' \
  $'# acceptance CRITERIA\n- [x] a\n' 1

check heading-with-closing-hashes-and-indent \
  $'   ## Acceptance criteria ##\n- [ ] a\n' \
  $'   ## Acceptance criteria ##\n- [x] a\n' 1

check heading-input-is-matched-whole \
  $'### Acceptance criteria and more\n- [ ] a\n' \
  $'### Acceptance criteria and more\n- [ ] a\n' 0 "$AC_HEADING" 3

check custom-heading \
  $'### Done when\n- [ ] a\n### Acceptance criteria\n- [ ] b\n' \
  $'### Done when\n- [x] a\n### Acceptance criteria\n- [ ] b\n' 1 'Done when'

check not-a-heading-without-a-space \
  $'#Acceptance criteria\n- [ ] a\n' \
  $'#Acceptance criteria\n- [ ] a\n' 0 "$AC_HEADING" 3

check seven-hashes-is-not-a-heading \
  $'####### Acceptance criteria\n- [ ] a\n' \
  $'####### Acceptance criteria\n- [ ] a\n' 0 "$AC_HEADING" 3

check indented-nested-plus-numbered-and-quoted-are-left-alone \
  "$AC"$'+ [ ] plus\n1. [ ] one\n> - [ ] quoted\n  - [ ] nested\n\t- [ ] tab\n- [ ]x\n-  [ ] two spaces\n- [ ] real\n' \
  "$AC"$'+ [ ] plus\n1. [ ] one\n> - [ ] quoted\n  - [ ] nested\n\t- [ ] tab\n- [ ]x\n-  [ ] two spaces\n- [x] real\n' 1

# The candidate edit is blind to Markdown on purpose; the render check refuses
# these (see the proof cases below).
check blind-to-fences-comments-and-setext \
  "$AC"$'```\n- [ ] fenced\n```\n<!--\n- [ ] hidden\n-->\nTitle\n---\n- [ ] after\n' \
  "$AC"$'```\n- [x] fenced\n```\n<!--\n- [x] hidden\n-->\nTitle\n---\n- [x] after\n' 3

# The section is found by lines, not by Markdown (pinned; see the README): a
# setext heading is no start, a fenced "## Other" is an end.
check setext-heading-first-then-atx-heading \
  $'Acceptance criteria\n---\n- [ ] early\n\n## Acceptance criteria\n- [ ] real\n' \
  $'Acceptance criteria\n---\n- [ ] early\n\n## Acceptance criteria\n- [x] real\n' 1

check fenced-heading-ends-the-section-early \
  $'## Acceptance criteria\n- [ ] one\n\n```\n## Other\n```\n- [ ] two\n' \
  $'## Acceptance criteria\n- [x] one\n\n```\n## Other\n```\n- [ ] two\n' 1

check ampersand-heading \
  $'## Q&A\n- [ ] one\n' \
  $'## Q&A\n- [x] one\n' 1 'Q&A'

# --- the proof, against HTML recorded from GitHub ------------------------

# proof CASE K WANT [HEADING]: proof.pl on the recorded old and new renders of CASE.
proof() {
  local c="$1" k="$2" want="$3" heading="${4-$AC_HEADING}" got=0
  perl "$here/proof.pl" "$heading" "$k" "$fixtures/$c.old.html" "$fixtures/$c.new.html" 2> "$work/why" || got=$?
  if [[ "$got" == "$want" ]]; then pass "proof-$c"; else fail "proof-$c: exit $got, want $want: $(cat "$work/why")"; fi
}

# proof_html NAME HEADING K WANT OLD NEW: proof.pl on hand-made HTML.
proof_html() {
  local name="$1" heading="$2" k="$3" want="$4" old_html="$5" new_html="$6" got=0
  printf '%s' "$old_html" > "$work/h.old.html"
  printf '%s' "$new_html" > "$work/h.new.html"
  perl "$here/proof.pl" "$heading" "$k" "$work/h.old.html" "$work/h.new.html" 2> "$work/why" || got=$?
  if [[ "$got" == "$want" ]]; then pass "proof-html-$name"; else fail "proof-html-$name: exit $got, want $want: $(cat "$work/why")"; fi
}
BOX_OFF='<input type="checkbox" id="" disabled="" class="task-list-item-checkbox" aria-label="Incomplete task">'
BOX_ON='<input type="checkbox" id="" disabled="" class="task-list-item-checkbox" aria-label="Completed task" checked="">'
proof plain 2 0
proof nested 1 0
proof blockquote 1 0
proof t-crlf 1 0
proof fence 3 1
proof fenced-fake-heading 1 1
proof html-block 2 1
proof comment 3 1
proof setext 2 1
proof indented-rule 2 1
# The count of changed lines must equal the count of boxes that render as ticked.
proof plain 1 1
proof plain 3 1
# The pinned cases: the proof accepts a partial or later ticking.
proof setext-first 1 0
proof fence-heading-in-section 1 0
proof amp-heading 1 0 'Q&A'
proof marked-heading 1 1 'Done *when*'
# The reviewer's body: the proof refuses it, with a reason free of issue text.
proof inject 2 1
if [[ "$(cat "$work/why")" == *INJECTED* || "$(cat "$work/why")" == *secret* ]]; then fail "proof reason carries issue text: $(cat "$work/why")"; else pass proof-reason-has-no-issue-text; fi

proof_html entity-heading 'Q&A' 1 0 "<h2>Q&amp;A</h2><ul><li>$BOX_OFF a</li></ul>" "<h2>Q&amp;A</h2><ul><li>$BOX_ON a</li></ul>"
proof_html nested-tags-in-heading "$AC_HEADING" 1 0 "<h2><em>Acceptance</em> <code>criteria</code></h2><ul><li>$BOX_OFF a</li></ul>" "<h2><em>Acceptance</em> <code>criteria</code></h2><ul><li>$BOX_ON a</li></ul>"
proof_html attribute-order "$AC_HEADING" 1 0 "<h2>Acceptance criteria</h2><li><input class=\"task-list-item-checkbox\" disabled=\"\" type=\"checkbox\"> a</li>" "<h2>Acceptance criteria</h2><li><input checked=\"\" class=\"task-list-item-checkbox\" disabled=\"\" type=\"checkbox\"> a</li>"
proof_html uppercase-input-is-refused "$AC_HEADING" 1 1 "<h2>Acceptance criteria</h2><li>${BOX_OFF^^} a</li>" "<h2>Acceptance criteria</h2><li>${BOX_ON^^} a</li>"
proof_html other-heading "$AC_HEADING" 1 1 "<h2>Other</h2><li>$BOX_OFF a</li>" "<h2>Other</h2><li>$BOX_ON a</li>"
proof_html heading-between-box-and-section "$AC_HEADING" 1 1 "<h2>Acceptance criteria</h2><h3>Sub</h3><li>$BOX_OFF a</li>" "<h2>Acceptance criteria</h2><h3>Sub</h3><li>$BOX_ON a</li>"
proof_html unticked-box-is-refused "$AC_HEADING" 1 1 "<h2>Acceptance criteria</h2><li>$BOX_ON a</li>" "<h2>Acceptance criteria</h2><li>$BOX_OFF a</li>"
proof_html box-count-differs "$AC_HEADING" 1 1 "<h2>Acceptance criteria</h2><li>$BOX_OFF a</li>" "<h2>Acceptance criteria</h2><li>$BOX_ON a</li><li>$BOX_OFF b</li>"
proof_html changed-text "$AC_HEADING" 1 1 "<h2>Acceptance criteria</h2><li>$BOX_OFF a</li>" "<h2>Acceptance criteria</h2><li>$BOX_ON b</li>"

# --- the GitHub path, against a fake gh ---------------------------------

have_jq=0
if [[ -n "$(type -P jq)" ]]; then have_jq=1; fi

fake_new() {
  fake="$(mktemp -d "$work/fake.XXXXXX")"
  mkdir "$fake/bin"
  cp "$here/fake-gh.sh" "$fake/bin/gh"
  chmod +x "$fake/bin/gh"
  : > "$fake/out"
}

# fake_graph_page PAGE "11:o/r" "13:x/y" ... : one page of the closing issues the
# pull request has; fake_graph is a single page.
fake_graph_page() {
  local page="$1"
  shift
  local issues=("$@")
  jq -n '{data: {repository: {pullRequest: {closingIssuesReferences: {nodes:
    [$ARGS.positional[] | split(":") | {number: (.[0] | tonumber), repository: {nameWithOwner: .[1]}}]}}}}}' --args "${issues[@]}" > "$fake/graphql.$page.json"
}
fake_graph() {
  local issues=("$@")
  fake_graph_page 1 "${issues[@]}"
}

# fake_issue NUMBER STATE BODY [SUFFIX]. A closed issue is closed as completed 30
# seconds after the merge unless REASON ("null" for none) or CLOSED_AT say otherwise.
fake_issue() {
  local closed_at="${CLOSED_AT-2026-11-28T12:00:30Z}" reason="${REASON-completed}"
  local number="$1" state="$2" body="$3" suffix="${4:-}"
  [[ "$state" != open ]] || { closed_at=null; reason=null; }
  jq -n --arg s "$state" --arg b "$body" --arg r "$reason" --arg c "$closed_at" \
    '{state: $s, body: $b, state_reason: (if $r == "null" then null else $r end), closed_at: (if $c == "null" then null else $c end)}' \
    > "$fake/issue-$number${suffix:+.$suffix}.json"
}

# fake_issue_file NUMBER CASE: a closed issue whose body is fixtures/CASE.old.md.
fake_issue_file() {
  local number="$1" case_name="$2"
  jq -n --rawfile b "$fixtures/$case_name.old.md" \
    '{state: "closed", body: $b, state_reason: "completed", closed_at: "2026-11-28T12:00:30Z"}' > "$fake/issue-$number.json"
}

run_tick() {
  tick_rc=0
  tick_out="$(env PATH="$fake/bin:$PATH" FAKE_DIR="$fake" FAKE_REPO=o/r FAKE_PR=7 FAKE_RENDERS="$fixtures" MERGED="${MERGED:-true}" HEAD_REPO="${HEAD_REPO-o/r}" \
    MERGED_AT="${MERGED_AT-2026-11-28T12:00:00Z}" \
    PR_NUMBER=7 REPO=o/r HEADING="${TICK_HEADING-Acceptance criteria}" TRIES="${TICK_TRIES-3}" RETRY_DELAY="${TICK_RETRY_DELAY-0}" GITHUB_OUTPUT="$fake/out" \
    bash "$here/tick-criteria.sh" 2>&1)" || tick_rc=$?
}

expect_line() { # name text
  local name="$1" text="$2"
  if [[ "$tick_out" == *"$text"* ]]; then pass "$name"; else fail "$name: no \"$text\" in output: $tick_out"; fi
}
expect_exit() { # name want
  local name="$1" want="$2"
  if [[ "$tick_rc" == "$want" ]]; then pass "$name"; else fail "$name: exit $tick_rc, want $want: $tick_out"; fi
}
expect_output() { # name want
  local name="$1" want="$2"
  if grep -qxF "edited=$want" "$fake/out"; then pass "$name"; else fail "$name: GITHUB_OUTPUT is $(cat "$fake/out"), want edited=$want"; fi
}
expect_no_patch() { # name number
  local name="$1" number="$2"
  if [[ ! -e "$fake/patch-$number.json" ]]; then pass "$name"; else fail "$name: issue $number was patched"; fi
}
expect_patch_file() { # name number file
  local name="$1" number="$2" file="$3"
  rm -f "$work/got"
  if [[ -e "$fake/patch-$number.json" ]] && jq -j .body "$fake/patch-$number.json" > "$work/got" && cmp -s "$work/got" "$file"; then
    pass "$name"
  else
    fail "$name: recorded body differs from $file"
  fi
}
expect_renders() { # name count
  local name="$1" want="$2" n=0
  [[ ! -e "$fake/renders" ]] || n="$(wc -l < "$fake/renders")"
  if [[ "$((n + 0))" == "$want" ]]; then pass "$name"; else fail "$name: $n render calls, want $want"; fi
}
expect_patch_body() { # name number expected
  local name="$1" number="$2" expected="$3"
  printf '%s' "$expected" > "$work/want"
  rm -f "$work/got"
  if [[ -e "$fake/patch-$number.json" ]] && jq -j .body "$fake/patch-$number.json" > "$work/got" && cmp -s "$work/got" "$work/want"; then
    pass "$name"
  else
    fail "$name: recorded body differs"
    [[ ! -e "$work/got" ]] || diff <(od -c "$work/want") <(od -c "$work/got") || true
  fi
}

if [[ "$have_jq" == 0 ]] && { [[ "${CI:-}" == true ]] || [[ "${CI:-}" == 1 ]]; }; then
  fail "jq is missing and CI is set: the GitHub-path cases must run"
elif [[ "$have_jq" == 0 ]]; then
  echo "SKIP: the GitHub-path cases need jq, which is not installed here (CI runs them)"
else
  # Not merged and fork run with no gh data at all: a call would fail.
  fake_new
  MERGED=false run_tick
  expect_exit not-merged-exits-0 0
  expect_line not-merged-says-so "pull request #7 was not merged; nothing to tick"
  expect_output not-merged-writes-empty-output ""

  fake_new
  HEAD_REPO=x/r run_tick
  expect_exit fork-exits-0 0
  expect_line fork-says-why "is not o/r (a fork or a deleted repository): criteria were not ticked because the token cannot write"
  expect_output fork-writes-empty-output ""

  # A deleted fork has no head repository: it counts as a fork.
  fake_new
  HEAD_REPO='' run_tick
  expect_exit deleted-fork-exits-0 0
  expect_line deleted-fork-says-why "criteria were not ticked because the token cannot write"
  expect_output deleted-fork-writes-empty-output ""

  # An empty heading input is refused before any call, whatever else is true.
  fake_new
  TICK_HEADING='' run_tick
  expect_exit empty-heading-exits-2 2
  expect_line empty-heading-says-why "::error::the heading input must not be empty"
  expect_output empty-heading-writes-empty-output ""

  # TRIES and RETRY_DELAY are plain digits or the run is refused before any call:
  # `[[ -ge ]]` would evaluate a payload as arithmetic, and 08 would read as octal.
  # The last payload would create $work/arith-ran if it were evaluated.
  for bad in 'x' '1.5' '-1' '+2' '08' ' 3' '1234567890' '1+1' "attempt[\$(touch $work/arith-ran)]"; do
    fake_new
    fake_graph 11:o/r
    fake_issue 11 open "$AC_BODY"  # stays open: without the validation the retry loop reaches [[ -ge $TRIES ]]
    TICK_TRIES="$bad" run_tick
    expect_exit "tries-[$bad]-exits-2" 2
    expect_line "tries-[$bad]-says-why" "::error::TRIES must be a whole number of at most nine digits, without a sign or a leading zero"
    expect_output "tries-[$bad]-writes-empty-output" ""
    fake_new
    TICK_RETRY_DELAY="$bad" run_tick
    expect_exit "retry-delay-[$bad]-exits-2" 2
    expect_line "retry-delay-[$bad]-says-why" "::error::RETRY_DELAY must be a whole number of at most nine digits, without a sign or a leading zero"
    expect_output "retry-delay-[$bad]-writes-empty-output" ""
  done
  if [[ ! -e "$work/arith-ran" ]]; then pass arithmetic-payload-not-evaluated; else fail "arithmetic payload was evaluated"; fi
  # An empty value takes the default, and 0 is a whole number: both run on.
  for ok in '' 0 7; do
    fake_new
    TICK_TRIES="$ok" TICK_RETRY_DELAY="$ok" MERGED=false run_tick
    expect_exit "numeric-knob-[$ok]-accepted" 0
  done

  # The GraphQL call fails, or the pull request is null: error, empty output, exit 1.
  fake_new
  : > "$fake/fail-graphql"
  run_tick
  expect_exit graphql-failure-exits-1 1
  expect_line graphql-failure-is-reported "::error::could not read the issues pull request #7 closes"
  expect_output graphql-failure-writes-empty-output ""

  fake_new
  printf '%s' '{"data":{"repository":{"pullRequest":null}}}' > "$fake/graphql.1.json"
  run_tick
  expect_exit null-pull-request-exits-1 1
  expect_line null-pull-request-is-reported "::error::could not read the issues pull request #7 closes"
  expect_output null-pull-request-writes-empty-output ""

  # Two pages of closing issues: both are processed.
  fake_new
  fake_graph_page 1 51:o/r
  fake_graph_page 2 52:o/r
  fake_issue 51 closed "$AC_BODY"
  fake_issue 52 closed "$AC_BODY_B"
  run_tick
  expect_exit two-pages-exit-0 0
  expect_output two-pages-are-both-edited "51,52"

  # A failing read of one issue is reported; the others proceed.
  fake_new
  fake_graph 61:o/r 62:o/r
  fake_issue 61 closed "$AC_BODY"
  fake_issue 62 closed "$AC_BODY_B"
  : > "$fake/fail-get-61"
  run_tick
  expect_exit failed-read-exits-non-zero 1
  expect_line failed-read-is-reported "::error::#61: could not read the issue"
  expect_output failed-read-still-writes-edited "62"
  expect_patch_body issue-after-a-failed-read-is-edited 62 $'### Acceptance criteria\n- [x] b\n'
  expect_no_patch failed-read-is-not-patched 61

  # A null body is an empty body: no section.
  fake_new
  fake_graph 71:o/r
  jq -n '{state: "closed", state_reason: "completed", closed_at: "2026-11-28T12:00:30Z", body: null}' > "$fake/issue-71.json"
  run_tick
  expect_exit null-body-exits-0 0
  expect_line null-body-line "#71: no \"Acceptance criteria\" section"
  expect_no_patch null-body-is-not-patched 71

  # One run covering the edit path and every skip line.
  fake_new
  fake_graph 11:o/r 12:o/r 13:x/y 14:o/r 15:o/r 16:o/r
  body11=$'@leader\n\n### Acceptance criteria\n- [ ] a\n\n'
  body12=$'### Acceptance criteria\r\n- [ ] say "hi" \\ $HOME `x` | y \'z\'\r\n\r\n### TDD Requirements\r\n- [ ] keep\r\n'
  fake_issue 11 closed "$body11"
  fake_issue 12 closed "$body12"
  fake_issue 14 open "$AC_BODY"
  fake_issue 15 closed $'### Other\n- [ ] a\n'
  fake_issue 16 closed "$AC_BODY_TICKED"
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
  if [[ "$(cat "$fake/count-14")" == 3 ]]; then pass open-issue-is-retried-three-times; else fail "open issue fetched $(cat "$fake/count-14") times, want 3"; fi

  # A failed PATCH does not stop the other issues; the job still fails.
  fake_new
  fake_graph 21:o/r 22:o/r
  fake_issue 21 closed "$AC_BODY"
  fake_issue 22 closed "$AC_BODY_B"
  : > "$fake/fail-21"
  run_tick
  expect_exit failed-patch-exits-non-zero 1
  expect_output failed-patch-still-writes-edited "22"
  expect_patch_body later-issue-is-still-edited 22 $'### Acceptance criteria\n- [x] b\n'
  expect_line failed-patch-is-reported "#21"

  # The body changed between the read and the write: leave it alone.
  fake_new
  fake_graph 31:o/r
  fake_issue 31 closed "$AC_BODY" 1
  fake_issue 31 closed $'### Acceptance criteria\n- [ ] a\n- [ ] added meanwhile\n' 2
  run_tick
  expect_exit changed-body-exits-0 0
  expect_line changed-body-line "#31: skipped (body changed since it was read)"
  expect_no_patch changed-body-is-not-patched 31
  expect_output changed-body-edits-nothing ""

  # GitHub may close the issue a moment after the event: a bounded retry.
  fake_new
  fake_graph 41:o/r
  fake_issue 41 open "$AC_BODY" 1
  fake_issue 41 closed "$AC_BODY" 2
  fake_issue 41 closed "$AC_BODY" 3
  run_tick
  expect_output issue-closed-after-a-retry-is-edited "41"
  expect_patch_body issue-closed-after-a-retry-body 41 "$AC_BODY_TICKED"

  # An issue this merge did not close is left alone: closed as not planned, closed
  # before the merge (beyond the 60 s slack), or with times that cannot be compared.
  fake_new
  fake_graph 81:o/r 82:o/r 83:o/r 84:o/r 85:o/r 86:o/r
  body="$AC_BODY"
  REASON=not_planned fake_issue 81 closed "$body"
  CLOSED_AT=2026-11-28T11:50:00Z fake_issue 82 closed "$body"
  CLOSED_AT=2026-11-28T11:59:30Z fake_issue 83 closed "$body"
  CLOSED_AT=null fake_issue 84 closed "$body"
  CLOSED_AT=garbage fake_issue 85 closed "$body"
  REASON=null fake_issue 86 closed "$body"
  run_tick
  expect_exit not-closed-by-this-merge-exits-0 0
  expect_line not-planned-line "#81: skipped (closed as not planned)"
  expect_line closed-before-line "#82: skipped (closed before this merge)"
  expect_line closed-within-the-slack-is-edited "#83: edited"
  expect_line missing-close-time-line "#84: skipped (cannot compare the close time with the merge time)"
  expect_line unparsable-close-time-line "#85: skipped (cannot compare the close time with the merge time)"
  expect_line no-reason-line "#86: skipped (not closed as completed)"
  expect_output only-the-issue-within-the-slack-is-edited "83"
  for n in 81 82 84 85 86; do expect_no_patch "issue-$n-is-not-patched" "$n"; done

  fake_new
  fake_graph 87:o/r
  fake_issue 87 closed "$AC_BODY"
  MERGED_AT='' run_tick
  expect_line missing-merge-time-line "#87: skipped (cannot compare the close time with the merge time)"
  expect_no_patch missing-merge-time-is-not-patched 87

  # A failure with no error line of its own is still named: unreadable JSON, and a
  # re-read that fails just before the write.
  fake_new
  fake_graph 91:o/r 92:o/r
  printf '%s' 'not json' > "$fake/issue-91.json"
  fake_issue 92 closed "$AC_BODY"
  : > "$fake/fail-get-92.2"
  run_tick
  expect_exit unreadable-json-and-failed-reread-exit-1 1
  expect_line unreadable-json-is-named "::error::#91: could not read the state of the issue"
  expect_line failed-reread-is-named "::error::#92: could not re-read the issue before editing"
  expect_no_patch failed-reread-is-not-patched 92

  # The whole path for each recorded case: the issue body is fixtures/CASE.old.md,
  # an accepted edit is PATCHed byte for byte as fixtures/CASE.new.md, a refused
  # one is warned about and not written, and neither is a failure.
  warning="::warning::#9: skipped (GitHub does not render the edit as only ticked boxes in the section)"
  for c in plain nested blockquote t-crlf; do
    fake_new
    fake_graph 9:o/r
    fake_issue_file 9 "$c"
    run_tick
    expect_exit "case-$c-exits-0" 0
    expect_line "case-$c-is-edited" "$EDITED_9"
    expect_patch_file "case-$c-patch-is-the-candidate" 9 "$fixtures/$c.new.md"
    expect_output "case-$c-output" 9
    expect_renders "case-$c-renders-twice" 2
  done
  for c in fence fenced-fake-heading html-block comment setext indented-rule; do
    fake_new
    fake_graph 9:o/r
    fake_issue_file 9 "$c"
    run_tick
    expect_exit "case-$c-exits-0" 0
    expect_line "case-$c-warns" "$warning"
    expect_no_patch "case-$c-is-not-patched" 9
    expect_output "case-$c-writes-no-issue" ""
    expect_renders "case-$c-renders-twice" 2
  done

  # A refusal does not stop the next issue.
  fake_new
  fake_graph 9:o/r 10:o/r
  fake_issue_file 9 fence
  fake_issue_file 10 plain
  run_tick
  expect_exit refusal-then-edit-exits-0 0
  expect_output refusal-then-edit-edits-the-second 10

  # Already ticked and no section need no render at all.
  fake_new
  fake_graph 9:o/r 10:o/r
  fake_issue 9 closed "$AC_BODY_TICKED"
  fake_issue 10 closed $'### Other\n- [ ] a\n'
  run_tick
  expect_renders no-render-without-a-candidate 0

  # A render that fails is an error for that issue, the others proceed.
  fake_new
  fake_graph 9:o/r
  fake_issue_file 9 plain
  : > "$fake/fail-render"
  run_tick
  expect_exit failed-render-exits-1 1
  expect_line failed-render-is-named "::error::#9: could not render the issue body"
  expect_no_patch failed-render-is-not-patched 9

  # The fake itself must reject a render call that is wrong, or the cases above
  # would pass on a broken call.
  fake_new
  fake_render_call() { # JSON, then the flags to gh
    local json="$1"
    shift
    local gh_args=("$@")
    printf '%s' "$json" | env PATH="$fake/bin:$PATH" FAKE_DIR="$fake" FAKE_REPO=o/r FAKE_RENDERS="$fixtures" gh api "${gh_args[@]}" > "$work/fake-call.out" 2>&1
  }
  good='{"text":"### Acceptance criteria\n- [ ] a\n","mode":"gfm","context":"o/r"}'
  if fake_render_call "$good" -X POST markdown --input -; then pass fake-accepts-a-good-render-call; else fail "fake rejects a good render call: $(cat "$work/fake-call.out")"; fi
  if fake_render_call '{"text":"x","context":"o/r"}' -X POST markdown --input -; then fail "fake accepted a render call without mode"; else pass fake-rejects-a-missing-mode; fi
  if fake_render_call '{"text":"x","mode":"markdown","context":"o/r"}' -X POST markdown --input -; then fail "fake accepted mode=markdown"; else pass fake-rejects-another-mode; fi
  if fake_render_call '{"text":"x","mode":"gfm","context":"x/y"}' -X POST markdown --input -; then fail "fake accepted another context"; else pass fake-rejects-another-context; fi
  if fake_render_call '{"mode":"gfm","context":"o/r"}' -X POST markdown --input -; then fail "fake accepted a call without text"; else pass fake-rejects-a-missing-text; fi
  if fake_render_call "$good" -X POST markdown -f mode=gfm -f context=o/r -f text=x; then fail "fake accepted text as an argument"; else pass fake-rejects-text-as-an-argument; fi
  if fake_render_call "$good" -X POST markdown --input - -f mode=gfm; then fail "fake accepted fields next to --input"; else pass fake-rejects-fields-next-to-input; fi
  if fake_render_call "$good" markdown --input -; then fail "fake accepted a GET"; else pass fake-rejects-a-get; fi
  if fake_render_call '{"text":"never recorded","mode":"gfm","context":"o/r"}' -X POST markdown --input -; then fail "fake rendered an unrecorded text"; else pass fake-rejects-an-unrecorded-text; fi

  # Issue text must never reach the log as a workflow command: the heading of
  # fixtures/inject.old.md renders with real newlines and "::error::" lines.
  fake_new
  fake_graph 9:o/r
  fake_issue_file 9 inject
  run_tick
  expect_exit injection-body-exits-0 0
  expect_no_patch injection-body-is-not-patched 9
  if [[ "$tick_out" == *INJECTED* || "$tick_out" == *add-mask* || "$tick_out" == *secret* ]]; then fail "issue text reached the log: $tick_out"; else pass injection-text-is-not-logged; fi
  stray="$(printf '%s\n' "$tick_out" | while IFS= read -r l; do case "$l" in ::*) [[ "$l" == "$warning" ]] || echo "$l" ;; *) ;; esac; done)"  # only lines starting with :: matter; the rest are fine
  if [[ -z "$stray" ]]; then pass no-log-line-starts-with-a-workflow-command-but-the-warning; else fail "stray workflow command: $stray"; fi
  expect_line injection-body-warns "$warning"

  # A heading input with a control character could start a workflow command.
  fake_new
  TICK_HEADING=$'Acceptance criteria\n::error::INJECTED' run_tick
  expect_exit control-character-heading-exits-2 2
  expect_line control-character-heading-says-why "::error::the heading input must not contain a control character"
  if [[ "$tick_out" == *INJECTED* ]]; then fail "heading text reached the log"; else pass control-character-heading-is-not-logged; fi
  expect_output control-character-heading-writes-empty-output ""

  # The section is found by lines (README): a setext heading is no start, a fenced
  # heading is an end; both are accepted, the second ticks only part.
  for c in setext-first fence-heading-in-section; do
    fake_new
    fake_graph 9:o/r
    fake_issue_file 9 "$c"
    run_tick
    expect_exit "case-$c-exits-0" 0
    expect_patch_file "case-$c-patch-is-the-candidate" 9 "$fixtures/$c.new.md"
  done

  # The heading is plain text: "Q&A" ticks, a marked-up heading is refused.
  fake_new
  fake_graph 9:o/r
  fake_issue_file 9 amp-heading
  TICK_HEADING='Q&A' run_tick
  expect_line ampersand-heading-is-edited "$EDITED_9"
  expect_patch_file ampersand-heading-patch 9 "$fixtures/amp-heading.new.md"
  fake_new
  fake_graph 9:o/r
  fake_issue_file 9 marked-heading
  TICK_HEADING='Done *when*' run_tick
  expect_exit marked-up-heading-exits-0 0
  expect_line marked-up-heading-warns "$warning"
  expect_no_patch marked-up-heading-is-not-patched 9

  # Only the second render call fails.
  fake_new
  fake_graph 9:o/r
  fake_issue_file 9 plain
  : > "$fake/fail-render.2"
  run_tick
  expect_exit second-render-failure-exits-1 1
  expect_line second-render-failure-is-named "::error::#9: could not render the issue body"
  expect_no_patch second-render-failure-is-not-patched 9

  # The head repository is compared without regard to case.
  fake_new
  fake_graph 9:o/r
  fake_issue_file 9 plain
  HEAD_REPO=O/R run_tick
  expect_line head-repository-case-is-ignored "$EDITED_9"

  # Closed 60 s before the merge is within the slack, 61 s is not.
  fake_new
  fake_graph 9:o/r 10:o/r
  CLOSED_AT=2026-11-28T11:59:00Z fake_issue 9 closed "$AC_BODY"
  CLOSED_AT=2026-11-28T11:58:59Z fake_issue 10 closed "$AC_BODY"
  run_tick
  expect_line closed-60-seconds-before-is-edited "$EDITED_9"
  expect_line closed-61-seconds-before-is-skipped "#10: skipped (closed before this merge)"

  # No closing issues at all.
  fake_new
  fake_graph
  run_tick
  expect_exit no-issues-exits-0 0
  expect_line no-issues-line "closes no issues"
fi

exit "$rc"
