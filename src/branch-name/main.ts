import { fileURLToPath } from 'node:url'
import { commitTypesFile, typeNames } from '../shared/commit-types.ts'
import {
  type Log,
  actionLog,
  input,
  messageOf,
  readText
} from '../shared/log.ts'

export interface BranchInputs {
  branch: string
  // Pipe-separated types; empty reads typesFile.
  types: string
  exemptPattern: string
  typesFile: string
}

// The exit code: 0 valid or exempt, 1 not following the convention, 2 the
// inputs cannot be used.
export function checkBranch(inputs: BranchInputs, log: Log): number {
  const { branch, exemptPattern, typesFile } = inputs
  if (branch === '') {
    log.error('no branch name given')
    return 2
  }

  let types = inputs.types
  if (types === '') {
    const text = readText(typesFile, log)
    if (text === undefined) {
      return 2
    }
    types = typeNames(text).join('|')
    if (types === '') {
      log.error(`no commit types found in ${typesFile}`)
      return 2
    }
  }

  // A pattern that does not compile fails closed, never as a skipped check.
  for (const pattern of [types, exemptPattern]) {
    const refusal = patternRefusal(pattern)
    if (refusal !== undefined) {
      log.error(
        `invalid regex in types/exempt-pattern: ${pattern} (${refusal})`
      )
      return 2
    }
  }

  if (exemptPattern !== '' && anyLineMatches(exemptPattern, branch)) {
    log.info(`Exempt automation branch: ${branch}`)
    return 0
  }

  if (!anyLineMatches(`^(${types})/[0-9]+-[a-z0-9-]+$`, branch)) {
    log.error(
      `Branch "${branch}" does not match <type>/<issue#>-<short-kebab-summary> (e.g. ci/14-protected-trunk)`
    )
    log.info(`Accepted types: ${types.replaceAll('|', ', ')}`)
    return 1
  }

  log.info(`OK: ${branch}`)
  return 0
}

// Why the pattern cannot be used, or undefined when it can.
function patternRefusal(pattern: string): string | undefined {
  // JavaScript reads [:alpha:] as a set of six characters, not as a class, so
  // a pattern written for grep -E would silently match something else.
  const posixClass = /\[:[a-z]+:\]/.exec(pattern)
  if (posixClass !== null) {
    return `${posixClass[0]} is a POSIX class, which a JavaScript regex does not have: write a class such as [A-Za-z0-9]`
  }
  // grep split a pattern at a line break into alternatives; a JavaScript
  // regex would match the break itself, so the pattern changes meaning.
  if (/\p{Cc}/u.test(pattern)) {
    return 'the pattern holds a control character such as a line break: write it on one line'
  }
  try {
    // The u flag refuses what grep -E and a plain JavaScript regex read
    // differently, such as [] at the start of a class or x{,3}.
    new RegExp(pattern, 'u')
    return undefined
  } catch (error) {
    return messageOf(error)
  }
}

// grep reads its input line by line and matches when any line matches.
function anyLineMatches(pattern: string, text: string): boolean {
  const expression = new RegExp(pattern, 'u')
  const lines = text.split('\n')
  if (text.endsWith('\n')) {
    lines.pop()
  }
  return lines.some((line) => expression.test(line))
}

export function run(): void {
  process.exitCode = checkBranch(
    {
      branch: input('branch'),
      types: input('types'),
      exemptPattern: input('exempt-pattern'),
      typesFile: fileURLToPath(commitTypesFile)
    },
    actionLog
  )
}
