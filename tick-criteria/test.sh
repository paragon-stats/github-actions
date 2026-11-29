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
  local name="$1" input="$2" expected="$3" heading="${4-Acceptance criteria}" want_exit="${5:-0}" got=0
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

# HTML comments hide their content. Decision: once a comment that began inside
# the section ends, the section is over for this tool (a wrong tick is worse than
# a missed one), so only boxes before the comment are ticked.
check multi-line-html-comment-stops-the-section \
  "$AC"$'- [ ] a\n<!--\n- [ ] example\n-->\n- [ ] after\n' \
  "$AC"$'- [x] a\n<!--\n- [ ] example\n-->\n- [ ] after\n'

check html-comment-opened-after-text \
  "$AC"$'- [ ] a\nnote <!-- start\n- [ ] x\nend -->\n- [ ] y\n' \
  "$AC"$'- [x] a\nnote <!-- start\n- [ ] x\nend -->\n- [ ] y\n'

check comment-opener-inside-a-code-span-is-not-a-comment \
  $'## Acceptance criteria\n- [ ] a\n`<!--`\n## Other\n- [ ] b\nx -->\n- [ ] c\n' \
  $'## Acceptance criteria\n- [x] a\n`<!--`\n## Other\n- [ ] b\nx -->\n- [ ] c\n'

check comment-closer-inside-a-code-span-does-not-close \
  "$AC"$'- [ ] a\n<!--\n`-->`\n- [ ] x\n-->\n- [ ] y\n' \
  "$AC"$'- [x] a\n<!--\n`-->`\n- [ ] x\n-->\n- [ ] y\n'

check heading-inside-a-comment-is-not-a-heading \
  $'<!--\n### Acceptance criteria\n-->\n- [ ] a\n' \
  $'<!--\n### Acceptance criteria\n-->\n- [ ] a\n' 'Acceptance criteria' 3

# HTML blocks hide their content until the matching close tag; unclosed, to the end.
check pre-block \
  "$AC"$'<pre>\n- [ ] x\n</pre>\n- [ ] y\n' \
  "$AC"$'<pre>\n- [ ] x\n</pre>\n- [x] y\n'

check script-and-style-blocks \
  "$AC"$'<SCRIPT type="x">\n- [ ] x\n</script>\n<style>\n- [ ] z\n</style>\n- [ ] y\n' \
  "$AC"$'<SCRIPT type="x">\n- [ ] x\n</script>\n<style>\n- [ ] z\n</style>\n- [x] y\n'

check unclosed-html-block \
  "$AC"$'- [ ] a\n<script>\n- [ ] x\n- [ ] y\n' \
  "$AC"$'- [x] a\n<script>\n- [ ] x\n- [ ] y\n'

check one-line-pre-and-pre-in-a-code-span-open-nothing \
  "$AC"$'<pre>one</pre>\n\n`<pre>`\n- [ ] a\n' \
  "$AC"$'<pre>one</pre>\n\n`<pre>`\n- [x] a\n'

# A setext title is a paragraph of its own: after a blank line, a heading or the
# start of the body. Anywhere else it never starts a section, but it still ends one.
check setext-title-after-a-text-line-is-not-the-section \
  $'foo\nAcceptance criteria\n===\n- [ ] a\n' \
  $'foo\nAcceptance criteria\n===\n- [ ] a\n' 'Acceptance criteria' 3

check setext-title-after-a-list-item-is-not-the-section \
  $'- x\nAcceptance criteria\n---\n- [ ] a\n' \
  $'- x\nAcceptance criteria\n---\n- [ ] a\n' 'Acceptance criteria' 3

check setext-title-after-a-blank-line-is-the-section \
  $'foo\n\nAcceptance criteria\n===\n- [ ] a\n' \
  $'foo\n\nAcceptance criteria\n===\n- [x] a\n'

check setext-title-in-the-middle-of-a-paragraph-still-ends-the-section \
  "$AC"$'- [ ] a\nfoo\nOut of scope\n---\n- [ ] no\n' \
  "$AC"$'- [x] a\nfoo\nOut of scope\n---\n- [ ] no\n'

# An empty heading input would match an empty heading: refused (exit 4, no output).
check empty-heading-input-is-refused \
  $'###\n- [ ] a\n' '' '' 4
check blank-heading-input-is-refused \
  $'###\n- [ ] a\n' '' '  ' 4

check line-with-a-comment-is-never-ticked \
  "$AC"$'- [ ] a <!-- note -->\n- [ ] b\n' \
  "$AC"$'- [ ] a <!-- note -->\n- [x] b\n'

check heading-with-a-comment-still-ends-the-section \
  "$AC"$'- [ ] a\n### Out of scope <!-- x -->\n- [ ] no\n' \
  "$AC"$'- [x] a\n### Out of scope <!-- x -->\n- [ ] no\n'

check comment-marker-inside-a-fence-opens-nothing \
  "$AC"$'```\n<!--\n```\n- [ ] y\n' \
  "$AC"$'```\n<!--\n```\n- [x] y\n'

# Decision: a box indented four or more columns (or by a tab) is code and is
# never ticked. A fence that is indented or after a list marker ends in ways that
# depend on list nesting, so the tool gives up there: nothing after it is ticked.
check indented-code-is-not-ticked \
  "$AC"$'    - [ ] code\n\t- [ ] tab code\n- [ ] real\n' \
  "$AC"$'    - [ ] code\n\t- [ ] tab code\n- [x] real\n'

check fence-inside-a-list-item-stops-ticking \
  "$AC"$'- [ ] a\n- item\n  ```\n  - [ ] in\n  ```\n- [ ] out\n' \
  "$AC"$'- [x] a\n- item\n  ```\n  - [ ] in\n  ```\n- [ ] out\n'

# Give up on ambiguity (nothing more is ticked).
check fence-after-a-comment-on-the-same-line \
  $'## Acceptance criteria\n<!-- c --> ```\n- [ ] a\n```\n- [ ] b\n' \
  $'## Acceptance criteria\n<!-- c --> ```\n- [ ] a\n```\n- [ ] b\n'

check fence-after-a-pre-on-the-same-line \
  $'## Acceptance criteria\n<pre>x</pre> ```\n- [ ] a\n```\n- [ ] b\n' \
  $'## Acceptance criteria\n<pre>x</pre> ```\n- [ ] a\n```\n- [ ] b\n'

check fence-inside-an-html-block-backticks \
  $'## Acceptance criteria\n<div>\n```\n\n- [ ] a\n```\n\n- [ ] b\n' \
  $'## Acceptance criteria\n<div>\n```\n\n- [ ] a\n```\n\n- [ ] b\n'

check fence-inside-an-html-block-tildes \
  $'## Acceptance criteria\n<div>\n~~~\n\n- [ ] a\n~~~\n\n- [ ] b\n' \
  $'## Acceptance criteria\n<div>\n~~~\n\n- [ ] a\n~~~\n\n- [ ] b\n'

check list-fence-ended-by-a-dedent-then-a-lookalike \
  $'## Acceptance criteria\n- ```\n</div>\n   ```\n- [ ] b\n' \
  $'## Acceptance criteria\n- ```\n</div>\n   ```\n- [ ] b\n'

check numbered-list-fence-and-a-longer-fence \
  $'## Acceptance criteria\n1. ```\n# Acceptance criteria\n````\n  - [ ] d\n' \
  $'## Acceptance criteria\n1. ```\n# Acceptance criteria\n````\n  - [ ] d\n'

check list-fence-after-a-blockquote-marker \
  $'## Acceptance criteria\n>\n- ```\n<pre>\n  ```\n- [ ] b\n' \
  $'## Acceptance criteria\n>\n- ```\n<pre>\n  ```\n- [ ] b\n'

check indented-tilde-fence-then-html-and-a-quote \
  $'## Acceptance criteria\ntext\n- [ ] a\n  ~~~\n<a href="x">\n~~~\n> - [ ] q\n- [ ] b\n' \
  $'## Acceptance criteria\ntext\n- [x] a\n  ~~~\n<a href="x">\n~~~\n> - [ ] q\n- [ ] b\n'

check equals-line-after-indented-code-is-ambiguous \
  $'## Acceptance criteria\n    - [ ] f\n===\n---\n  - [ ] d\n---\n' \
  $'## Acceptance criteria\n    - [ ] f\n===\n---\n  - [ ] d\n---\n'

check lone-hyphen-and-two-hyphens-are-ambiguous \
  "$AC"$'- [ ] a\n\n--\n- [ ] b\n' \
  "$AC"$'- [x] a\n\n--\n- [ ] b\n'

# An indented --- (or ===) right under a box is a setext underline inside the list
# item: the item is a heading. The box before it is not ticked and the tool gives up.
check indented-hyphens-under-a-dash-box \
  $'## Acceptance criteria\n- [ ] b\n  ---\n- [ ] c\n' \
  $'## Acceptance criteria\n- [ ] b\n  ---\n- [ ] c\n'

check indented-hyphens-under-a-star-box \
  $'## Acceptance criteria\n* [ ] c\n  ---\n' \
  $'## Acceptance criteria\n* [ ] c\n  ---\n'

check indented-hyphens-under-an-empty-box \
  $'## Acceptance criteria\n- [ ]\n  ---\n' \
  $'## Acceptance criteria\n- [ ]\n  ---\n'

check indented-equals-under-a-box-keeps-earlier-ticks \
  "$AC"$'- [ ] a\n- [ ] b\n  ===\n- [ ] c\n' \
  "$AC"$'- [x] a\n- [ ] b\n  ===\n- [ ] c\n'

check column-0-hyphens-between-boxes-keep-ticking \
  "$AC"$'- [ ] a\n---\n- [ ] b\n' \
  "$AC"$'- [x] a\n---\n- [x] b\n'

# Ambiguity before any section: the whole body is left alone (exit 5).
check ambiguous-fence-before-the-section \
  $'<!-- c --> ```\n## Acceptance criteria\n- [ ] a\n' \
  $'<!-- c --> ```\n## Acceptance criteria\n- [ ] a\n' 'Acceptance criteria' 5

check list-fence-before-the-section \
  $'- ```\n## Acceptance criteria\n- [ ] a\n```\n' \
  $'- ```\n## Acceptance criteria\n- [ ] a\n```\n' 'Acceptance criteria' 5

check equals-line-before-the-section \
  $'Intro\n\n===\n## Acceptance criteria\n- [ ] a\n' \
  $'Intro\n\n===\n## Acceptance criteria\n- [ ] a\n' 'Acceptance criteria' 5

# Decision: a fence-looking line indented four or more columns with no list marker
# is either indented code or a fence inside a list item whose content indent this
# tool does not track. It is not taken as a fence (that inverts the state when a
# later real fence "closes" it); instead nothing more is ticked in the body.
check indented-fence-lookalike-stops-ticking \
  "$AC"$'- [ ] a\n    ```\n- [ ] b\n' \
  "$AC"$'- [x] a\n    ```\n- [ ] b\n'

check indented-fence-lookalike-then-a-real-fence \
  $'## Acceptance criteria\n    ```\n```\n- [ ] example\n```\n- [ ] x\n' \
  $'## Acceptance criteria\n    ```\n```\n- [ ] example\n```\n- [ ] x\n'

check tab-indented-fence-lookalike-stops-ticking \
  "$AC"$'- [ ] a\n\t```\n- [ ] b\n' \
  "$AC"$'- [x] a\n\t```\n- [ ] b\n'

check fence-in-a-list-item-with-deep-content-indent-stops-ticking \
  "$AC"$'- [ ] a\n- item\n\n    ```\n    - [ ] in\n    ```\n- [ ] y\n' \
  "$AC"$'- [x] a\n- item\n\n    ```\n    - [ ] in\n    ```\n- [ ] y\n'

# A byte-order mark is kept and does not hide the heading.
check byte-order-mark \
  $'\xef\xbb\xbf### Acceptance criteria\n- [ ] a\n' \
  $'\xef\xbb\xbf### Acceptance criteria\n- [x] a\n'

# Decision: only the first matching section is ticked.
check heading-twice-ticks-the-first-only \
  "$AC"$'- [ ] a\n### Other\n'"$AC"$'- [ ] b\n' \
  "$AC"$'- [x] a\n### Other\n'"$AC"$'- [ ] b\n'

# A fence closes on its own character, at least as long, indented at most three
# spaces; a closer-looking line indented four or more is content. When the opener
# was indented or came after a list marker the closer's indent cannot be known, so
# such a line stops the ticking instead.
check closer-indented-four-is-content-in-a-top-level-fence \
  $'## Acceptance criteria\n```md\n    ```\n- [ ] fake\n```\n- [ ] real\n' \
  $'## Acceptance criteria\n```md\n    ```\n- [ ] fake\n```\n- [x] real\n'

check closer-with-a-tab-is-content-in-a-top-level-fence \
  "$AC"$'```\n\t```\n- [ ] fake\n```\n- [ ] real\n' \
  "$AC"$'```\n\t```\n- [ ] fake\n```\n- [x] real\n'

check closer-indented-three-closes-a-top-level-fence \
  "$AC"$'```\n   ```\n- [ ] x\n' \
  "$AC"$'```\n   ```\n- [x] x\n'

check closer-indented-four-after-a-list-marker-stops-ticking \
  "$AC"$'- [ ] a\n- ```\n    ```\n- [ ] b\n```\n- [ ] c\n' \
  "$AC"$'- [x] a\n- ```\n    ```\n- [ ] b\n```\n- [ ] c\n'

check closer-indented-four-after-an-indented-opener-stops-ticking \
  "$AC"$'- [ ] a\n  ```\n    ```\n- [ ] b\n' \
  "$AC"$'- [x] a\n  ```\n    ```\n- [ ] b\n'

# Other HTML blocks: a line that starts with a tag hides the lines up to the next
# blank line. A heading inside one still ends a section but cannot start one.
check html-block-hides-boxes-until-a-blank-line \
  "$AC"$'<div>\n- [ ] x\n</div>\n\n- [ ] y\n' \
  "$AC"$'<div>\n- [ ] x\n</div>\n\n- [x] y\n'

check details-then-a-blank-line-then-a-list-is-ticked \
  "$AC"$'<details>\n<summary>s</summary>\n\n- [ ] a\n- [ ] b\n\n</details>\n' \
  "$AC"$'<details>\n<summary>s</summary>\n\n- [x] a\n- [x] b\n\n</details>\n'

check heading-inside-an-html-block-cannot-start-the-section \
  $'<div>\n## Acceptance criteria\n\n- [ ] a\n' \
  $'<div>\n## Acceptance criteria\n\n- [ ] a\n' 'Acceptance criteria' 3

check heading-inside-an-html-block-still-ends-the-section \
  "$AC"$'- [ ] a\n<div>\n## Other\n\n- [ ] no\n' \
  "$AC"$'- [x] a\n<div>\n## Other\n\n- [ ] no\n'

# A byte-order mark counts on the first line only.
check byte-order-mark-mid-body-is-not-a-box-prefix \
  "$AC"$'- [ ] a\n\xef\xbb\xbf- [ ] b\n' \
  "$AC"$'- [x] a\n\xef\xbb\xbf- [ ] b\n'

check byte-order-mark-mid-body-is-not-a-heading \
  $'x\n\xef\xbb\xbf### Acceptance criteria\n- [ ] a\n' \
  $'x\n\xef\xbb\xbf### Acceptance criteria\n- [ ] a\n' 'Acceptance criteria' 3

# A line that begins with a region opener may end a section but not start one.
check comment-glued-to-a-heading-cannot-start-the-section \
  $'<!-- x -->## Acceptance criteria\n- [ ] a\n' \
  $'<!-- x -->## Acceptance criteria\n- [ ] a\n' 'Acceptance criteria' 3

check comment-glued-to-a-heading-still-ends-the-section \
  "$AC"$'- [ ] a\n<!-- x -->## Other\n- [ ] b\n' \
  "$AC"$'- [x] a\n<!-- x -->## Other\n- [ ] b\n'

# Left alone on purpose: + bullets, numbered items, blockquotes, a marker after an
# unbalanced backtick (a comment may open, which stops the ticking).
check plus-numbered-and-quoted-boxes-are-left-alone \
  "$AC"$'+ [ ] plus\n1. [ ] one\n> - [ ] quoted\n- [ ] real\n' \
  "$AC"$'+ [ ] plus\n1. [ ] one\n> - [ ] quoted\n- [x] real\n'

check marker-after-an-unbalanced-backtick-opens-a-comment \
  "$AC"$'- [ ] a\nlone ` then <!--\n- [ ] x\n-->\n- [ ] y\n' \
  "$AC"$'- [x] a\nlone ` then <!--\n- [ ] x\n-->\n- [ ] y\n'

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

# fake_graph_page PAGE "11:o/r" "13:x/y" ... : one page of the closing issues the
# pull request has; fake_graph is a single page.
fake_graph_page() {
  local page="$1"
  shift
  jq -n '{data: {repository: {pullRequest: {closingIssuesReferences: {nodes:
    [$ARGS.positional[] | split(":") | {number: (.[0] | tonumber), repository: {nameWithOwner: .[1]}}]}}}}}' --args "$@" > "$fake/graphql.$page.json"
}
fake_graph() { fake_graph_page 1 "$@"; }

# fake_issue NUMBER STATE BODY [SUFFIX]. A closed issue is closed as completed 30
# seconds after the merge unless REASON ("null" for none) or CLOSED_AT say otherwise.
fake_issue() {
  local closed_at="${CLOSED_AT-2026-11-28T12:00:30Z}" reason="${REASON-completed}"
  [ "$2" != open ] || { closed_at=null; reason=null; }
  jq -n --arg s "$2" --arg b "$3" --arg r "$reason" --arg c "$closed_at" \
    '{state: $s, body: $b, state_reason: (if $r == "null" then null else $r end), closed_at: (if $c == "null" then null else $c end)}' \
    > "$fake/issue-$1${4:+.$4}.json"
}

run_tick() {
  tick_rc=0
  tick_out="$(env PATH="$fake/bin:$PATH" FAKE_DIR="$fake" FAKE_REPO=o/r FAKE_PR=7 MERGED="${MERGED:-true}" HEAD_REPO="${HEAD_REPO-o/r}" \
    MERGED_AT="${MERGED_AT-2026-11-28T12:00:00Z}" \
    PR_NUMBER=7 REPO=o/r HEADING="${TICK_HEADING-Acceptance criteria}" RETRY_DELAY=0 GITHUB_OUTPUT="$fake/out" \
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
  HEAD_REPO=x/r run_tick
  expect_exit fork-exits-0 0
  expect_line fork-says-why "is not o/r (a fork or a deleted repository): criteria were not ticked because the token cannot write"
  expect_output fork-writes-empty-output ""

  # A deleted fork has no head repository: it counts as a fork.
  fake_new
  HEAD_REPO= run_tick
  expect_exit deleted-fork-exits-0 0
  expect_line deleted-fork-says-why "criteria were not ticked because the token cannot write"
  expect_output deleted-fork-writes-empty-output ""

  # An empty heading input is refused before any call, whatever else is true.
  fake_new
  TICK_HEADING= run_tick
  expect_exit empty-heading-exits-2 2
  expect_line empty-heading-says-why "::error::the heading input must not be empty"
  expect_output empty-heading-writes-empty-output ""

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
  fake_issue 51 closed $'### Acceptance criteria\n- [ ] a\n'
  fake_issue 52 closed $'### Acceptance criteria\n- [ ] b\n'
  run_tick
  expect_exit two-pages-exit-0 0
  expect_output two-pages-are-both-edited "51,52"

  # A failing read of one issue is reported; the others proceed.
  fake_new
  fake_graph 61:o/r 62:o/r
  fake_issue 61 closed $'### Acceptance criteria\n- [ ] a\n'
  fake_issue 62 closed $'### Acceptance criteria\n- [ ] b\n'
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

  # An issue this merge did not close is left alone: closed as not planned, closed
  # before the merge (beyond the 60 s slack), or with times that cannot be compared.
  fake_new
  fake_graph 81:o/r 82:o/r 83:o/r 84:o/r 85:o/r 86:o/r
  body=$'### Acceptance criteria\n- [ ] a\n'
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
  fake_issue 87 closed $'### Acceptance criteria\n- [ ] a\n'
  MERGED_AT= run_tick
  expect_line missing-merge-time-line "#87: skipped (cannot compare the close time with the merge time)"
  expect_no_patch missing-merge-time-is-not-patched 87

  # A failure with no error line of its own is still named: unreadable JSON, and a
  # re-read that fails just before the write.
  fake_new
  fake_graph 91:o/r 92:o/r
  printf '%s' 'not json' > "$fake/issue-91.json"
  fake_issue 92 closed $'### Acceptance criteria\n- [ ] a\n'
  : > "$fake/fail-get-92.2"
  run_tick
  expect_exit unreadable-json-and-failed-reread-exit-1 1
  expect_line unreadable-json-is-named "::error::#91: could not read the state of the issue"
  expect_line failed-reread-is-named "::error::#92: could not re-read the issue before editing"
  expect_no_patch failed-reread-is-not-patched 92

  # Ambiguous Markdown before the section: the issue is left alone and named.
  fake_new
  fake_graph 101:o/r
  fake_issue 101 closed $'- ```\n### Acceptance criteria\n- [ ] a\n'
  run_tick
  expect_exit ambiguous-body-exits-0 0
  expect_line ambiguous-body-line "#101: skipped (ambiguous Markdown before the section)"
  expect_no_patch ambiguous-body-is-not-patched 101

  # No closing issues at all.
  fake_new
  fake_graph
  run_tick
  expect_exit no-issues-exits-0 0
  expect_line no-issues-line "closes no issues"
fi

exit "$rc"
