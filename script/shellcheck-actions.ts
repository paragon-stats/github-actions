// Runs ShellCheck on the run: blocks of every composite action.yml, which
// actionlint does not check, and on the shell files named as arguments. It
// refuses a ${{ }} expression inside any run: block, and a # shellcheck
// directive in any run: block or named file, since a directive can switch a
// check off.
//
//   node script/shellcheck-actions.ts [file.sh ...]
import { spawnSync } from 'node:child_process'
import {
  existsSync,
  globSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync
} from 'node:fs'
import { tmpdir } from 'node:os'
import { basename, delimiter, dirname, isAbsolute, join } from 'node:path'
import { parse } from 'yaml'
import { byCodePoint } from '../src/shared/order.ts'

interface ActionStep {
  name?: string
  shell?: string
  run?: string
}

interface ActionMetadata {
  runs?: { using?: string; steps?: ActionStep[] }
}

interface WorkflowFile {
  jobs?: Record<string, { steps?: ActionStep[] }>
}

const directive = /^[ \t]*#[ \t]*shellcheck[ \t]/m
const problems: string[] = []

// The rules for shell text wherever it lives.
function checkShellText(label: string, text: string, inRunBlock: boolean) {
  // An expression in run: is pasted into the script before it runs.
  if (inRunBlock && text.includes('${{')) {
    problems.push(`${label}: pass \${{ }} values through env:, not inside run:`)
  }
  if (directive.test(text)) {
    problems.push(`${label}: a # shellcheck directive is not allowed`)
  }
}

const directory = mkdtempSync(join(tmpdir(), 'shellcheck-actions-'))
const blocks: string[] = []

for (const actionFile of globSync('*/action.yml').sort(byCodePoint)) {
  const metadata = parse(readFileSync(actionFile, 'utf8')) as ActionMetadata
  if (metadata.runs?.using !== 'composite') {
    continue
  }
  for (const [position, step] of (metadata.runs.steps ?? []).entries()) {
    if (step.run === undefined) {
      continue
    }
    const label = `${actionFile} step ${String(position + 1)} (${step.name ?? 'unnamed'})`
    if (step.shell !== 'bash') {
      problems.push(
        `${label}: shell is ${step.shell ?? 'unset'}, expected bash`
      )
    }
    checkShellText(label, step.run, true)
    const blockFile = join(
      directory,
      `${basename(dirname(actionFile))}-${String(position + 1)}.sh`
    )
    writeFileSync(blockFile, `#!/usr/bin/env bash\n${step.run}`)
    console.log(`${blockFile}: ${label}`)
    blocks.push(blockFile)
  }
}

// actionlint runs ShellCheck on the workflows' run: blocks; the two rules
// above are checked here for them as well.
for (const workflowFile of globSync('.github/workflows/*.yml').sort(
  byCodePoint
)) {
  const workflow = parse(readFileSync(workflowFile, 'utf8')) as WorkflowFile
  for (const [jobName, job] of Object.entries(workflow.jobs ?? {})) {
    for (const [position, step] of (job.steps ?? []).entries()) {
      if (step.run !== undefined) {
        checkShellText(
          `${workflowFile} job ${jobName} step ${String(position + 1)}`,
          step.run,
          true
        )
      }
    }
  }
}

const shellFiles = process.argv.slice(2)
for (const shellFile of shellFiles) {
  checkShellText(shellFile, readFileSync(shellFile, 'utf8'), false)
}

// A .shellcheckrc switches checks off for every script below it, the pinned
// actionlint's ShellCheck included, which has no option to ignore one.
for (const rcFile of globSync('**/.shellcheckrc', {
  exclude: (entry) => entry === 'node_modules'
})) {
  problems.push(`${rcFile}: a .shellcheckrc is not allowed`)
}

if (blocks.length === 0) {
  problems.push('no run: block found in any composite action.yml')
}
for (const problem of problems) {
  console.log(`::error::${problem}`)
}

// ShellCheck by the absolute path of the first absolute PATH directory that
// holds it, so a relative entry such as . in PATH can never supply it.
const shellcheckFile = (process.env.PATH ?? '')
  .split(delimiter)
  .filter((pathDirectory) => isAbsolute(pathDirectory))
  .map((pathDirectory) =>
    join(
      pathDirectory,
      process.platform === 'win32' ? 'shellcheck.exe' : 'shellcheck'
    )
  )
  .find((candidate) => existsSync(candidate))
let shellcheckStatus: number | null = null
if (shellcheckFile === undefined) {
  console.log('::error::shellcheck is not in any absolute PATH directory')
} else {
  console.log(`shellcheck: ${shellcheckFile}`)
  shellcheckStatus = spawnSync(
    shellcheckFile,
    ['--norc', '--shell=bash', ...blocks, ...shellFiles],
    { stdio: 'inherit' }
  ).status
}
rmSync(directory, { recursive: true })
process.exitCode = problems.length > 0 || shellcheckStatus !== 0 ? 1 : 0
