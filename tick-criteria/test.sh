#!/usr/bin/env bash
# Tests for tick.pl and the not-merged guard of tick-criteria.sh; no GitHub calls.
# Each case is: name, input body, expected body. Strings are $'..' so \r and \n
# are real bytes, and every comparison is byte for byte.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
rc=0

check() {
  local name="$1" input="$2" expected="$3" heading="${4:-Acceptance criteria}" want_exit="${5:-0}" got=0
  printf '%s' "$input" > "$work/in"
  printf '%s' "$expected" > "$work/want"
  HEADING="$heading" perl "$here/tick.pl" < "$work/in" > "$work/out" || got=$?
  if [ "$got" = "$want_exit" ] && cmp -s "$work/out" "$work/want"; then
    echo "OK: $name"
  else
    echo "::error::$name: exit $got (want $want_exit) or output differs"
    diff <(od -c "$work/want") <(od -c "$work/out") || true
    rc=1
  fi
}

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
  $'### Acceptance criteria\n* [ ] star\n  - [ ] nested\n-  [ ] two spaces\n- [ ]no space after is still a box\nplain - [ ] mid line\n1. [ ] numbered\n' \
  $'### Acceptance criteria\n* [x] star\n  - [x] nested\n-  [x] two spaces\n- [x]no space after is still a box\nplain - [ ] mid line\n1. [ ] numbered\n'

check custom-heading \
  $'### Done when\n- [ ] x\n### Acceptance criteria\n- [ ] y\n' \
  $'### Done when\n- [x] x\n### Acceptance criteria\n- [ ] y\n' 'Done when'

check empty-body '' '' 'Acceptance criteria' 3

# Not merged: exit 0 with a clear line and no GitHub call (gh is not on PATH here).
got=0
out="$(MERGED=false PR_NUMBER=7 REPO=o/r HEADING=x GITHUB_OUTPUT="$work/gh-out" PATH=/nonexistent /bin/bash "$here/tick-criteria.sh")" || got=$?
if [ "$got" = 0 ] && [ "$out" = "pull request #7 was not merged; nothing to tick" ]; then
  echo "OK: not-merged"
else
  echo "::error::not-merged: exit $got, output: $out"
  rc=1
fi

exit "$rc"
