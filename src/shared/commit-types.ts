// The org's commit-types.txt at the root of this repository. A source file
// under src/<directory>/ and a bundle under <action>/dist/ both sit two levels
// below it.
export const commitTypesFile = new URL(
  '../../commit-types.txt',
  import.meta.url
)

// A line that awk's /^[[:space:]]*#/ skips as a comment.
const commentLine = /^[ \t\n\v\f\r]*#/

// Column 1 of every row that is not blank and is not a comment, as
// awk '!/^[[:space:]]*#/ && NF { print $1 }' reads it.
export function typeNames(text: string): string[] {
  return text
    .split('\n')
    .filter((line) => !commentLine.test(line))
    .map((line) => line.split(/[ \t]+/).find((field) => field !== ''))
    .filter((field) => field !== undefined)
}

export type Bump = 'minor' | 'patch' | 'none'

const bumps: ReadonlySet<string> = new Set(['minor', 'patch', 'none'])

// {type: bump}. '#' starts a comment anywhere on a line and blank lines are
// skipped. A row that is not exactly '<type> <bump>', a bump other than minor,
// patch or none, and a type listed twice are refused with the reason.
export function bumpTable(text: string): Map<string, Bump> {
  const table = new Map<string, Bump>()
  for (const line of text.split('\n')) {
    const [type, bump, ...rest] = line
      .replace(/#.*/, '')
      .split(/\s+/)
      .filter((column) => column !== '')
    if (type === undefined) {
      continue
    }
    if (bump === undefined || rest.length > 0) {
      throw new Error(`row '${type}' must be '<type> <bump>'`)
    }
    if (!isBump(bump)) {
      throw new Error(
        `type '${type}' has bump '${bump}', expected minor, none or patch`
      )
    }
    if (table.has(type)) {
      throw new Error(`type '${type}' is listed twice`)
    }
    table.set(type, bump)
  }
  return table
}

function isBump(word: string): word is Bump {
  return bumps.has(word)
}
