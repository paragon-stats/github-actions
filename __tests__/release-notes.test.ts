import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { existsSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { test } from 'node:test'
import { parse } from 'yaml'
import { repositoryRoot, scratchFiles } from './recorder.ts'

const bash =
  process.platform === 'win32'
    ? String.raw`C:\Program Files\Git\bin\bash.exe`
    : '/bin/bash'

function actionText(action: string): string {
  return readFileSync(join(repositoryRoot, action, 'action.yml'), 'utf8')
}

const { runs } = parse(actionText('release-notes')) as {
  runs: { steps: { env?: Record<string, string>; run: string }[] }
}

// Functions, not files on PATH: bash takes a function first, so no case can
// reach the real gh, pip or semantic-release.
const stubs = `
record() { echo "$1 token=\${GH_TOKEN:-none}" >> calls.txt; }
git() { echo "$SHALLOW"; }
pip() { record pip; }
semantic-release() { record "semantic-release $*"; }
gh() {
  if [[ "$2" == --silent ]]; then
    record "lookup $3"
    [[ -z "$LOOKUP_ERROR" ]] || { echo "$LOOKUP_ERROR" >&2; return 1; }
  else
    record "body \${*:2}"
    echo "$BODY"
  fi
}
`

// A failed step ends the run, as on the runner, so calls also proves what a
// refusal kept from running.
function runAction(
  overrides: Record<string, string> = {},
  pyproject = '[tool.semantic_release]\n'
): { status: number | null; output: string; calls: string[] } {
  const { tag = 'v1.2.3', ...state } = overrides
  const workspace = scratchFiles({ 'pyproject.toml': pyproject })
  const inputs: Record<string, string> = {
    '${{ inputs.tag }}': tag,
    '${{ inputs.github-token }}': 'secret'
  }
  let status: number | null = 0
  let output = ''
  for (const step of runs.steps) {
    const stepEnvironment: Record<string, string> = {}
    for (const [name, value] of Object.entries(step.env ?? {})) {
      stepEnvironment[name] = inputs[value] ?? value
    }
    const ran = spawnSync(
      bash,
      ['--noprofile', '--norc', '-eo', 'pipefail', '-c', stubs + step.run],
      {
        cwd: workspace,
        encoding: 'utf8',
        env: {
          PATH: process.env.PATH,
          GITHUB_REPOSITORY: 'owner/repo',
          SHALLOW: 'false',
          LOOKUP_ERROR: '',
          BODY: '## v1.2.3',
          ...state,
          ...stepEnvironment
        }
      }
    )
    status = ran.status
    output += ran.stdout + ran.stderr
    if (status !== 0) {
      break
    }
  }
  const callsFile = join(workspace, 'calls.txt')
  const calls = existsSync(callsFile)
    ? readFileSync(callsFile, 'utf8').trimEnd().split('\n')
    : []
  return { status, output, calls }
}

const lookup = 'lookup repos/owner/repo/releases/tags/v1.2.3 token=secret'

await test('release-notes', async (suite) => {
  await suite.test('installs from the lock file that release installs', () => {
    for (const action of ['release', 'release-notes']) {
      assert.deepEqual(
        actionText(action).match(/REQUIREMENTS: .*|pip install .*/g),
        [
          'REQUIREMENTS: ${{ github.action_path }}/../release/requirements.txt',
          'pip install --quiet --require-hashes --only-binary :all: -r "$REQUIREMENTS"'
        ],
        action
      )
    }
    const wanted = readFileSync(
      join(repositoryRoot, 'release', 'requirements.in'),
      'utf8'
    ).trimEnd()
    const locked = readFileSync(
      join(repositoryRoot, 'release', 'requirements.txt'),
      'utf8'
    )
    assert.ok(locked.includes(`\n${wanted} \\\n    --hash=sha256:`))
  })

  await suite.test('checks the release, then posts the notes', () => {
    const { status, output, calls } = runAction()
    assert.equal(status, 0, output)
    assert.deepEqual(calls, [
      lookup,
      'pip token=none',
      'semantic-release --strict changelog --post-to-release-tag v1.2.3 token=secret',
      'body repos/owner/repo/releases/tags/v1.2.3 --jq .body // "" token=secret'
    ])
  })

  await suite.test('stops before any install when the lookup fails', () => {
    const reason = 'gh: Not Found (HTTP 404)'
    const { status, output, calls } = runAction({ LOOKUP_ERROR: reason })
    assert.equal(status, 1)
    assert.match(output, /^::error::could not confirm a published release/)
    assert.ok(output.includes(reason))
    assert.deepEqual(calls, [lookup])
  })

  await suite.test('fails when the body is empty afterwards', () => {
    const { status, output } = runAction({ BODY: '' })
    assert.equal(status, 1)
    assert.match(output, /::error::the release for v1\.2\.3 has an empty body/)
  })

  await suite.test('refuses a shallow clone', () => {
    const { status, output, calls } = runAction({ SHALLOW: 'true' })
    assert.equal(status, 1)
    assert.match(output, /^::error::shallow clone/)
    assert.deepEqual(calls, [])
  })

  await suite.test('refuses a missing [tool.semantic_release] table', () => {
    const { status, output, calls } = runAction({}, '[project]\n')
    assert.equal(status, 1)
    assert.match(output, /^::error::pyproject\.toml lacks/)
    assert.deepEqual(calls, [])
  })

  for (const tag of [
    '',
    '1.2.3',
    'v1.2',
    'v1.2.3-rc.1',
    'v1.2.3\n::error::x'
  ]) {
    await suite.test(`refuses the tag ${JSON.stringify(tag)}`, () => {
      const { status, output, calls } = runAction({ tag })
      assert.equal(status, 1)
      assert.equal(output, '::error::tag must have the form vX.Y.Z\n')
      assert.deepEqual(calls, [])
    })
  }
})
