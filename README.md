# github-actions

Reusable Actions shared across the `paragon-stats` org.

One implementation per concern, called from every repo that needs it, so the
same rule cannot drift between repos written in different languages.

## Actions

| Action | Purpose |
| --- | --- |
| [`check-commit-message`](check-commit-message/) | Validate a commit subject follows Conventional Commits, and that release-triggering types touch product code. |
| [`branch-name`](branch-name/) | Validate a branch name follows `<type>/<issue#>-<short-kebab-summary>`. |
| [`release-policy`](release-policy/) | Check that the bump mapping in `pyproject.toml` agrees with `commit-types.txt`. |
| [`release`](release/) | Cut a release with python-semantic-release, tag-only: bump from Conventional Commits, GPG-signed tag, GitHub Release. The org's release tool. |
| [`release-notes`](release-notes/) | Replace the body of a published GitHub Release with the notes python-semantic-release generates for its tag. |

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
| `@vX` | on minors + patches | new features and fixes of that major |
| `@latest` | on every release | everything, including majors |

v2.4.0 is a minor release that a `@v2` or `@latest` pin still receives, though
it removes `tick-criteria` and changes `branch-name`'s pattern dialect; see
[Changes in v2.4.0](#changes-in-v240) and
[Moving to v2.4.0](#moving-to-v240). To keep `tick-criteria`, pin v2.3.2 or
earlier by SHA.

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

`check-commit-message` and `branch-name` read it when their `types` input is
empty, so the list lives in one tagged artifact instead of being restated per
repo. Consumers declare their own release config natively and check it against
this file with `release-policy` in CI, so drift fails the build rather than
shipping.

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
Run it on a Linux runner: its lock file is resolved for Linux.

A consuming repo must provide (all enforced fail-closed by the action):

1. **A checkout with history, tags, and credentials** — `fetch-depth: 0` and
   the default persisted credentials on that one checkout (the tag push needs
   them; scope your zizmor `artipacked` ignore to that workflow file).
2. **A seed tag** — at least one `vX.Y.Z` tag (`v0.0.0` for a new repo).
3. **Bump policy in `pyproject.toml`** — the action ships the mechanism; the
   repo declares the policy, and checks it against the fact-set with
   [`release-policy`](#release-policy):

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
   GITHUB_TOKEN-created Release fires no other workflows. With `'false'` the
   action writes no release notes; [`release-notes`](#release-notes) adds them
   once the Release is published, and its section shows the steps in order.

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

## Release notes

The [`release-notes`](release-notes/) action replaces the body of a published
GitHub Release with the notes python-semantic-release generates for its tag. It
is for a repository that calls [`release`](release/) with
`vcs-release: 'false'` and publishes the Release itself. GitHub still accepts
an edit of the notes after publishing, on [immutable releases][immutable] too.

```yaml
- uses: actions/checkout@<sha>  # vX
  with:
    ref: ${{ github.event.repository.default_branch }}
    fetch-depth: 0
    persist-credentials: false
# ... create the draft, upload the assets, publish the Release ...
- uses: paragon-stats/github-actions/release-notes@<sha>  # vX.Y.Z
  with:
    tag: ${{ needs.release.outputs.tag }}
```

A consuming repo must provide (the step fails without any of these):

1. **A full checkout of the default branch** — `fetch-depth: 0`, and not the
   tag: python-semantic-release refuses a detached checkout, and a branch
   outside its release groups.
2. **`contents: write`** for `github-token` (default `github.token`).
3. **Bump policy in `pyproject.toml`** — the same table `release` reads.
4. **A Release already published for `tag`** (`vX.Y.Z`) — the action creates
   none. A missing Release, a draft, and a lookup that fails for any other
   reason all stop it before python-semantic-release is installed.

The new body overwrites the old one, and the step fails if the body is empty
afterwards. The title, the assets and the prerelease and latest marks are not
part of the edit. python-semantic-release also writes its changelog file
(`CHANGELOG.md` by default) in the workspace; nothing is committed. The steps
use `bash`, `git`, `gh` and `pip`, and need a Linux runner: the lock file they
install is resolved for Linux.

[immutable]: https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases

## Branch names

The [`branch-name`](branch-name/) action fails a branch that does not follow
`<type>/<issue#>-<short-kebab-summary>` (for example `ci/14-protected-trunk`),
and passes one matched by `exempt-pattern` (`^dependabot/` by default).

- **Inputs:** `branch` (required), `types` (empty reads
  [`commit-types.txt`](commit-types.txt)), `exempt-pattern`.
- **Patterns** are JavaScript regular expressions with the `u` flag, not POSIX
  extended (`grep -E`) ones. Refused with exit 2: a pattern that does not
  compile (`u` makes `[]a]`, `[^]a]`, `x{,3}`, `\<` and a leading `*` errors,
  and `**` is one in any JavaScript regex), one that uses a POSIX class such as
  `[[:alpha:]]`, and one that holds a control character such as a line break
  (grep read a line break as "or").
  `u` also refuses an escape before a character that needs none, such as `\-`,
  `\_` or `\ ` (exit 2): write the character itself.
  Valid now and different from grep: `\d` and `[\d]` are digit classes (inside
  brackets grep read a backslash as itself), `(?:…)`, lookarounds such as
  `(?=…)` and named groups `(?<name>…)` work, `.` matches neither a carriage
  return nor a line separator (U+2028), and a pattern that begins with `-` is a
  pattern, where grep read it as an option.
- **Slow patterns:** the action puts no time limit on a match. With nested
  repetition such as `^(a+)+$`, the time to fail on a branch name grows
  exponentially with its length, and only the job's `timeout-minutes` stops
  it.
- **Exit codes:** 0 valid or exempt, 1 not following the convention, 2 an empty
  `branch`, an unreadable or empty type list, or an unusable pattern.
- **Runner:** a `node24` action, tested on Linux and Windows runners.

## Release policy

The [`release-policy`](release-policy/) action fails when the bump mapping a
repository declares for the [`release`](release/) action drifts from
[`commit-types.txt`](commit-types.txt). It reads `allowed_tags`, `minor_tags`
and `patch_tags` under `[tool.semantic_release.commit_parser_options]` in
`pyproject-file` (default `pyproject.toml`, relative to the workspace) and
compares each with the types of `commit-types.txt`, the minor ones and the patch
ones. Order does not matter.

```yaml
- uses: actions/checkout@<sha>  # vX
  with:
    persist-credentials: false
- uses: paragon-stats/github-actions/release-policy@<sha>  # vX.Y.Z
```

- **Exit 1, drift:** one `::error::` line per list that differs, naming the
  missing, extra and repeated entries.
- **Exit 2, unusable input:** a `pyproject-file` that cannot be read or is not
  valid TOML, a missing table or list, a list that is not an array of strings,
  or a `commit-types.txt` row that is not `<type> <bump>` with a bump of
  `minor`, `patch` or `none`, or that repeats a type.
- **TOML 1.0 only:** a `pyproject-file` that Python's `tomllib`, a TOML 1.0
  parser, refuses for a byte-order mark at the start or a TOML 1.1 form (an
  inline table over several lines or with a trailing comma, the `\e` or `\x`
  escape, a time without seconds) is refused with exit 2. The file
  is parsed with [smol-toml](https://github.com/squirrelchat/smol-toml) 1.9.1,
  bundled into `release-policy/dist/index.js`, which reads TOML 1.1; its last
  TOML 1.0 line (1.5.x) carries three denial-of-service advisories, and 1.9.0
  is the first version clear of all three, so the 1.1 forms are found by a
  scan of strings, comments and brackets instead. The action refuses those
  forms and a byte-order mark, not everything `tomllib` refuses: an impossible
  date such as `1979-02-30` passes here, and an integer past 64 bits such as
  `9223372036854775808` is refused here while `tomllib` reads it. Neither
  belongs in a `pyproject.toml`.
- **Runner:** a `node24` action, tested on Linux and Windows runners.
  `commit-types.txt` is read from the action's own commit, so pin
  `release-policy` at the same SHA as the vendored copy you byte-compare.

## Consumer notes

- A vendored copy of `check-commit-message.sh` (for a git hook) must vendor
  `commit-types.txt` beside it, or set `TYPES_FILE` to point at it.
- Vendoring from a Windows clone (`core.filemode=false`) records the script
  `100644`; run `git update-index --chmod=+x` on the vendored copy or invoke it
  via `bash`. The action path already invokes via `bash`.
- Consumers that delete their native validators depend on this repo's tests as
  their only coverage of commit and branch validation. A case may move between
  the workflow matrix and the unit tests, as `branch-name`'s cases did in
  v2.4.0, but dropping one without a replacement is a breaking change.

## Changes in v2.4.0

- **`tick-criteria` is removed.** v2.3.2 and earlier releases still hold it.
- **`branch-name` is a `node24` action** instead of composite bash. Its inputs,
  outputs and exit codes are unchanged, and it no longer needs bash.
- **`branch-name`'s `types` and `exempt-pattern` are JavaScript regular
  expressions** with the `u` flag, not POSIX extended (`grep -E`) ones. Exit 2
  now refuses a POSIX class such as `[[:alpha:]]`, a pattern holding a line
  break or another control character (grep read a line break as "or"), a
  repeated quantifier such as `dependabot/**`, and what `u` refuses (`[]a]`,
  `[^]a]`, `x{,3}`, `\<`, a leading `*`, and an escape before a character that
  needs none, such as `\-`, `\_` or `\ `). Newly valid and different from grep:
  `\d`, `(?:…)`, lookarounds such as `(?=…)` and named groups. The default
  patterns behave as before.
- **A backslash inside brackets is an escape.** grep read it as itself, so
  `[\d]` matched `\` or `d`, and `[\.]` matched `\` or `.`; now `[\d]` is a
  digit class and `[\.]` matches only `.`.
- **A pattern that begins with `-` is a pattern.** grep read an
  `exempt-pattern` such as `-x` as an option and exempted nothing; now `-x`
  exempts a branch that holds `-x`.
- **`.` no longer matches a carriage return or a line separator (U+2028)**, as
  grep's `.` did, so `^a.b$` no longer matches a branch name with one of them
  between `a` and `b`.
- **`branch-name`'s message for a bad pattern changed** from `invalid extended
  regex in types/exempt-pattern: <pattern> (<grep's reason>)` to `invalid regex
  in types/exempt-pattern: <pattern> (<JavaScript's reason>)`.
- **An unreadable `commit-types.txt` gives a new message.** awk printed its own
  error; now `branch-name` prints `::error::cannot read <path>: <reason>`. The
  exit code is 2 before and after.
- **`branch-name` prints every control character as a space**, so a branch
  name or pattern holding a line break can no longer start a workflow command.
- **`branch-name` with nested repetition** such as `^(a+)+$` can now run until
  the job times out on a long branch name; grep answered at once.
- **New action `release-policy`** checks the bump mapping in `pyproject.toml`
  against `commit-types.txt`, and refuses a byte-order mark and the TOML 1.1
  forms that Python's `tomllib` refuses. In this repository it replaces the
  inline `python3` check of the test workflow.
- **`check-commit-message.sh`** has new variable names and the same behaviour
  and messages as v2.3.2. `commit-types.txt` is unchanged.

## Moving to v2.4.0

Follow these steps in each repository that pins these actions, and skip a step
that names something your repository does not use.

1. Find the commit the `v2.4.0` tag points to. The `vX.Y.Z` tags are annotated
   tags, so take the line that ends in `^{}`:

   ```text
   git ls-remote https://github.com/paragon-stats/github-actions "refs/tags/v2.4.0*"
   ```

   For v2.4.0 that line is
   `73972424c7e5a80b9b842f03976232d60ac1d1b1 refs/tags/v2.4.0^{}`. Pin each
   action as `@73972424c7e5a80b9b842f03976232d60ac1d1b1  # v2.4.0`.
2. Delete every step that uses `tick-criteria`: v2.4.0 has no such action, so
   a job that still names it fails. To keep the action, pin v2.3.2 by SHA
   instead.
3. If you set `types` or `exempt-pattern` on `branch-name`, check each pattern
   against [Changes in v2.4.0](#changes-in-v240) and rewrite what it lists:
   a POSIX class as a class such as `[A-Za-z0-9]`, `\-` as `-`, and a pattern
   over several lines as one alternation such as `^(dependabot|renovate)/`.
4. Replace your own bump-mapping check with `release-policy`, and delete the
   old check in the same change. The action reads `pyproject.toml` from the
   workspace, so check out the repository first; set `pyproject-file` only
   when the file is elsewhere:

   ```yaml
   - uses: actions/checkout@<sha>  # vX
     with:
       persist-credentials: false
   - uses: paragon-stats/github-actions/release-policy@73972424c7e5a80b9b842f03976232d60ac1d1b1  # v2.4.0
   ```

5. Expect `release-policy` to refuse what your own check passed:
   - It compares your lists with the `commit-types.txt` of the commit you
     pin, not with a vendored copy, so pin it at the same SHA as that copy.
   - It parses the whole `pyproject-file` as TOML. Compared with a check that
     reads only the options table line by line, it also exits 2 on invalid
     TOML anywhere in the file, on a byte-order mark at the start, on a TOML
     1.1 form outside strings and comments, on a table defined twice, and on a
     list entry that is not a string.
   - It reads lists written as dotted keys or as an inline table, which such a
     check does not see.
6. Update your tests and documents that match the old messages:
   - `release-policy` prints `::error::<message>` lines with no
     `<file>:<line>:<column>: error:` prefix and no codes such as `H-REL-001`,
     `E80`, `E81` or `E82`. A missing file prints `cannot read <path>:
     <reason>`, and a missing options table prints `<file> has no
     [tool.semantic_release.commit_parser_options] table: …`.
   - `branch-name` prints `invalid regex in types/exempt-pattern:` where it
     printed `invalid extended regex in types/exempt-pattern:`, and an
     unreadable `commit-types.txt` prints `cannot read <path>: <reason>`.
7. If you vendor `check-commit-message.sh` and byte-compare it, copy it and
   `commit-types.txt` again from the commit you pin, for example in bash from a
   clone of this repository:

   ```bash
   git -C <clone> show 73972424c7e5a80b9b842f03976232d60ac1d1b1:check-commit-message/check-commit-message.sh > <vendored script>
   git -C <clone> show 73972424c7e5a80b9b842f03976232d60ac1d1b1:commit-types.txt > <vendored commit-types.txt>
   ```

   A copy taken from v2.2.1 also picks up the v2.3.x changes to the script and
   its messages. See [Consumer notes](#consumer-notes) for the file mode.
8. Check that your runners can run each action:
   - `branch-name` and `release-policy` run as `node24` actions, so the runner
     must support `node24`. The test workflow runs both on `ubuntu-latest` and
     `windows-latest`.
   - `check-commit-message` and `release` are composite actions whose steps
     use `shell: bash`, and `release` also runs `pip`, `gpg` and `git`.

To confirm the move, open the workflow run of your pull request: the
`release-policy` step prints `release policy in <file> matches
commit-types.txt (<n> types)`, and the `branch-name` step prints
`OK: <branch>`.

## Design

- `branch-name` and `release-policy` are TypeScript actions on `node24`, each
  bundled into a committed `<action>/dist/index.js` with no dependency left to
  install. They use no toolkit package: they read inputs from the runner's
  `INPUT_<NAME>` variables and write plain log lines and `::error::` commands,
  with every control character printed as a space so no text starts a workflow
  command of its own.
- `check-commit-message` stays a composite action over one bash script, because
  consumers vendor that script byte for byte and run it from local commit hooks
  that have no Node.js. `release` and `release-notes` are composite actions over
  python-semantic-release. Both install it from `release/requirements.txt`,
  which pins every package by hash; see
  [Developing](#developing) for how to refresh it.
- No container actions: an image would add supply-chain surface for nothing.

### The naming rule

In the TypeScript, ESLint ([`eslint-naming.mjs`](eslint-naming.mjs)) refuses a
declared name that, once leading underscores are trimmed, has fewer than three
letters, holds a `$`, is one character repeated (`xxx`), or is a filler word
(`tmp`, `msg`, `val`, `foo`, `bar`, `baz`, `qux` and the rest of the list). A
bare `_` is allowed as a discard, and a quoted key fixed by an outside interface
(`'exempt-pattern'`) keeps its own characters but still needs three letters.
`@typescript-eslint/naming-convention` checks variables, functions,
parameters, classes, members, types, enums and imports; `id-length` adds catch
parameters and member-assignment targets; `no-restricted-syntax` adds the
names in type positions (call, construct, method and function-type parameters,
index-signature parameters, mapped-type keys, `infer` names, tuple labels,
namespaces) and export aliases; `no-labels` refuses labels. ESLint ignores
every inline `eslint-disable` comment (`noInlineConfig`) and the lint fails on
the warning it prints for one.

What no rule checks, and review must: names inside strings, comments and
regular expressions; names used but declared elsewhere; generic words such as
`data`, `item`, `value` or `result`, and padding outside the list (`abc`,
`tmpp`); whether a name tells a newcomer what it holds.

No published shell linter checks identifier length, so in the shell (the
`run:` blocks of `release`, `release-notes` and the workflows, and
`check-commit-message.sh`) the rule is review-only. For
`check-commit-message.sh` it stays review-only by design: the script must remain
plain bash that consumers vendor unchanged.
`npm run shellcheck` refuses any `# shellcheck` directive and any `.shellcheckrc`
in the tree, either of which could switch a check off (the pinned actionlint
reads a `.shellcheckrc` too), and runs ShellCheck with `--norc`.

## Developing

Node.js 24 (the version in [`.node-version`](.node-version)) and Git Bash on
Windows.

```text
git config --local include.path ../.gitconfig   # once per clone: enables .githooks
npm ci
npm ci --prefix typecheck   # the TypeScript 7 compiler (below)
npm run format:check
npm run lint            # includes the rules of SonarCloud's quality gate (below)
npm run typecheck
npm test                # node:test, 100% line, branch and function coverage of src/
npm run shellcheck      # the composite actions' run: blocks and the shell files
npm run bundle          # writes branch-name/dist/index.js and release-policy/dist/index.js
npm run check-dist      # rebuilds and fails if any */dist/ differs from git
```

**The bundle rule:** a change under `src/`, to `package-lock.json` or to
`rollup.config.mjs` is committed together with the rebuilt `*/dist/index.js`.
The tracked pre-commit hook (`.githooks/pre-commit`, enabled by `core.hooksPath`
in [`.gitconfig`](.gitconfig)) runs `check-dist` and refuses the commit when
the staged bundles are not the build of the sources. It runs only when the
commit stages something under `src/`, the package files, the bundler or
TypeScript configuration, `.gitattributes` or a `*/dist/`, so a docs-only
commit needs no Node.js. It builds from the working tree, not the index: a
staged bundle whose matching source change is left unstaged passes the hook,
and the `typescript` job then refuses it; a correct staged commit is refused
while a further unstaged source edit exists, so stash or finish that edit.
The `typescript` job of the test workflow runs the same check, so a stale bundle cannot merge and no
release tag points at one. A Dependabot update that changes a bundle needs
`npm run bundle` committed on its branch.

**Two TypeScript versions:** `npm run typecheck` runs TypeScript 7 from
[`typecheck/`](typecheck/package.json). ESLint and the bundler load the compiler
as a library, which TypeScript 7 replaced, so they use the TypeScript 6 in the
root `package.json`. A Dependabot request that moves the root one to 7 fails
`npm ci` until `typescript-eslint` accepts it; `@rollup/plugin-typescript` must
support 7 as well. When both do, move the root package to 7 and delete
`typecheck/`.

**One rewrite of the bundled TOML library:** the code-scanning gate reads the
committed bundles, third-party code included, and reports two stores that
`smol-toml` 1.9.1 overwrites before any read (`parseInlineTable`, `parseArray`).
[`script/smol-toml-stores.ts`](script/smol-toml-stores.ts) removes those two and
nothing else; the build fails on any other `smol-toml` version, on either
expression not found exactly once in its function, or on the module missing.
The library's licence notice stays, and the plugin goes once `smol-toml` drops
the stores upstream.

**SonarCloud before the push:** the pull request's SonarCloud gate allows no
new finding. [`eslint-sonar.mjs`](eslint-sonar.mjs) runs the gate's "Sonar way"
rules for TypeScript in `npm run lint`: `eslint-plugin-sonarjs`'s own rules and
the ESLint, typescript-eslint and `eslint-plugin-unicorn` rules SonarJS takes
from those plugins. Not covered locally: the profile's two `eslint-plugin-import`
rules (S3863 duplicate imports, S6861 mutable exports), rules for JSX, React,
Angular and Vue, and the small adjustments SonarJS makes to some rules it takes
from other plugins; SonarCloud still checks those on the pull request.
Duplicated blocks and CodeQL alerts are not checked locally either: no
duplicate detector is a dependency here, and CodeQL runs only in the `codeql`
workflow, over the sources and the committed bundles.

**The Python lock file:** `release/requirements.in` names python-semantic-release
and its version; pip-compile writes `release/requirements.txt` from it. The
actions set up no Python, so the file is resolved for the one on
`ubuntu-latest`. The `pip` entry in `.github/dependabot.yml` asks Dependabot to
update it, the packages underneath included. By hand, edit `requirements.in` if
the version changes, then run this from the repository root in PowerShell and
commit both files:

```powershell
docker run --rm -v "${PWD}:/repo" -w /repo/release python:3.14-slim sh -c "pip install --only-binary :all: pip-tools==7.7.0 && pip-compile --upgrade --generate-hashes --allow-unsafe --strip-extras --pip-args='--only-binary :all: --uploaded-prior-to P7D' requirements.in"
```

A test fails when the two files name different versions, or when an action
installs anything else. The `lock-file` job of the test workflow installs the
file as the actions do.

Sources live in `src/<action>/`, shared code in `src/shared/`, tests in
`__tests__/<action>/`. `.npmrc` pins exact versions, runs no dependency's
install script, and makes npm resolve no version published in the last seven
days when it builds the dependency tree; `npm ci` installs the lock file's
versions.

## License

Apache-2.0.
