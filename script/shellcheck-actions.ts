// Runs ShellCheck on the run: blocks of every composite action.yml, which
// actionlint does not check, and on the shell files named as arguments, and
// refuses a ${{ }} expression inside any run: block.
//
//   node script/shellcheck-actions.ts [file.sh ...]
import { spawnSync } from 'node:child_process'
import { globSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { basename, dirname, join } from 'node:path'
import { parse } from 'yaml'

interface ActionStep {
  name?: string
  shell?: string
  run?: string
}

interface ActionMetadata {
  runs?: { using?: string; steps?: ActionStep[] }
}

const directory = mkdtempSync(join(tmpdir(), 'shellcheck-actions-'))
const blocks: string[] = []
const problems: string[] = []

for (const actionFile of globSync('*/action.yml').sort()) {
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
    // An expression in run: is pasted into the script before it runs.
    if (step.run.includes('${{')) {
      problems.push(
        `${label}: pass \${{ }} values through env:, not inside run:`
      )
    }
    const blockFile = join(
      directory,
      `${basename(dirname(actionFile))}-${String(position + 1)}.sh`
    )
    writeFileSync(blockFile, `#!/usr/bin/env bash\n${step.run}`)
    console.log(`${blockFile}: ${label}`)
    blocks.push(blockFile)
  }
}

// actionlint runs ShellCheck on the workflows' run: blocks; the expression rule
// is checked here for them as well.
interface WorkflowFile {
  jobs?: Record<string, { steps?: ActionStep[] }>
}
for (const workflowFile of globSync('.github/workflows/*.yml').sort()) {
  const workflow = parse(readFileSync(workflowFile, 'utf8')) as WorkflowFile
  for (const [jobName, job] of Object.entries(workflow.jobs ?? {})) {
    for (const [position, step] of (job.steps ?? []).entries()) {
      if (step.run?.includes('${{') === true) {
        problems.push(
          `${workflowFile} job ${jobName} step ${String(position + 1)}: pass \${{ }} values through env:, not inside run:`
        )
      }
    }
  }
}

if (blocks.length === 0) {
  problems.push('no run: block found in any composite action.yml')
}
for (const problem of problems) {
  console.log(`::error::${problem}`)
}

const shellcheck = spawnSync(
  'shellcheck',
  ['--shell=bash', ...blocks, ...process.argv.slice(2)],
  { stdio: 'inherit' }
)
if (shellcheck.error !== undefined) {
  console.log(`::error::could not run shellcheck: ${shellcheck.error.message}`)
}
process.exitCode = problems.length > 0 || shellcheck.status !== 0 ? 1 : 0
