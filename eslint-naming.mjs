// The naming rule as ESLint rules: eslint.config.mjs applies them and
// __tests__/naming-rule.test.ts lints sample code with them.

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
  'rv',
  'foo',
  'bar',
  'baz',
  'qux'
]

// tmp becomes [tT][mM][pP], so Tmp and TMP are refused as well.
/** @param {string} word */
const anyCase = (word) =>
  word.replaceAll(/[a-z]/g, (letter) => `[${letter}${letter.toUpperCase()}]`)

// A name once leading underscores are trimmed: letters, digits and underscores
// only (no $), at least three letters, not one character repeated (xxx), and
// not a filler word.
const fillerPattern = fillerNames.map((word) => anyCase(word)).join('|')
const goodName = String.raw`(?!(?:${fillerPattern})$)(?!(.)\1*$)(?=(?:[^A-Za-z]*[A-Za-z]){3})[A-Za-z0-9_]+`

const namingRule = {
  leadingUnderscore: 'allow',
  trailingUnderscore: 'forbid',
  custom: { regex: `^${goodName}$`, match: true },
  // A bare _ discards a value; it matches no entry below, so it is not checked.
  filter: { regex: '^_+$', match: false }
}

// A quoted key fixed by an outside interface (an input name such as
// 'exempt-pattern', a file name, an ESLint rule id) keeps its own characters;
// it still needs three letters and must not be a filler word.
const quotedNameRule = {
  ...namingRule,
  custom: {
    regex: `^(?!(?:${fillerPattern})$)(?=(?:[^A-Za-z]*[A-Za-z]){3}).+$`,
    match: true
  }
}

// Names naming-convention has no selector for, all in type positions.
const typeLevelNames = [
  'TSCallSignatureDeclaration > Identifier.params',
  'TSConstructSignatureDeclaration > Identifier.params',
  'TSMethodSignature > Identifier.params',
  'TSFunctionType > Identifier.params',
  'TSConstructorType > Identifier.params',
  'TSIndexSignature > Identifier.parameters',
  'TSMappedType > Identifier.key',
  'TSInferType > TSTypeParameter > Identifier.name',
  'TSNamedTupleMember > Identifier.label',
  'TSModuleDeclaration > Identifier.id',
  'ExportSpecifier > Identifier.exported'
]

/** @type {import('eslint').Linter.RulesRecord} */
export const namingRules = {
  // Catches what naming-convention has no selector for: catch parameters
  // and member-assignment targets. It counts underscores, which
  // naming-convention does not.
  'id-length': ['error', { min: 3, exceptionPatterns: ['^_+$'] }],
  // naming-convention has no selector for labels, and nothing here needs one.
  'no-labels': 'error',
  'no-restricted-syntax': [
    'error',
    ...typeLevelNames.map((selector) => ({
      selector: `${selector}[name!=/^(?:_+|_*${goodName})$/u]`,
      message:
        'A name needs three letters, no $, not one repeated character and no filler word.'
    }))
  ],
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
    },
    {
      selector: ['objectLiteralProperty', 'typeProperty'],
      modifiers: ['requiresQuotes'],
      format: null,
      ...quotedNameRule
    }
  ]
}
