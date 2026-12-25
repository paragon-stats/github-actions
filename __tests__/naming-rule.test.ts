import assert from 'node:assert/strict'
import { test } from 'node:test'
import { Linter } from 'eslint'
import tseslint from 'typescript-eslint'
import { namingRules } from '../eslint-naming.mjs'

const linter = new Linter({ configType: 'flat' })
const config = [
  {
    files: ['**/*.ts'],
    languageOptions: { parser: tseslint.parser },
    plugins: { '@typescript-eslint': tseslint.plugin },
    rules: namingRules
  }
]

// The rules that report something in a snippet of TypeScript; a parse error
// has no rule and fails the test.
function reported(code: string): string[] {
  return linter.verify(code, config, 'sample.ts').map((message) => {
    assert.notEqual(message.ruleId, null, message.message)
    return `${String(message.ruleId)}: ${message.message}`
  })
}

await test('naming rule', async (suite) => {
  const refused: [string, string][] = [
    ['a dollar sign', 'export const ab$cd = 1'],
    ['two letters and a digit', 'export const ab1 = 1'],
    ['a digit between two letters', 'export const a1b = 1'],
    ['a repeated letter and a digit', 'export const ii2 = 1'],
    ['one repeated character', 'export const xxx = 1'],
    ['one repeated character in capitals', 'export const AAA = 1'],
    ['two letters in UPPER_CASE', 'export const A_B = 1'],
    ['foo', 'export const foo = 1'],
    ['bar', 'export const Bar = 1'],
    ['baz', 'export const BAZ = 1'],
    ['qux', 'export const qux = 1'],
    [
      'a call-signature parameter',
      'export interface Caller { (cp1: string): void }'
    ],
    [
      'a construct-signature parameter',
      'export interface Maker { new (cp1: string): object }'
    ],
    [
      'a method-signature parameter',
      'export interface Holder { handle(cp1: string): void }'
    ],
    [
      'an index-signature parameter',
      'export interface Lookup { [ix1: string]: unknown }'
    ],
    [
      'a function-type parameter',
      'export type Handler = (fp1: string) => void'
    ],
    [
      'a constructor-type parameter',
      'export type Maker = new (fp1: string) => object'
    ],
    [
      'a mapped-type key',
      'export type Copy<Source> = { [Ky1 in keyof Source]: Source[Ky1] }'
    ],
    [
      'an infer name',
      'export type Inner<Wrapped> = Wrapped extends Promise<infer Uu1> ? Uu1 : never'
    ],
    ['a tuple label', 'export type Pair = [lb1: string, right: string]'],
    ['a namespace', 'export namespace Ns1 { export const value = 1 }'],
    ['an export alias', 'const hidden = 1\nexport { hidden as hh1 }']
  ]
  for (const [name, code] of refused) {
    await suite.test(`refuses ${name}`, () => {
      assert.notDeepEqual(reported(code), [], code)
    })
  }

  // Three characters pass id-length, so these prove the type-level selectors.
  for (const [name, code] of refused.slice(11)) {
    await suite.test(`refuses ${name} through no-restricted-syntax`, () => {
      assert.ok(
        reported(code).some((line) => line.startsWith('no-restricted-syntax')),
        code
      )
    })
  }

  const accepted: [string, string][] = [
    ['a plain name', 'export const total = 1'],
    ['letters and a digit', 'export const ab2c = 1'],
    ['a leading underscore', 'export const _hidden = 1'],
    ['a bare discard', 'export const [_] = [1]'],
    ['a generic word, left to review', 'export const data = 1'],
    ['UPPER_CASE', 'export const MAX_RETRIES = 3'],
    [
      'long type-level names',
      'export interface Caller { (text: string): void; [key: string]: unknown }\nexport type Pair = [left: string, right: string]\nexport type Copy<Source> = { [Key in keyof Source]: Source[Key] }\nexport type Inner<Wrapped> = Wrapped extends Promise<infer Value> ? Value : never\nconst hidden = 1\nexport { hidden as visible }'
    ]
  ]
  for (const [name, code] of accepted) {
    await suite.test(`accepts ${name}`, () => {
      assert.deepEqual(reported(code), [], code)
    })
  }
})
