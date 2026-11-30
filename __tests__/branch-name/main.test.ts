import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { test } from 'node:test'
import { checkBranch, run } from '../../src/branch-name/main.ts'
import { commitTypesFile } from '../../src/shared/commit-types.ts'
import { recorder, runEntry, scratchFiles } from '../recorder.ts'

const typesFile = fileURLToPath(commitTypesFile)

function check(
  branch: string,
  overrides: { types?: string; exemptPattern?: string; typesFile?: string } = {}
): { status: number; lines: string[] } {
  const { lines, log } = recorder()
  const status = checkBranch(
    {
      branch,
      types: overrides.types ?? '',
      exemptPattern: overrides.exemptPattern ?? '^dependabot/',
      typesFile: overrides.typesFile ?? typesFile
    },
    log
  )
  return { status, lines }
}

// Each name was run through the composite action's bash and grep -E before the
// port; these are the exit codes it gave.
const acceptedNames = [
  'ci/14-protected-trunk',
  'chore/198-github-mcp-server',
  'security/42-harden-workflows',
  'feat/1-a',
  'fix/0-0',
  'docs/12-x-',
  'build/3--',
  'perf/7-a1b2',
  'revert/9-x',
  'refactor/10-y',
  'test/11-z',
  'style/12-w',
  'chore/13-v',
  'feat/007-x',
  'ci/99999999999999999999-x',
  // grep matches line by line, and the subject line here is valid.
  'feat/14-x\n',
  'wip/1-x\nci/1-x',
  'ci/1-x\nwip'
]
const refusedNames = [
  'release-please--branches--main',
  'ci/protected-trunk',
  'wip/14-something',
  'ci/14-Protected-Trunk',
  'ci/14-',
  'ci/-x',
  'ci/14_x',
  'ci/14-x/y',
  'CI/14-x',
  'Feat/1-x',
  'ci/14-x ',
  ' ci/14-x',
  'ci//14-x',
  'feature/14-x',
  'feat/14-ä',
  'ci/1-é',
  'ci/14-x.y',
  'ci/x-14',
  'ci14-x',
  'ci/14',
  'ci/１４-x',
  'fix/1-x\r',
  'dependabot',
  'xdependabot/npm/a'
]

await test('branch-name', async (suite) => {
  for (const branch of acceptedNames) {
    await suite.test(`accepts ${JSON.stringify(branch)}`, () => {
      const { status, lines } = check(branch)
      assert.equal(status, 0)
      assert.deepEqual(lines, [`OK: ${branch}`])
    })
  }

  for (const branch of refusedNames) {
    await suite.test(`refuses ${JSON.stringify(branch)}`, () => {
      const { status, lines } = check(branch)
      assert.equal(status, 1)
      assert.deepEqual(lines, [
        `::error::Branch "${branch}" does not match <type>/<issue#>-<short-kebab-summary> (e.g. ci/14-protected-trunk)`,
        'Accepted types: feat, fix, perf, security, revert, docs, chore, ci, refactor, test, style, build'
      ])
    })
  }

  await suite.test('exempts a bot branch', () => {
    assert.deepEqual(check('dependabot/nuget/xunit-4.0.0'), {
      status: 0,
      lines: ['Exempt automation branch: dependabot/nuget/xunit-4.0.0']
    })
  })

  await suite.test('exempts nothing when exempt-pattern is empty', () => {
    assert.equal(check('dependabot/npm/a', { exemptPattern: '' }).status, 1)
  })

  await suite.test('exempts nothing with a never-matching pattern', () => {
    assert.equal(check('ci/1-x', { exemptPattern: 'a^' }).status, 0)
    assert.equal(check('wip/1-x', { exemptPattern: 'a^' }).status, 1)
  })

  await suite.test('exempts by any pattern', () => {
    assert.equal(
      check('renovate/x', { exemptPattern: '^(dependabot|renovate)/' }).status,
      0
    )
    assert.deepEqual(check('ci/1-x', { exemptPattern: '.*' }).lines, [
      'Exempt automation branch: ci/1-x'
    ])
  })

  await suite.test('takes the types input in place of the file', () => {
    assert.equal(check('feature/1-x', { types: 'feat|feature' }).status, 0)
    assert.equal(check('feature/1-x', { types: 'feature|feat' }).status, 0)
    assert.equal(check('feat/1-x', { types: 'feat|feature' }).status, 0)
    assert.equal(check('foo/bar/1-x', { types: 'feat|foo/bar' }).status, 0)
    assert.equal(check('ci/1-x', { types: 'c.' }).status, 0)
    assert.equal(
      check('ci/1-x', { types: 'feat|fix' }).lines[1],
      'Accepted types: feat, fix'
    )
  })

  await suite.test('refuses an empty branch name', () => {
    assert.deepEqual(check(''), {
      status: 2,
      lines: ['::error::no branch name given']
    })
  })

  await suite.test('refuses a pattern that does not compile', () => {
    const types = check('ci/1-x', { types: 'feat|(' })
    assert.equal(types.status, 2)
    assert.match(
      types.lines[0] ?? '',
      /^::error::invalid regex in types\/exempt-pattern: feat\|\( \(Invalid regular expression: .*\)$/
    )
    const exempt = check('ci/1-x', { exemptPattern: '^(Merge |fixup!' })
    assert.equal(exempt.status, 2)
    assert.match(exempt.lines[0] ?? '', /Unterminated group/)
  })

  await suite.test(
    'refuses a POSIX class, which JavaScript would read as a set',
    () => {
      const refused = check('ci/1-x', { exemptPattern: '^[[:alpha:]]+/' })
      assert.equal(refused.status, 2)
      assert.deepEqual(refused.lines, [
        '::error::invalid regex in types/exempt-pattern: ^[[:alpha:]]+/ ([:alpha:] is a POSIX class, which a JavaScript regex does not have: write a class such as [A-Za-z0-9])'
      ])
    }
  )

  await suite.test('refuses a types file it cannot read', () => {
    const missing = join(scratchFiles({}), 'commit-types.txt')
    const refused = check('ci/1-x', { typesFile: missing })
    assert.equal(refused.status, 2)
    assert.match(
      refused.lines[0] ?? '',
      /^::error::cannot read .*commit-types\.txt: ENOENT/
    )
  })

  await suite.test('refuses a types file with no types', () => {
    const empty = join(
      scratchFiles({
        'commit-types.txt': '# only comments\n   # indented\n\n'
      }),
      'commit-types.txt'
    )
    assert.deepEqual(check('ci/1-x', { typesFile: empty }), {
      status: 2,
      lines: [`::error::no commit types found in ${empty}`]
    })
  })

  await suite.test('reads column 1 of the types file as awk does', () => {
    const file = join(
      scratchFiles({
        'commit-types.txt':
          '# c\nfeat minor\n\tfix\tpatch # note\n  #ci none\nwip\n'
      }),
      'commit-types.txt'
    )
    assert.equal(check('wip/1-x', { typesFile: file }).status, 0)
    assert.equal(
      check('ci/1-x', { typesFile: file }).lines[1],
      'Accepted types: feat, fix, wip'
    )
  })
})

await test('branch-name run', async (suite) => {
  await suite.test(
    'reads the inputs from INPUT_ variables and sets the exit code',
    (context) => {
      const written: string[] = []
      context.mock.method(process.stdout, 'write', (chunk: string) => {
        written.push(chunk)
        return true
      })
      process.env.INPUT_BRANCH = 'ci/1-x'
      process.env['INPUT_EXEMPT-PATTERN'] = '(\n::error::injected'
      try {
        run()
        assert.equal(process.exitCode, 2)
      } finally {
        process.exitCode = 0
        delete process.env.INPUT_BRANCH
        delete process.env['INPUT_EXEMPT-PATTERN']
      }
      // The control character is printed as a space, so no line of its own starts
      // a workflow command.
      assert.equal(written.length, 1)
      assert.match(
        written[0] ?? '',
        /^::error::invalid regex in types\/exempt-pattern: \( ::error::injected \(/
      )
      assert.equal((written[0] ?? '').split('\n').length, 2)
    }
  )

  for (const entry of [
    'src/branch-name/index.ts',
    'branch-name/dist/index.js'
  ]) {
    await suite.test(`runs ${entry} as the runner does`, () => {
      assert.deepEqual(
        runEntry(entry, {
          branch: 'ci/14-protected-trunk',
          'exempt-pattern': '^dependabot/'
        }),
        {
          status: 0,
          stdout: 'OK: ci/14-protected-trunk\n'
        }
      )
      const refused = runEntry(entry, {
        branch: 'wip/14-something',
        'exempt-pattern': '^dependabot/'
      })
      assert.equal(refused.status, 1)
      assert.match(
        refused.stdout,
        /^::error::Branch "wip\/14-something" does not match/
      )
      assert.equal(runEntry(entry, { branch: '' }).status, 2)
    })
  }

  await suite.test(
    'prints a carriage return in a pattern as a space',
    (context) => {
      const written: string[] = []
      context.mock.method(process.stdout, 'write', (chunk: string) => {
        written.push(chunk)
        return true
      })
      process.env.INPUT_BRANCH = 'ci/1-x'
      process.env['INPUT_EXEMPT-PATTERN'] = '(\r::error::injected'
      try {
        run()
        assert.equal(process.exitCode, 2)
      } finally {
        process.exitCode = 0
        delete process.env.INPUT_BRANCH
        delete process.env['INPUT_EXEMPT-PATTERN']
      }
      assert.equal(written.length, 1)
      assert.match(
        written[0] ?? '',
        /^::error::invalid regex in types\/exempt-pattern: \( ::error::injected \(/
      )
      assert.ok(!(written[0] ?? '').includes('\r'))
    }
  )
})

interface DialectCase {
  branch: string
  types?: string
  exempt?: string
  // The exit code of the composite action's grep -E, from the review's run.
  grep: number
  javascript: number
}

const dialectCases = JSON.parse(
  readFileSync(new URL('dialect-cases.json', import.meta.url), 'utf8')
) as DialectCase[]

await test('branch-name where grep -E and JavaScript differ', async (suite) => {
  for (const dialectCase of dialectCases) {
    const { branch, types = '', exempt = '^dependabot/' } = dialectCase
    await suite.test(
      `${JSON.stringify([branch, types, exempt])}: grep ${String(dialectCase.grep)}, now ${String(dialectCase.javascript)}`,
      () => {
        assert.equal(
          check(branch, { types, exemptPattern: exempt }).status,
          dialectCase.javascript
        )
      }
    )
  }

  // Every line the bundle prints starts with a fixed prefix of its own, so no
  // input starts a workflow command.
  const injections = dialectCases.filter((dialectCase) =>
    [dialectCase.branch, dialectCase.types, dialectCase.exempt].some((text) =>
      text?.includes('::')
    )
  )
  await suite.test(
    `the bundle starts no workflow command for ${String(injections.length)} injection inputs`,
    () => {
      for (const {
        branch,
        types = '',
        exempt = '^dependabot/'
      } of injections) {
        const ran = runEntry('branch-name/dist/index.js', {
          branch,
          types,
          'exempt-pattern': exempt
        })
        const commands = ran.stdout
          .split('\n')
          .filter((line) => line.startsWith('::'))
        for (const command of commands) {
          assert.match(command, /^::error::(Branch "|invalid regex in )/)
        }
      }
    }
  )
})
