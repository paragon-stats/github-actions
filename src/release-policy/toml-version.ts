// The TOML 1.1 forms that a TOML 1.0 parser, such as Python's tomllib, refuses:
// an inline table over several lines or with a trailing comma, the \e and \x
// escapes, and a time without seconds. It scans a document smol-toml has
// already parsed, so it reads only strings, comments and brackets and trusts
// the rest to be well formed.

// HH:MM with no :SS after it.
const timeWithoutSeconds = /[0-9]{2}:[0-9]{2}(?!:)/y
// A time follows T, a space, '=' or a bracket, never a digit, a colon or the
// sign of an offset such as -07:00.
const beforeOffsetOrDigit = /[0-9:+-]/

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
    const innermost = containers.at(-1)
    if (character === '#') {
      const lineEnd = text.indexOf('\n', position)
      position = lineEnd === -1 ? text.length : lineEnd
      continue
    }
    if (character === '"' || character === "'") {
      const scanned = scanString(text, position)
      if (scanned.form !== undefined) {
        return scanned.form
      }
      position = scanned.end
      if (innermost !== undefined) {
        innermost.endsWithComma = false
      }
      continue
    }
    if (character === '{' || character === '[') {
      containers.push({ bracket: character, endsWithComma: false })
    } else if (character === '}' || character === ']') {
      if (containers.pop()?.endsWithComma === true && character === '}') {
        return 'a trailing comma in an inline table'
      }
    } else if (innermost?.bracket === '{' && character === '\n') {
      return 'an inline table over several lines'
    } else if (character === ',') {
      if (innermost !== undefined) {
        innermost.endsWithComma = true
      }
    } else if (!/\s/.test(character) && innermost !== undefined) {
      innermost.endsWithComma = false
    }
    timeWithoutSeconds.lastIndex = position
    if (
      timeWithoutSeconds.test(text) &&
      !beforeOffsetOrDigit.test(text.charAt(position - 1))
    ) {
      return 'a time without seconds'
    }
    position += 1
  }
  return undefined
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
      let end = position + delimiter.length
      // A multi-line string may end in one or two quotes of its own.
      while (
        delimiter.length === 3 &&
        end < position + 5 &&
        text.charAt(end) === quote
      ) {
        end += 1
      }
      return { end }
    }
    // Literal strings ('...') have no escapes.
    if (quote === '"' && text.charAt(position) === '\\') {
      const escaped = text.charAt(position + 1)
      if (escaped === 'e' || escaped === 'x') {
        return { end: position, form: `the \\${escaped} escape` }
      }
      position += 2
      continue
    }
    position += 1
  }
  return { end: text.length }
}
