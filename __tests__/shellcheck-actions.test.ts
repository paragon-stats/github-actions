import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { test } from 'node:test'
import { repositoryRoot, scratchFiles } from './recorder.ts'

// A tree with one composite action and a shell file that ShellCheck reports
// (SC2086, an unquoted variable), checked the way npm run shellcheck does.
function shellcheckTree(withRcFile: boolean): {
  status: number | null
  output: string
} {
  const tree = scratchFiles({
    'probe-rc.sh': '#!/usr/bin/env bash\nwords="a b"\necho $words\n',
    ...(withRcFile ? { '.shellcheckrc': 'disable=SC2086\n' } : {})
  })
  mkdirSync(join(tree, 'probe-action'))
  writeFileSync(
    join(tree, 'probe-action', 'action.yml'),
    'name: probe\ndescription: probe\nruns:\n  using: composite\n  steps:\n    - shell: bash\n      run: echo ok\n'
  )
  const ran = spawnSync(
    process.execPath,
    [join(repositoryRoot, 'script', 'shellcheck-actions.ts'), 'probe-rc.sh'],
    { cwd: tree, encoding: 'utf8' }
  )
  return { status: ran.status, output: ran.stdout + ran.stderr }
}

await test('shellcheck-actions', async (suite) => {
  await suite.test('reports an unquoted variable', () => {
    const { status, output } = shellcheckTree(false)
    assert.equal(status, 1)
    assert.match(output, /SC2086/)
  })

  await suite.test('refuses a .shellcheckrc that switches it off', () => {
    const { status, output } = shellcheckTree(true)
    assert.equal(status, 1)
    assert.match(output, /\.shellcheckrc: a \.shellcheckrc is not allowed/)
    // --norc: the file's disable=SC2086 is not read either.
    assert.match(output, /SC2086/)
  })
})
