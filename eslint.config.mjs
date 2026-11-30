// See: https://typescript-eslint.io/getting-started/typed-linting
import eslint from '@eslint/js'
import { defineConfig } from 'eslint/config'
import tseslint from 'typescript-eslint'

// Whole names that say nothing about what they hold.
const fillerNames = [
  'tmp',
  'temp',
  'buf',
  'buff',
  'ctx',
  'cfg',
  'conf',
  'res',
  'val',
  'obj',
  'str',
  'arr',
  'idx',
  'num',
  'ptr',
  'ret',
  'cnt',
  'len',
  'lst',
  'dict',
  'mgr',
  'msg',
  'req',
  'resp',
  'prm',
  'var',
  'tbl',
  'cur',
  'ele',
  'elem',
  'fn',
  'func',
  'proc',
  'param',
  'dto',
  'rv'
]

// tmp becomes [tT][mM][pP], so Tmp and TMP are refused as well.
/** @param {string} word */
const anyCase = (word) =>
  word.replaceAll(/[a-z]/g, (letter) => `[${letter}${letter.toUpperCase()}]`)

// The rule trims leading underscores before it applies `custom`, so the name
// must have three characters without them and must not be a filler name.
const namingRule = {
  leadingUnderscore: 'allow',
  trailingUnderscore: 'forbid',
  custom: {
    regex: `^(?!(?:${fillerNames.map(anyCase).join('|')})$).{3,}$`,
    match: true
  },
  // A bare _ discards a value; it matches no entry below, so it is not checked.
  filter: { regex: '^_+$', match: false }
}

export default defineConfig(
  { ignores: ['**/dist/', 'coverage/', 'node_modules/'] },
  eslint.configs.recommended,
  tseslint.configs.strictTypeChecked,
  tseslint.configs.stylisticTypeChecked,
  {
    languageOptions: {
      parserOptions: {
        projectService: true,
        tsconfigRootDir: import.meta.dirname
      }
    },
    rules: {
      // Catches what naming-convention has no selector for: catch parameters
      // and member-assignment targets. It counts underscores, which
      // naming-convention does not.
      'id-length': ['error', { min: 3, exceptionPatterns: ['^_+$'] }],
      // naming-convention has no selector for labels, and nothing here needs one.
      'no-labels': 'error',
      '@typescript-eslint/naming-convention': [
        'error',
        { selector: 'default', format: ['camelCase'], ...namingRule },
        {
          selector: 'variable',
          modifiers: ['const'],
          format: ['camelCase', 'UPPER_CASE'],
          ...namingRule
        },
        {
          selector: 'variable',
          modifiers: ['destructured'],
          format: null,
          ...namingRule
        },
        {
          selector: 'import',
          format: ['camelCase', 'PascalCase'],
          ...namingRule
        },
        { selector: 'typeLike', format: ['PascalCase'], ...namingRule },
        { selector: 'enumMember', format: ['PascalCase'], ...namingRule },
        // Names fixed outside this code, such as the snake_case keys of
        // pyproject.toml: their form is not checked, their length is.
        {
          selector: [
            'objectLiteralProperty',
            'typeProperty',
            'classProperty',
            'parameterProperty',
            'objectLiteralMethod',
            'typeMethod'
          ],
          format: null,
          ...namingRule
        }
      ]
    }
  }
)
