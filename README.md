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
   empty means unsigned tags. The tagger is the tool's `commit_author`
   (default `semantic-release <semantic-release>`), not the runner's git
   identity: set `commit_author = "Name <address>"` in your own
   `[tool.semantic_release]` to the name and address on the signing key's user
   id, or GitHub shows the tags as not Verified.
5. **`vcs-release` choice** — `'true'` (default) lets the action create the
   Release; `'false'` pushes the tag only, for repos with **immutable
   releases** that attach build assets: their publish job creates the Release
   itself (draft, assets, then published) in the same workflow, since a
   GITHUB_TOKEN-created Release fires no other workflows. Reference
   implementation: `paragon-stats/.github/workflows/release.yml`.

Outputs `released` and `tag` drive downstream jobs (`needs:` + `if:`). Both
are the values python-semantic-release writes to `GITHUB_OUTPUT`: `released`
is `true` when the run cut a tag, else `false`; `tag` is the new tag when it
did, else the latest release tag the tool bumps from (a prerelease tag is
passed over). The step fails if the tool wrote no outputs (the remote type is
not GitHub, or the branch is outside its release groups). If the step fails
after tagging (the push is refused, or creating the GitHub Release fails),
`released` and `tag` may already be set, so gate on the step's success as well
as on `released`.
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
  matched case-insensitively at any heading level. The `heading` is plain text,
  compared with the heading as written in the body: one with Markdown or HTML
  markup (`Done *when*`, `Q&A <b>`) renders differently from how it is written and
  is always refused; `Q&A` works. The edit reads lines, not Markdown: the first
  line that looks like an ATX heading (`#` to `######` at column 0 to 3) with that
  text starts the section and the next such line ends it, even when Markdown
  hides it (inside a fence) or shows another one (a setext heading, one in a
  blockquote). Within it only lines that start, with no indentation, with `- [ ] `
  or `* [ ] ` (or the box alone at the end of the line) are ticked. Other
  sections, such as "TDD Requirements", are untouched, and so is every other byte
  of the body, line endings and a byte-order mark included. An issue whose body
  does not change is not edited, and one whose body changed between the read and
  the write is skipped. An empty `heading` input, or one containing a control
  character, is refused (exit 2).
- **Proof by GitHub's renderer.** The edit is made without reading Markdown: a
  fence, an HTML block, a comment or a setext heading is not recognised, on
  purpose. Instead GitHub's own renderer (`POST /markdown`, `mode=gfm`) renders the
  body before and after the edit, and the edit is written only when the two
  documents are identical except that exactly as many task checkboxes became
  checked as lines were changed, every one of them under a heading whose text is
  the `heading` input, with no checkbox lost or gained. A box that GitHub does not
  show as a task item (in a code block, an HTML block or a comment) changes the
  rendered text or nothing at all, so the edit is refused; so is a box that the
  renderer places under another heading, such as one after a setext heading
  (`Title` over `---`). A box that is a task item but is indented, nested, in a
  blockquote or after a `+` bullet is simply not matched by the edit and stays
  unticked.
- **What the proof does not guarantee:** that every ticked box is a real task item
  under a heading with that text, and nothing more. Not that the whole section is
  ticked. When Markdown hides the section's start or end from the line reader,
  the edit can tick a later section instead (a setext `Acceptance criteria`
  heading above an ATX one ticks the ATX one), or stop early (a `## Other` line
  inside a fence ends the section there, leaving the boxes after it unticked).
  Both pass the proof, so the ticking is incomplete and the log says `edited`
  with no warning. A box left unticked is never a wrong tick.
- **Runner:** a Linux runner, with bash 4, `perl`, `jq` and `gh` (all on
  GitHub-hosted Ubuntu runners). `jq` must write LF line endings, so a Windows
  runner is not supported.
- **Cost:** two extra API calls per issue that has something to tick (the render
  of the old and of the new body), none otherwise.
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
  was read)`; and `pull request #N closes no issues` when it has none. An issue
  whose edit the renderer does not show as only ticked boxes of the section is
  left alone with the annotation `::warning::#N: skipped (GitHub does not render
  the edit as only ticked boxes in the section)` and a line giving the reason; it
  is a skip, not a failure, so the step still passes. A render call that fails is
  an error for that issue (`could not render the issue body`) and fails the step.
- **Permissions:** the token needs `issues: write` and `pull-requests: read`.
  The render call needs nothing more: `POST /markdown` takes no permission and
  works even without a token. It counts against the token's rate limit.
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
