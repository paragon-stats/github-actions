import { spawnSync } from 'node:child_process'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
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

// Runs an action entry point as the runner does: inputs as INPUT_<NAME>
// variables, the workspace as the working directory.
export function runEntry(
  entry: string,
  inputs: Record<string, string>,
  workspace: string = repositoryRoot
): { status: number | null; stdout: string } {
  const environment: NodeJS.ProcessEnv = { ...process.env }
  for (const [name, value] of Object.entries(inputs)) {
    environment[`INPUT_${name.toUpperCase()}`] = value
  }
  const result = spawnSync(process.execPath, [join(repositoryRoot, entry)], {
    cwd: workspace,
    env: environment,
    encoding: 'utf8'
  })
  return { status: result.status, stdout: result.stdout }
}
