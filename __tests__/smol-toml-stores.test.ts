import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { test } from 'node:test'
import type { PluginContext, TransformPluginContext } from 'rollup'
import {
  deadStores,
  rewriteDeadStores,
  rewrittenVersion,
  smolTomlStores
} from '../script/smol-toml-stores.ts'
import { repositoryRoot } from './recorder.ts'

const structFile = join(
  repositoryRoot,
  'node_modules',
  'smol-toml',
  'dist',
  'struct.js'
)
const installedStruct = readFileSync(structFile, 'utf8')

await test('smol-toml dead-store rewrite', async (suite) => {
  await suite.test('removes each store once from the installed library', () => {
    const rewritten = rewriteDeadStores(installedStruct, rewrittenVersion)
    for (const store of deadStores) {
      assert.equal(rewritten.split(store.before).length - 1, 0)
      assert.equal(
        rewritten.split(store.after).length - 1,
        installedStruct.split(store.after).length
      )
    }
    // Only the two expressions differ.
    assert.equal(
      rewritten.length,
      installedStruct.length -
        deadStores.reduce(
          (total, store) => total + store.before.length - store.after.length,
          0
        )
    )
  })

  await suite.test('refuses another library version', () => {
    assert.throws(
      () => rewriteDeadStores(installedStruct, '1.9.2'),
      /smol-toml is 1\.9\.2, but the dead-store rewrite was written for 1\.9\.1/
    )
  })

  await suite.test('refuses a store it cannot find', () => {
    const [first] = deadStores
    assert.ok(first !== undefined)
    assert.throws(
      () =>
        rewriteDeadStores(
          installedStruct.replace(first.before, first.after),
          rewrittenVersion
        ),
      /expected the store in parseInlineTable exactly once, found 0/
    )
  })

  await suite.test('refuses a store found twice', () => {
    const [first] = deadStores
    assert.ok(first !== undefined)
    assert.throws(
      () =>
        rewriteDeadStores(
          installedStruct.replace(
            first.before,
            `${first.before} || ${first.before}`
          ),
          rewrittenVersion
        ),
      /expected the store in parseInlineTable exactly once, found 2/
    )
  })

  await suite.test('refuses a store outside its function', () => {
    const [, second] = deadStores
    assert.ok(second !== undefined)
    assert.throws(
      () =>
        rewriteDeadStores(
          `${second.before}\n${installedStruct.replace(second.before, second.after)}`,
          rewrittenVersion
        ),
      /expected the store in parseArray exactly once, found 1 \(not inside the function\)/
    )
  })

  await suite.test(
    'rewrites only smol-toml struct.js and fails a build without it',
    () => {
      const plugin = smolTomlStores()
      const transform = plugin.transform as (
        this: TransformPluginContext,
        code: string,
        moduleId: string
      ) => { code: string } | null
      const buildEnd = plugin.buildEnd as (
        this: PluginContext,
        error?: Error
      ) => void
      const failures: string[] = []
      const context = {
        error: (message: string) => {
          failures.push(message)
          throw new Error(message)
        }
      } as unknown as PluginContext
      assert.equal(
        transform.call(context as TransformPluginContext, 'x', '/src/other.ts'),
        null
      )
      assert.throws(() => {
        buildEnd.call(context)
      }, /was not in this bundle/)
      buildEnd.call(context, new Error('an earlier failure'))
      assert.equal(failures.length, 1)
      const result = transform.call(
        context as TransformPluginContext,
        installedStruct,
        structFile
      )
      assert.ok(result !== null)
      assert.ok(!result.code.includes(deadStores[0]?.before ?? 'missing'))
      buildEnd.call(context)
      assert.equal(failures.length, 1)
    }
  )
})
