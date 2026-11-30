// The TOML 1.1 forms that a TOML 1.0 parser, such as Python's tomllib, refuses:
// an inline table over several lines or with a trailing comma, the \e and \x
// escapes, and a time without seconds. It scans a document smol-toml has
// already parsed, so it reads only strings, comments and brackets and trusts
// the rest to be well formed.

// HH:MM with no :SS after it. \d is ASCII 0-9 with or without the u flag.
const timeWithoutSeconds = /\d{2}:\d{2}(?!:)/y
// A time follows T, a space, '=' or a bracket, never a digit, a colon or the
// sign of an offset such as -07:00.
const beforeOffsetOrDigit = /[\d:+-]/

interface Container {
  bracket: string
  // An inline table whose last token so far is a comma.
  endsWithComma: boolean
}

export function toml11Form(text: string): string | undefined {
  const containers: Container[] = []
  let position = 0
  while (position < text.length) {
    const character = text.charAt(position)
    if (character === '#') {
      position = lineEnd(text, position)
      continue
    }
    if (character === '"' || character === "'") {
      const scanned = scanString(text, position)
      if (scanned.form !== undefined) {
        return scanned.form
      }
      markValue(containers)
      position = scanned.end
      continue
    }
    const form = bracketForm(character, containers) ?? timeForm(text, position)
    if (form !== undefined) {
      return form
    }
    position += 1
  }
  return undefined
}

// Where the comment starting at position ends: its line break, or the end.
function lineEnd(text: string, position: number): number {
  const lineBreak = text.indexOf('\n', position)
  return lineBreak === -1 ? text.length : lineBreak
}

// A value inside a bracket: the innermost inline table no longer ends with a
// comma.
function markValue(containers: Container[]): void {
  const innermost = containers.at(-1)
  if (innermost !== undefined) {
    innermost.endsWithComma = false
  }
}

// Tracks brackets and commas outside strings and comments, and names the
// 1.1-only inline-table form the character completes.
function bracketForm(
  character: string,
  containers: Container[]
): string | undefined {
  if (character === '{' || character === '[') {
    containers.push({ bracket: character, endsWithComma: false })
    return undefined
  }
  if (character === '}' || character === ']') {
    const closed = containers.pop()
    return closed?.endsWithComma === true && character === '}'
      ? 'a trailing comma in an inline table'
      : undefined
  }
  const innermost = containers.at(-1)
  if (innermost === undefined) {
    return undefined
  }
  if (innermost.bracket === '{' && character === '\n') {
    return 'an inline table over several lines'
  }
  if (character === ',') {
    innermost.endsWithComma = true
  } else if (!/\s/.test(character)) {
    innermost.endsWithComma = false
  }
  return undefined
}

// 'a time without seconds' when one starts at position.
function timeForm(text: string, position: number): string | undefined {
  timeWithoutSeconds.lastIndex = position
  return timeWithoutSeconds.test(text) &&
    !beforeOffsetOrDigit.test(text.charAt(position - 1))
    ? 'a time without seconds'
    : undefined
}

// Where the string starting at start ends, or the 1.1-only escape inside it.
function scanString(
  text: string,
  start: number
): { end: number; form?: string } {
  const quote = text.charAt(start)
  const delimiter = text.startsWith(quote.repeat(3), start)
    ? quote.repeat(3)
    : quote
  let position = start + delimiter.length
  while (position < text.length) {
    if (text.startsWith(delimiter, position)) {
      return { end: stringEnd(text, position, delimiter) }
    }
    // Literal strings ('...') have no escapes.
    if (quote === '"' && text.charAt(position) === '\\') {
      const form = escapeForm(text.charAt(position + 1))
      if (form !== undefined) {
        return { end: position, form }
      }
      position += 2
    } else {
      position += 1
    }
  }
  return { end: text.length }
}

// The end of a string whose closing delimiter starts at position: a
// multi-line string may end in one or two quotes of its own.
function stringEnd(text: string, position: number, delimiter: string): number {
  let end = position + delimiter.length
  while (
    delimiter.length === 3 &&
    end < position + 5 &&
    text.charAt(end) === delimiter.charAt(0)
  ) {
    end += 1
  }
  return end
}

function escapeForm(escaped: string): string | undefined {
  return escaped === 'e' || escaped === 'x'
    ? `the \\${escaped} escape`
    : undefined
}
