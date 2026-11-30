// See: https://typescript-eslint.io/getting-started/typed-linting
import eslint from '@eslint/js'
import { defineConfig } from 'eslint/config'
import tseslint from 'typescript-eslint'
import { namingRules } from './eslint-naming.mjs'
import { sonarWay } from './eslint-sonar.mjs'

export default defineConfig(
  { ignores: ['**/dist/', 'coverage/', 'node_modules/'] },
  eslint.configs.recommended,
  tseslint.configs.strictTypeChecked,
  tseslint.configs.stylisticTypeChecked,
  sonarWay,
  {
    // No comment in the code can switch a rule off, and a stale one fails.
    linterOptions: {
      noInlineConfig: true,
      reportUnusedDisableDirectives: 'error'
    },
    languageOptions: {
      parserOptions: {
        projectService: true,
        tsconfigRootDir: import.meta.dirname
      }
    },
    rules: namingRules
  }
)
