// smol-toml's dist/struct.js stores a character code in `c` inside two `if`
// tests and overwrites it before any read, which CodeQL's
// js/useless-assignment-to-local reports in the committed release-policy
// bundle. This rollup plugin removes those two stores and nothing else. It is
// written for one published version and fails the build on any other, so a
// library update is re-checked by hand. It has no purpose once smol-toml drops
// the stores upstream.
import { readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import type { Plugin } from 'rollup'

export const rewrittenVersion = '1.9.1'

const recheck = `re-check the two stores in smol-toml's dist/struct.js (parseInlineTable, parseArray) and update script/smol-toml-stores.ts`

// The assignment expression's value is the character code it stores, so the
// comparison sees the same number; the stored value is never read, because
// the true branch returns and the false branch assigns `c` again before
// reading it.
export const deadStores = [
  {
    functionName: 'parseInlineTable',
    before: '(c = ctx.s.charCodeAt(ctx.p)) === 0x7d /* } */',
    after: 'ctx.s.charCodeAt(ctx.p) === 0x7d /* } */'
  },
  {
    functionName: 'parseArray',
    before: '(c = ctx.s.charCodeAt(ctx.p)) === 0x5d /* ] */',
    after: 'ctx.s.charCodeAt(ctx.p) === 0x5d /* ] */'
  }
]

// dist/struct.js with both stores removed; throws when the version differs or
// a store is not found exactly once inside its function.
export function rewriteDeadStores(code: string, version: string): string {
  if (version !== rewrittenVersion) {
    throw new Error(
      `smol-toml is ${version}, but the dead-store rewrite was written for ${rewrittenVersion}: ${recheck}`
    )
  }
  let rewritten = code
  for (const store of deadStores) {
    const found = rewritten.split(store.before).length - 1
    const position = rewritten.indexOf(store.before)
    const functionStart = rewritten.indexOf(`function ${store.functionName}(`)
    const nextFunction = rewritten.indexOf(
      '\nexport function ',
      functionStart + 1
    )
    const insideFunction =
      functionStart !== -1 &&
      position > functionStart &&
      (nextFunction === -1 || position < nextFunction)
    if (found !== 1 || !insideFunction) {
      throw new Error(
        `expected the store in ${store.functionName} exactly once, found ${String(found)}${insideFunction ? '' : ' (not inside the function)'}: ${recheck}`
      )
    }
    rewritten = rewritten.replace(store.before, store.after)
  }
  return rewritten
}

const structModule = '/node_modules/smol-toml/dist/struct.js'

export function smolTomlStores(): Plugin {
  let applied = false
  return {
    name: 'smol-toml-dead-stores',
    transform(code, moduleId) {
      if (!moduleId.replaceAll('\\', '/').endsWith(structModule)) {
        return null
      }
      const manifest = JSON.parse(
        readFileSync(join(dirname(moduleId), '..', 'package.json'), 'utf8')
      ) as { version?: string }
      applied = true
      return {
        code: rewriteDeadStores(code, manifest.version ?? 'unknown'),
        map: null
      }
    },
    buildEnd(error) {
      if (error === undefined && !applied) {
        this.error(
          `smol-toml's dist/struct.js was not in this bundle, so the dead-store rewrite did nothing: ${recheck}`
        )
      }
    }
  }
}
