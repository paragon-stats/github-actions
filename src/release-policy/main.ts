import { fileURLToPath } from 'node:url'
import { parse } from 'smol-toml'
import {
  type Bump,
  bumpTable,
  commitTypesFile
} from '../shared/commit-types.ts'
import {
  type Log,
  actionLog,
  input,
  messageOf,
  readText
} from '../shared/log.ts'
import { toml11Form } from './toml-version.ts'

export interface PolicyInputs {
  pyprojectFile: string
  typesFile: string
}

const optionsTable = '[tool.semantic_release.commit_parser_options]'
const declareLists = `declare allowed_tags, minor_tags and patch_tags under ${optionsTable}`

// The exit code: 0 the lists match commit-types.txt, 1 a list drifted (one
// line for each), 2 a file cannot be read or the policy is incomplete.
export function checkPolicy(inputs: PolicyInputs, log: Log): number {
  const { pyprojectFile, typesFile } = inputs
  if (pyprojectFile === '') {
    log.error('no pyproject-file given')
    return 2
  }

  const typesText = readText(typesFile, log)
  if (typesText === undefined) {
    return 2
  }
  let facts: Map<string, Bump>
  try {
    facts = bumpTable(typesText)
  } catch (error) {
    log.error(
      `${typesFile}: commit types unreadable: ${messageOf(error)}; fix the row in commit-types.txt`
    )
    return 2
  }

  const pyprojectText = readText(pyprojectFile, log)
  if (pyprojectText === undefined) {
    return 2
  }
  let document: unknown
  try {
    document = parse(pyprojectText)
  } catch (error) {
    log.error(`${pyprojectFile} is not valid TOML: ${messageOf(error)}`)
    return 2
  }
  // python-semantic-release reads the file with a TOML 1.0 parser, and so do
  // the inline checks this action replaces; smol-toml reads TOML 1.1.
  const python10Refusal = pyprojectText.startsWith('\uFEFF')
    ? 'a byte-order mark at the start'
    : toml11Form(pyprojectText)
  if (python10Refusal !== undefined) {
    log.error(
      `${pyprojectFile} uses ${python10Refusal}, which Python's TOML 1.0 parser (tomllib) refuses: write it as TOML 1.0`
    )
    return 2
  }

  const options = childTable(
    childTable(childTable(document, 'tool'), 'semantic_release'),
    'commit_parser_options'
  )
  if (options === undefined) {
    log.error(`${pyprojectFile} has no ${optionsTable} table: ${declareLists}`)
    return 2
  }

  const typesWith = (bump: Bump): string[] =>
    [...facts].filter(([, value]) => value === bump).map(([type]) => type)
  const wanted = {
    allowed_tags: [...facts.keys()],
    minor_tags: typesWith('minor'),
    patch_tags: typesWith('patch')
  }
  let drifted = false
  for (const [key, want] of Object.entries(wanted)) {
    const got = options[key]
    if (got === undefined) {
      log.error(`${pyprojectFile} has no ${key}: ${declareLists}`)
      return 2
    }
    if (!isStringArray(got)) {
      log.error(`${pyprojectFile}: ${key} must be an array of strings`)
      return 2
    }
    const detail = differences(want, got)
    if (detail !== '') {
      log.error(
        `${pyprojectFile}: ${key} drifted from commit-types.txt (${detail}); copy the fact-set's list`
      )
      drifted = true
    }
  }
  if (drifted) {
    return 1
  }

  log.info(
    `release policy in ${pyprojectFile} matches commit-types.txt (${String(facts.size)} types)`
  )
  return 0
}

// The table under key, or undefined when there is none or the value is not a
// table.
function childTable(
  parent: unknown,
  key: string
): Record<string, unknown> | undefined {
  if (!isTable(parent) || !Object.hasOwn(parent, key)) {
    return undefined
  }
  const child = parent[key]
  return isTable(child) ? child : undefined
}

function isTable(value: unknown): value is Record<string, unknown> {
  return (
    typeof value === 'object' &&
    value !== null &&
    !Array.isArray(value) &&
    !(value instanceof Date)
  )
}

function isStringArray(value: unknown): value is string[] {
  return Array.isArray(value) && value.every((item) => typeof item === 'string')
}

// "missing [..]; extra [..]; repeated [..]", each part only when it has
// entries, names sorted; empty when the lists hold the same names once each.
function differences(want: string[], got: string[]): string {
  const sortedSet = (names: string[]): string[] => [...new Set(names)].sort()
  const parts: [string, string[]][] = [
    ['missing', sortedSet(want.filter((name) => !got.includes(name)))],
    ['extra', sortedSet(got.filter((name) => !want.includes(name)))],
    [
      'repeated',
      sortedSet(got.filter((name, position) => got.indexOf(name) !== position))
    ]
  ]
  return parts
    .filter(([, names]) => names.length > 0)
    .map(([label, names]) => `${label} [${names.join(', ')}]`)
    .join('; ')
}

export function run(): void {
  process.exitCode = checkPolicy(
    {
      pyprojectFile: input('pyproject-file'),
      typesFile: fileURLToPath(commitTypesFile)
    },
    actionLog
  )
}
