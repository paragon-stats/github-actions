import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { test } from 'node:test'
import { checkPolicy, run } from '../../src/release-policy/main.ts'
import { toml11Form } from '../../src/release-policy/toml-version.ts'
import { bumpTable } from '../../src/shared/commit-types.ts'
import { messageOf } from '../../src/shared/log.ts'
import {
  recorder,
  repositoryRoot,
  runEntry,
  scratchFiles
} from '../recorder.ts'

const types =
  '# comment\n\nfeat minor\nfix patch  # trailing comment\nsecurity patch\ndocs none\n'
const matching =
  '[tool.semantic_release]\nx = 1\n\n[tool.semantic_release.commit_parser_options]\n# a comment\nallowed_tags = [\n    "feat", "fix",\n    "security", "docs",\n]\nminor_tags = ["feat"]\npatch_tags = ["fix", "security"]\n\n[tool.other]\nminor_tags = ["ignored"]\n'

function check(
  typesText: string,
  pyprojectText: string
): { status: number; lines: string[]; pyproject: string } {
  const directory = scratchFiles({
    'commit-types.txt': typesText,
    'pyproject.toml': pyprojectText
  })
  const pyproject = join(directory, 'pyproject.toml')
  const { lines, log } = recorder()
  const status = checkPolicy(
    {
      pyprojectFile: pyproject,
      typesFile: join(directory, 'commit-types.txt')
    },
    log
  )
  return { status, lines, pyproject }
}

await test('release-policy, the cases of check-release-policy.cs', async (suite) => {
  await suite.test('accepts a matching policy', () => {
    const { status, lines, pyproject } = check(types, matching)
    assert.equal(status, 0)
    assert.deepEqual(lines, [
      `release policy in ${pyproject} matches commit-types.txt (4 types)`
    ])
  })

  await suite.test('reports one line for each drifted list', () => {
    const drifted = matching
      .replace('"security", "docs"', '"docs"')
      .replace('minor_tags = ["feat"]', 'minor_tags = ["feat", "fix"]')
      .replace('patch_tags = ["fix", "security"]', 'patch_tags = ["security"]')
    const { status, lines, pyproject } = check(types, drifted)
    assert.equal(status, 1)
    assert.deepEqual(lines, [
      `::error::${pyproject}: allowed_tags drifted from commit-types.txt (missing [security]); copy the fact-set's list`,
      `::error::${pyproject}: minor_tags drifted from commit-types.txt (extra [fix]); copy the fact-set's list`,
      `::error::${pyproject}: patch_tags drifted from commit-types.txt (missing [fix]); copy the fact-set's list`
    ])
  })

  await suite.test('ignores the order of a list', () => {
    const reordered = matching.replace(
      'patch_tags = ["fix", "security"]',
      'patch_tags = ["security", "fix"]'
    )
    assert.equal(check(types, reordered).status, 0)
  })

  const badRows: [string, string, string][] = [
    ['a row without a bump', 'feat\n', "row 'feat' must be '<type> <bump>'"],
    [
      'an unknown bump',
      'feat major\n',
      "type 'feat' has bump 'major', expected minor, none or patch"
    ],
    [
      'a repeated type',
      'feat minor\nfeat patch\n',
      "type 'feat' is listed twice"
    ],
    [
      'a row with a third column',
      'feat minor extra\n',
      "row 'feat' must be '<type> <bump>'"
    ]
  ]
  for (const [name, typesText, reason] of badRows) {
    await suite.test(`refuses commit types with ${name}`, () => {
      const { status, lines } = check(typesText, matching)
      assert.equal(status, 2)
      assert.equal(lines.length, 1)
      assert.match(
        lines[0] ?? '',
        /^::error::.*commit-types\.txt: commit types unreadable: /
      )
      assert.ok(
        (lines[0] ?? '').endsWith(`${reason}; fix the row in commit-types.txt`)
      )
    })
  }

  await suite.test(
    'refuses a pyproject.toml without the parser options table',
    () => {
      const { status, lines, pyproject } = check(
        types,
        '[tool.semantic_release]\nx = 1\n'
      )
      assert.equal(status, 2)
      assert.deepEqual(lines, [
        `::error::${pyproject} has no [tool.semantic_release.commit_parser_options] table: declare allowed_tags, minor_tags and patch_tags under [tool.semantic_release.commit_parser_options]`
      ])
    }
  )

  await suite.test('refuses a missing list and names it', () => {
    const { status, lines, pyproject } = check(
      types,
      matching.replace('patch_tags = ["fix", "security"]', '')
    )
    assert.equal(status, 2)
    assert.deepEqual(lines, [
      `::error::${pyproject} has no patch_tags: declare allowed_tags, minor_tags and patch_tags under [tool.semantic_release.commit_parser_options]`
    ])
  })

  await suite.test('reports a repeated tag as drift', () => {
    const { status, lines, pyproject } = check(
      types,
      matching.replace('minor_tags = ["feat"]', 'minor_tags = ["feat", "feat"]')
    )
    assert.equal(status, 1)
    assert.deepEqual(lines, [
      `::error::${pyproject}: minor_tags drifted from commit-types.txt (repeated [feat]); copy the fact-set's list`
    ])
  })

  await suite.test('refuses a pyproject.toml it cannot read', () => {
    const directory = scratchFiles({ 'commit-types.txt': types })
    const missing = join(directory, 'no-such-pyproject.toml')
    const { lines, log } = recorder()
    const status = checkPolicy(
      {
        pyprojectFile: missing,
        typesFile: join(directory, 'commit-types.txt')
      },
      log
    )
    assert.equal(status, 2)
    assert.match(
      lines[0] ?? '',
      /^::error::cannot read .*no-such-pyproject\.toml: ENOENT/
    )
  })
})

await test('release-policy, the cases of the inline python3 checks', async (suite) => {
  await suite.test(
    'accepts this repository’s own pyproject.toml and commit-types.txt',
    () => {
      const { lines, log } = recorder()
      const status = checkPolicy(
        {
          pyprojectFile: join(repositoryRoot, 'pyproject.toml'),
          typesFile: join(repositoryRoot, 'commit-types.txt')
        },
        log
      )
      assert.equal(status, 0)
      assert.match(lines[0] ?? '', /matches commit-types\.txt \(12 types\)$/)
    }
  )

  await suite.test(
    'refuses a file that is not valid TOML, as tomllib does',
    () => {
      const { status, lines, pyproject } = check(
        types,
        `${matching}minor_tags = ["feat"]\n[broken\n`
      )
      assert.equal(status, 2)
      assert.ok(
        (lines[0] ?? '').startsWith(`::error::${pyproject} is not valid TOML: `)
      )
    }
  )

  await suite.test('refuses a table defined twice, as tomllib does', () => {
    const { status } = check(
      types,
      `${matching}[tool.semantic_release.commit_parser_options]\nmajor_tags = []\n`
    )
    assert.equal(status, 2)
  })

  const notArrays: [string, string][] = [
    ['a string', 'minor_tags = "feat"'],
    ['a number', 'minor_tags = 1'],
    ['an array holding a number', 'minor_tags = ["feat", 2]'],
    ['a table', 'minor_tags = { feat = true }']
  ]
  for (const [name, line] of notArrays) {
    await suite.test(`refuses a list that is ${name}`, () => {
      const { status, lines, pyproject } = check(
        types,
        matching.replace('minor_tags = ["feat"]', line)
      )
      assert.equal(status, 2)
      assert.deepEqual(lines, [
        `::error::${pyproject}: minor_tags must be an array of strings`
      ])
    })
  }

  await suite.test('refuses parser options that are not a table', () => {
    const { status } = check(
      types,
      '[tool.semantic_release]\ncommit_parser_options = "none"\n'
    )
    assert.equal(status, 2)
  })

  await suite.test('refuses a semantic_release that is not a table', () => {
    const { status } = check(types, '[tool]\nsemantic_release = 1\n')
    assert.equal(status, 2)
  })

  await suite.test('reads every TOML form of the same lists', () => {
    const literalStrings = matching
      .replace('minor_tags = ["feat"]', "minor_tags = ['feat']")
      .replace(
        'patch_tags = ["fix", "security"]',
        "patch_tags = ['''fix''', 'security']"
      )
    assert.equal(check(types, literalStrings).status, 0)

    const dottedKeys =
      '[tool.semantic_release]\ncommit_parser_options.allowed_tags = ["feat", "fix", "security", "docs"]\ncommit_parser_options.minor_tags = ["feat"]\ncommit_parser_options.patch_tags = ["fix", "security"]\n'
    assert.equal(check(types, dottedKeys).status, 0)

    const inlineTable =
      '[tool.semantic_release]\ncommit_parser_options = { allowed_tags = ["feat", "fix", "security", "docs"], minor_tags = ["feat"], patch_tags = ["fix", "security"] }\n'
    assert.equal(check(types, inlineTable).status, 0)
  })

  await suite.test(
    'reports missing, extra and repeated entries of one list together',
    () => {
      const { status, lines, pyproject } = check(
        types,
        matching.replace(
          'patch_tags = ["fix", "security"]',
          'patch_tags = ["fix", "perf", "perf", "build"]'
        )
      )
      assert.equal(status, 1)
      assert.deepEqual(lines, [
        `::error::${pyproject}: patch_tags drifted from commit-types.txt (missing [security]; extra [build, perf]; repeated [perf]); copy the fact-set's list`
      ])
    }
  )

  // Python's sorted() orders by code point: capitals before small letters,
  // ASCII before é, and U+FFFD before an emoji, which UTF-16 order reverses.
  await suite.test('names drifted entries in code-point order', () => {
    const { status, lines, pyproject } = check(
      types,
      matching.replace(
        'minor_tags = ["feat"]',
        'minor_tags = ["feat", "zeta", "😀", "Beta", "\uFFFD", "éclair", "alpha", "Zulu"]'
      )
    )
    assert.equal(status, 1)
    assert.deepEqual(lines, [
      `::error::${pyproject}: minor_tags drifted from commit-types.txt (extra [Beta, Zulu, alpha, zeta, éclair, \uFFFD, 😀]); copy the fact-set's list`
    ])
  })
})

interface TomlVersionCase {
  name: string
  pyproject?: string
  appended?: string
  bom?: boolean
  // The form the action names, when it is not the case name.
  form?: string
  // What Python 3.12's tomllib did with the same text, recorded once.
  tomllib: 'reads' | 'refuses'
}

const tomlVersionCases = JSON.parse(
  readFileSync(new URL('toml-versions.json', import.meta.url), 'utf8')
) as TomlVersionCase[]

await test('release-policy refuses what tomllib refuses', async (suite) => {
  const ownPyproject = readFileSync(
    join(repositoryRoot, 'pyproject.toml'),
    'utf8'
  )
  const orgTypes = readFileSync(
    join(repositoryRoot, 'commit-types.txt'),
    'utf8'
  )
  for (const testCase of tomlVersionCases) {
    await suite.test(`${testCase.name}: tomllib ${testCase.tomllib} it`, () => {
      const pyprojectText =
        testCase.pyproject ??
        (testCase.bom === true ? '\uFEFF' : '') +
          ownPyproject +
          (testCase.appended ?? '')
      const { status, lines, pyproject } = check(orgTypes, pyprojectText)
      if (testCase.tomllib === 'reads') {
        assert.equal(status, 0, lines.join('\n'))
      } else {
        assert.equal(status, 2)
        assert.deepEqual(lines, [
          `::error::${pyproject} uses ${testCase.form ?? testCase.name}, which Python's TOML 1.0 parser (tomllib) refuses: write it as TOML 1.0`
        ])
      }
    })
  }

  await suite.test('accepts a byte-order mark on commit-types.txt', () => {
    assert.equal(check(`\uFEFF${orgTypes}`, ownPyproject).status, 0)
  })

  await suite.test('scans text smol-toml would refuse without failing', () => {
    assert.equal(toml11Form('}'), undefined)
    assert.equal(toml11Form(']]'), undefined)
    assert.equal(
      toml11Form('x = 1 # no line break after the comment'),
      undefined
    )
  })

  await suite.test('ends the scan at an unterminated string', () => {
    assert.equal(toml11Form('x = "abc'), undefined)
  })
})

await test('release-policy inputs', async (suite) => {
  await suite.test('refuses an empty pyproject-file', () => {
    const { lines, log } = recorder()
    assert.equal(
      checkPolicy({ pyprojectFile: '', typesFile: 'commit-types.txt' }, log),
      2
    )
    assert.deepEqual(lines, ['::error::no pyproject-file given'])
  })

  await suite.test('refuses a commit-types.txt it cannot read', () => {
    const directory = scratchFiles({ 'pyproject.toml': matching })
    const { lines, log } = recorder()
    const status = checkPolicy(
      {
        pyprojectFile: join(directory, 'pyproject.toml'),
        typesFile: join(directory, 'commit-types.txt')
      },
      log
    )
    assert.equal(status, 2)
    assert.match(
      lines[0] ?? '',
      /^::error::cannot read .*commit-types\.txt: ENOENT/
    )
  })

  await suite.test('names a thrown value that is not an Error', () => {
    assert.equal(messageOf('plain text'), 'plain text')
  })

  await suite.test('reads the bump of every row of the org list', () => {
    const table = bumpTable('feat minor\nfix patch\ndocs none\n')
    assert.deepEqual(
      [...table],
      [
        ['feat', 'minor'],
        ['fix', 'patch'],
        ['docs', 'none']
      ]
    )
  })
})

await test('release-policy run', async (suite) => {
  await suite.test(
    'reads pyproject-file from INPUT_PYPROJECT-FILE',
    (context) => {
      const written: string[] = []
      context.mock.method(process.stdout, 'write', (chunk: string) => {
        written.push(chunk)
        return true
      })
      process.env['INPUT_PYPROJECT-FILE'] = join(
        repositoryRoot,
        'pyproject.toml'
      )
      try {
        run()
        assert.equal(process.exitCode, 0)
      } finally {
        process.exitCode = 0
        delete process.env['INPUT_PYPROJECT-FILE']
      }
      assert.equal(written.length, 1)
      assert.match(
        written[0] ?? '',
        /matches commit-types\.txt \(12 types\)\n$/
      )
    }
  )

  for (const entry of [
    'src/release-policy/index.ts',
    'release-policy/dist/index.js'
  ]) {
    await suite.test(`runs ${entry} as the runner does`, () => {
      const accepted = runEntry(entry, { 'pyproject-file': 'pyproject.toml' })
      assert.deepEqual(accepted, {
        status: 0,
        stdout:
          'release policy in pyproject.toml matches commit-types.txt (12 types)\n'
      })
      const workspace = scratchFiles({
        'pyproject.toml':
          '[tool.semantic_release.commit_parser_options]\nallowed_tags = []\nminor_tags = []\npatch_tags = []\n'
      })
      const drifted = runEntry(
        entry,
        { 'pyproject-file': 'pyproject.toml' },
        workspace
      )
      assert.equal(drifted.status, 1)
      assert.equal(
        drifted.stdout
          .split('\n')
          .filter((line) => line.startsWith('::error::')).length,
        3
      )
      assert.equal(
        runEntry(entry, { 'pyproject-file': 'missing.toml' }, workspace).status,
        2
      )
    })
  }
})
