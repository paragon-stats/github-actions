// The rules of SonarCloud's "Sonar way" profile for TypeScript, so a finding
// the quality gate would report fails npm run lint first. eslint-plugin-sonarjs
// carries SonarJS's own rules; the rest of the profile is rules SonarJS takes
// from other ESLint plugins, listed from the metadata of SonarSource/SonarJS
// at f7ed2cf (packages/analysis/src/jsts/rules/S*/meta.ts with a
// defaultQualityProfiles entry of "Sonar way"). Rules for React, JSX, Angular,
// Vue and Testing Library are left out: this repository has no such code.
// The profile's two eslint-plugin-import rules (S3863 no-duplicates, S6861
// no-mutable-exports) are not covered here.
import sonarjs from 'eslint-plugin-sonarjs'
import unicorn from 'eslint-plugin-unicorn'

const unicornRules = [
  'catch-error-name',
  'consistent-date-clone',
  'consistent-empty-array-spread',
  'consistent-function-scoping',
  'no-abusive-eslint-disable',
  'no-accessor-recursion',
  'no-anonymous-default-export',
  'no-array-callback-reference',
  'no-instanceof-builtins',
  'no-invalid-fetch-options',
  'no-named-default',
  'no-negation-in-equality-check',
  'no-object-as-default-parameter',
  'no-single-promise-in-promise-methods',
  'no-this-assignment',
  'no-typeof-undefined',
  'no-unnecessary-polyfills',
  'no-unreadable-iife',
  'no-useless-fallback-in-spread',
  'no-useless-length-check',
  'no-useless-promise-resolve-reject',
  'no-useless-spread',
  'numeric-separators-style',
  'prefer-array-find',
  'prefer-array-flat',
  'prefer-array-flat-map',
  'prefer-array-index-of',
  'prefer-array-some',
  'prefer-blob-reading-methods',
  'prefer-class-fields',
  'prefer-code-point',
  'prefer-default-parameters',
  'prefer-dom-node-dataset',
  'prefer-dom-node-remove',
  'prefer-includes',
  'prefer-modern-dom-apis',
  'prefer-modern-math-apis',
  'prefer-negative-index',
  'prefer-node-protocol',
  'prefer-number-properties',
  'prefer-prototype-methods',
  'prefer-set-has',
  'prefer-set-size',
  'prefer-string-raw',
  'prefer-string-replace-all',
  'prefer-string-trim-start-end',
  'prefer-type-error',
  'require-module-specifiers'
]

const coreRules = [
  'no-empty',
  'no-lone-blocks',
  'no-octal',
  'no-multi-str',
  'no-self-assign',
  'no-unreachable-loop',
  'no-caller',
  'no-unsafe-negation',
  'no-sparse-arrays',
  'prefer-regex-literals',
  'no-extra-boolean-cast',
  'no-import-assign',
  'no-loss-of-precision',
  'no-constructor-return',
  'no-extra-bind',
  'no-constant-binary-expression',
  'no-unneeded-ternary',
  'no-useless-rename',
  'prefer-object-has-own',
  'no-proto',
  'no-octal-escape',
  'no-case-declarations',
  'no-sequences'
]

const typescriptRules = [
  'prefer-readonly',
  'no-misused-new',
  'prefer-literal-enum-member',
  'prefer-return-this-type',
  'no-confusing-non-null-assertion',
  'no-unnecessary-type-constraint',
  'no-duplicate-enum-values',
  'no-mixed-enums',
  'prefer-as-const',
  'prefer-promise-reject-errors'
]

/**
 * @param {string} prefix
 * @param {string[]} names
 * @returns {import('eslint').Linter.RulesRecord}
 */
const errorFor = (prefix, names) =>
  Object.fromEntries(names.map((name) => [`${prefix}${name}`, 'error']))

// The plugin's recommended configuration is its share of "Sonar way".
const sonarRecommended = /** @type {import('eslint').Linter.Config} */ (
  sonarjs.configs?.recommended
)

/** @type {import('eslint').Linter.Config} */
export const sonarWay = {
  plugins: { sonarjs, unicorn },
  rules: {
    ...sonarRecommended.rules,
    ...errorFor('unicorn/', unicornRules),
    ...errorFor('', coreRules),
    ...errorFor('@typescript-eslint/', typescriptRules)
  }
}
