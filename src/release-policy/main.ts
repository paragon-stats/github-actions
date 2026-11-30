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
import { byCodePoint } from '../shared/order.ts'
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
  const facts = readFacts(typesFile, log)
  if (facts === undefined) {
    return 2
  }
  const options = readParserOptions(pyprojectFile, log)
  if (options === undefined) {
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

// {type: bump} from commit-types.txt, or undefined after logging why not.
function readFacts(typesFile: string, log: Log): Map<string, Bump> | undefined {
  const typesText = readText(typesFile, log)
  if (typesText === undefined) {
    return undefined
  }
  try {
    return bumpTable(typesText)
  } catch (error) {
    log.error(
      `${typesFile}: commit types unreadable: ${messageOf(error)}; fix the row in commit-types.txt`
    )
    return undefined
  }
}

// The commit parser options table of pyproject.toml, or undefined after
// logging why it cannot be used.
function readParserOptions(
  pyprojectFile: string,
  log: Log
): Record<string, unknown> | undefined {
  const pyprojectText = readText(pyprojectFile, log)
  if (pyprojectText === undefined) {
    return undefined
  }
  let document: unknown
  try {
    document = parse(pyprojectText)
  } catch (error) {
    log.error(`${pyprojectFile} is not valid TOML: ${messageOf(error)}`)
    return undefined
  }
  // python-semantic-release reads the file with a TOML 1.0 parser, and so do
  // the inline checks this action replaces; smol-toml reads TOML 1.1.
  const python10Refusal = pyprojectText.startsWith('﻿')
    ? 'a byte-order mark at the start'
    : toml11Form(pyprojectText)
  if (python10Refusal !== undefined) {
    log.error(
      `${pyprojectFile} uses ${python10Refusal}, which Python's TOML 1.0 parser (tomllib) refuses: write it as TOML 1.0`
    )
    return undefined
  }

  const options = childTable(
    childTable(childTable(document, 'tool'), 'semantic_release'),
    'commit_parser_options'
  )
  if (options === undefined) {
    log.error(`${pyprojectFile} has no ${optionsTable} table: ${declareLists}`)
  }
  return options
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

// Each name once, in code-point order.
function sortedSet(names: string[]): string[] {
  return [...new Set(names)].sort(byCodePoint)
}

// "missing [..]; extra [..]; repeated [..]", each part only when it has
// entries, names sorted; empty when the lists hold the same names once each.
function differences(want: string[], got: string[]): string {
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
