import { spawnSync } from 'node:child_process'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import type { TestContext } from 'node:test'
import { fileURLToPath } from 'node:url'
import type { Log } from '../src/shared/log.ts'

export const repositoryRoot = fileURLToPath(new URL('..', import.meta.url))

// A Log that keeps every line, error lines with the prefix the runner reads.
export function recorder(): { lines: string[]; log: Log } {
  const lines: string[] = []
  return {
    lines,
    log: {
      info: (message) => lines.push(message),
      error: (message) => lines.push(`::error::${message}`)
    }
  }
}

// One temporary directory for the test file's process, removed when it exits.
const scratchRoot = mkdtempSync(join(tmpdir(), 'github-actions-'))
process.on('exit', () => {
  rmSync(scratchRoot, { recursive: true })
})

// Writes each named file into a new directory and returns the directory.
export function scratchFiles(files: Record<string, string>): string {
  const directory = mkdtempSync(join(scratchRoot, 'case-'))
  for (const [name, text] of Object.entries(files)) {
    writeFileSync(join(directory, name), text)
  }
  return directory
}

function inputVariable(name: string): string {
  return `INPUT_${name.toUpperCase()}`
}

// The exit code and the input variables are put back afterwards: run() sets
// process.exitCode, which would otherwise fail the test file's own process.
export function runInProcess(
  context: TestContext,
  entry: () => void,
  inputs: Record<string, string>
): { exitCode: typeof process.exitCode; written: string[] } {
  const written: string[] = []
  context.mock.method(process.stdout, 'write', (chunk: string) => {
    written.push(chunk)
    return true
  })
  for (const [name, value] of Object.entries(inputs)) {
    process.env[inputVariable(name)] = value
  }
  try {
    entry()
    return { exitCode: process.exitCode, written }
  } finally {
    process.exitCode = 0
    for (const name of Object.keys(inputs)) {
      Reflect.deleteProperty(process.env, inputVariable(name))
    }
  }
}

// Runs an action entry point as the runner does: inputs as INPUT_<NAME>
// variables, the workspace as the working directory.
export function runEntry(
  entry: string,
  inputs: Record<string, string>,
  workspace: string = repositoryRoot
): { status: number | null; stdout: string } {
  const environment: NodeJS.ProcessEnv = { ...process.env }
  for (const [name, value] of Object.entries(inputs)) {
    environment[inputVariable(name)] = value
  }
  const result = spawnSync(process.execPath, [join(repositoryRoot, entry)], {
    cwd: workspace,
    env: environment,
    encoding: 'utf8'
  })
  return { status: result.status, stdout: result.stdout }
}
