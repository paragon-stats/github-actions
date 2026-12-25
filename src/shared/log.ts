import { readFileSync } from 'node:fs'

// The two log calls the actions make. actionLog writes them as the runner reads
// them; tests pass a recorder.
export interface Log {
  info(message: string): void
  error(message: string): void
}

// A control character could end the log line and start a workflow command on
// the next, so each is replaced by a space.
export function printable(text: string): string {
  return text.replaceAll(/\p{Cc}/gu, ' ')
}

// A line of the step log; an error line is a workflow command that also makes
// an annotation.
export const actionLog: Log = {
  info: (message) => {
    process.stdout.write(`${printable(message)}\n`)
  },
  error: (message) => {
    process.stdout.write(`::error::${printable(message)}\n`)
  }
}

// The runner passes the input <name> of a JavaScript action as the environment
// variable INPUT_<NAME>, upper-cased with spaces replaced by underscores.
export function input(name: string): string {
  return process.env[`INPUT_${name.replaceAll(' ', '_').toUpperCase()}`] ?? ''
}

export function messageOf(error: unknown): string {
  return error instanceof Error ? error.message : String(error)
}

// The file's text, or undefined after logging why it could not be read.
export function readText(path: string, log: Log): string | undefined {
  try {
    return readFileSync(path, 'utf8')
  } catch (error) {
    log.error(`cannot read ${path}: ${messageOf(error)}`)
    return undefined
  }
}
