# github-actions

Reusable composite Actions shared across the `paragon-stats` org.

One implementation per concern, called from every repo that needs it, so the
same rule cannot drift between repos written in different languages.

## Actions

| Action | Purpose |
| --- | --- |
| [`check-commit-message`](check-commit-message/) | Validate a commit subject follows Conventional Commits, and that release-triggering types touch product code. |
| [`branch-name`](branch-name/) | Validate a branch name follows `<type>/<issue#>-<short-kebab-summary>`. |
| [`tick-criteria`](tick-criteria/) | When a pull request merges, tick the "Acceptance criteria" boxes of the issues it closes. |
| [`release`](release/) | Cut a release with python-semantic-release, tag-only: bump from Conventional Commits, GPG-signed tag, GitHub Release. The org's release tool. |

## Usage

Pin at the granularity you want. `@latest`, `@vX`, and `@vX.Y` float to the
newest matching release (moved automatically on every release); `@vX.Y.Z` and
commit SHAs never move. Strictest wins for supply-chain caution: the org's own
repos pin `@<full-sha>  # vX.Y.Z`.

| Ref | Moves | You get |
| --- | --- | --- |
| `@<sha>  # vX.Y.Z` | never | exactly that commit (org house style) |
| `@vX.Y.Z` | never | exactly that release |
| `@vX.Y` | on patches | bug fixes only |
| `@vX` | on minors + patches | new features, no breaking changes |
| `@latest` | on every release | everything, including majors |

```yaml
- uses: paragon-stats/github-actions/branch-name@v2
  with:
    branch: ${{ github.event.pull_request.head.ref }}
```

```yaml
- uses: paragon-stats/github-actions/check-commit-message@v2
  with:
    message-file: /tmp/commit-msg.txt
    changed-paths: ${{ steps.changed.outputs.paths }}
```

Every input has a default, so a repo only passes what differs from it.
`check-commit-message` takes `product-path`, which is `src/` by default and must
be set by repos that keep product code elsewhere.

## Commit types

[`commit-types.txt`](commit-types.txt) is the org's single source of truth for
the accepted Conventional Commit types and the version bump each one triggers:

```
feat        minor
fix         patch
perf        patch
security    patch
revert      patch
```

...and `none` for `docs`, `chore`, `ci`, `refactor`, `test`, `style`, `build`.

Both actions read it when their `types` input is empty, so the list lives in one
tagged artifact instead of being restated per repo. Consumers declare their own
release config natively and diff it against this file in CI, so drift fails the
build rather than shipping.

Every type whose bump is not `none` must touch `product-path` -
`check-commit-message` derives that guard from the bump column, so a
workflow-hardening `security:` commit or a `perf:` tweak to CI that changes
nothing under `src/` cannot cut a release. A consequence: `revert(ci):` is
invalid - reverting a CI change is written as a `ci:` commit, and `revert` is
reserved for reverting product code. A repo that overrides `types` must
override `release-triggering-types` too - enforced with exit 2, since a bare
list carries no bump data. Patterns that do not compile also exit 2: a guard
never fails open on a typo'd regex.

Git's generated subjects (`Merge `, `Revert `, `fixup!`, `squash!`) are exempt
by default. A repo that wants hand-written `revert(scope):` subjects instead of
git's `Revert "…"` narrows `exempt-pattern` to drop `Revert `.

## Release automation

The [`release`](release/) action is the org's release tool: on push to the
default branch it computes the bump from Conventional Commits since the last
`v*` tag (per the fact-set above), pushes a GPG-signed tag, and creates the
GitHub Release. Tag-only by design — no changelog file, no release PR, no bot
commit — so it works under rulesets that forbid pushes to the default branch.

A consuming repo must provide (all enforced fail-closed by the action):

1. **A checkout with history, tags, and credentials** — `fetch-depth: 0` and
   the default persisted credentials on that one checkout (the tag push needs
   them; scope your zizmor `artipacked` ignore to that workflow file).
2. **A seed tag** — at least one `vX.Y.Z` tag (`v0.0.0` for a new repo).
3. **Bump policy in `pyproject.toml`** — the action ships the mechanism; the
   repo declares the policy, and should drift-check it against the fact-set:

   ```toml
   [tool.semantic_release]
   allow_zero_version = true   # 0.x until a deliberate 1.0
   major_on_zero = false

   [tool.semantic_release.commit_parser_options]
   allowed_tags = ["build", "chore", "ci", "docs", "feat", "fix", "perf", "refactor", "revert", "security", "style", "test"]
   minor_tags = ["feat"]
   patch_tags = ["fix", "perf", "security", "revert"]
   ```

4. **`gpg-private-key`** — the org's passphrase-less signing key secret;
   empty means unsigned tags.
5. **`vcs-release` choice** — `'true'` (default) lets the action create the
   Release; `'false'` pushes the tag only, for repos with **immutable
   releases** that attach build assets: their publish job creates the Release
   itself (draft, assets, then published) in the same workflow, since a
   GITHUB_TOKEN-created Release fires no other workflows. Reference
   implementation: `paragon-stats/.github/workflows/release.yml`.

Outputs `released` and `tag` drive downstream jobs (`needs:` + `if:`).
Planned: `force-level` and prerelease inputs for deliberate 1.0/2.0 cuts and
rc rehearsals (#1).

## Ticking acceptance criteria

The [`tick-criteria`](tick-criteria/) action ticks the "Acceptance criteria"
boxes of every issue a pull request closes, once the pull request **merges**. A
merge needs every required check green and the criteria are written to be
provable by those checks, so the merge is the proof.

- **Trigger:** `pull_request` with type `closed`, and only when
  `github.event.pull_request.merged == true`. The action checks the flag too and
  exits 0 with a line when the pull request was not merged.
- **Issues:** read from GitHub's `closingIssuesReferences` on the pull request,
  never parsed from text, and every page of them is read. An issue in another
  repository is skipped. Only an issue this merge closed is ticked: it must be
  closed (one that a pull request merged into a non-default branch leaves open is
  skipped, `skipped (still open)`), closed as completed (`skipped (closed as not
  planned)`, `skipped (not closed as completed)`), and closed no earlier than 60
  seconds before the pull request's `merged_at` (`skipped (closed before this
  merge)`). The 60 seconds only cover clock skew and rounding, since GitHub closes
  the issue as part of the merge. A missing or unreadable time on either side
  skips the issue (`skipped (cannot compare the close time with the merge time)`).
  GitHub documents no ordering between the merge's `closed` event and the issue
  closing, so an open issue is re-read up to three times, five seconds apart,
  before it is skipped.
- **Section:** the heading named by `heading` (default `Acceptance criteria`),
  matched case-insensitively at any heading level (ATX or setext), up to the next
  heading of any level or the end of the body. Only the first section with that
  heading is ticked. Inside it `- [ ]` and `* [ ]` become `- [x]` and `* [x]`
  when whitespace or the end of the line follows the box. Other sections, such as
  "TDD Requirements", are untouched, and so is everything else in the body, line
  endings and a byte-order mark included. An issue whose body does not change is
  not edited, and one whose body changed between the read and the write is
  skipped.
- **When in doubt, no tick.** The text is not parsed as full CommonMark; where a
  line could be code or hidden, nothing is ticked.
  - A box is never ticked inside a fenced code block (`` ``` `` or `~~~`, matched
    by character and length; unclosed runs to the end), or when indented four or
    more spaces or by a tab (indented code, so nested boxes that deep are left
    alone). Only a fence at column 0 is tracked. It closes on the same character,
    at least as long, indented at most three spaces; a closer-looking line
    indented four or more is content.
  - The tool gives up rather than model more Markdown: nothing more is ticked
    from a fence-looking line that is indented or after a list marker (its end
    depends on list nesting and dedents, so a fence inside a list item stops the
    ticking), from a fence-looking line inside an HTML block or on a line that
    held a comment or block tag (the pairing of fences would be unknowable), and
    from a line of only `=` signs, one or two hyphens, a lone hyphen or an
    indented `---` that does not underline a plain text line (only a `---` of
    three or more hyphens at column 0 is a thematic break). The box right above
    such a line is not ticked either, since the line would underline its list
    item. If that happens before the section has
    started, the whole body is left alone (`skipped (ambiguous Markdown before the
    section)`).
  - HTML comments and `<pre>`, `<script>`, `<style>` and `<textarea>` blocks hide
    their content, as does a line holding any part of one; markers inside an
    inline code span are ignored, but a marker after an unbalanced backtick
    counts, so a comment may open there. An unclosed block hides the rest of the
    body. Once a comment that began inside the section ends, nothing more is
    ticked, so a commented example at the top of the section also stops the
    ticking after it (the cost of not trusting where the comment ended).
  - Any other HTML block (a line that starts, after up to three spaces, with `<`
    and a letter or `/`) hides its lines up to the next blank line, so boxes in
    `<div>` are left alone while `<details>`, a blank line and a list tick. A
    heading inside an HTML block, or glued after a comment or block opener, may
    end a section but never starts one.
  - Only `-` and `*` bullets are boxes: `+` bullets, numbered items and boxes in a
    blockquote are never ticked. A byte-order mark counts on the first line of the
    body only.
  - A `---` or `===` right under a text line is a setext heading and ends the
    section. A setext title can start the section only after a blank line, a
    heading or the start of the body, and never when it is a list item. A `---`
    after a blank line or a list item is a thematic break and does not end it.
  - An empty `heading` input is refused (exit 2), since it would match an empty
    heading.
- **Forks:** on a `pull_request` from a fork the token is read-only, so when the
  head repository is not this repository (a deleted fork counts, its head
  repository is gone) the action exits 0 with a line saying criteria were not
  ticked. Do not switch the caller to `pull_request_target` to get around it.
- **Failures:** one issue failing (read or write) does not stop the others;
  `edited` is still written and the step then fails. If the closing issues cannot
  be read at all (the call fails or the pull request is gone), `edited` is empty,
  an error line is printed and the step fails.
- **Log:** one line per issue: `edited`, `already ticked`, `no "<heading>"
  section`, `skipped (other repository: ...)`, one of the `skipped (...)` lines
  above for an issue this merge did not close, or `skipped (body changed since it
  was read)`; and `pull request #N closes no issues` when it has none.
- **Permissions:** the token needs `issues: write` and `pull-requests: read`.
- **Output:** `edited`, the comma-separated numbers of the issues edited.

```yaml
on:
  pull_request:
    types: [closed]

permissions:
  issues: write
  pull-requests: read

# Two runs for one pull request would race on the same issue bodies.
concurrency:
  group: criteria-${{ github.event.pull_request.number }}
  cancel-in-progress: false

jobs:
  criteria:
    if: github.event.pull_request.merged == true
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - uses: paragon-stats/github-actions/tick-criteria@<sha>  # vX.Y.Z
        with:
          github-token: ${{ secrets.GITHUB_TOKEN }}
```

The action does not trigger other workflows. The merged pull request's body
still shows the unticked copy that `pr-summary` made; a caller that wants it
refreshed adds a step after this one that runs
`gh workflow run pr-summary.yml -f pr="$PR_NUMBER"` (needs `actions: write`;
pass the number through `env:`), using the `workflow_dispatch` input that
`pr-summary` already has.

## Consumer notes

- A vendored copy of `check-commit-message.sh` (for a git hook) must vendor
  `commit-types.txt` beside it, or set `TYPES_FILE` to point at it.
- Vendoring from a Windows clone (`core.filemode=false`) records the script
  `100644`; run `git update-index --chmod=+x` on the vendored copy or invoke it
  via `bash`. The action path already invokes via `bash`.
- Consumers that delete their native validators depend on this repo's test
  matrix as their only coverage of commit validation. Removing matrix cases is
  a breaking change.

## Design

Composite bash, not container actions: these need only `bash`, `grep`, `sed`,
and for `tick-criteria` also `perl`, `jq` and `gh`, all present on every
runner. An image would add supply-chain surface for
nothing. Container actions are reserved for tools absent from the runner, and
are built `FROM scratch` around a single static binary when they are needed.

## License

Apache-2.0.
