// See: https://rollupjs.org/introduction/
import nodeResolve from '@rollup/plugin-node-resolve'
import typescript from '@rollup/plugin-typescript'

// One self-contained bundle per action, written where its action.yml points.
const actions = ['branch-name', 'release-policy']

/** @type {import('rollup').RollupOptions[]} */
const config = actions.map((action) => ({
  input: `src/${action}/index.ts`,
  output: {
    esModule: true,
    file: `${action}/dist/index.js`,
    format: 'es',
    inlineDynamicImports: true
  },
  plugins: [
    // allowJs and checkJs are for type-checking the .mjs configuration files only.
    typescript({ include: ['src/**/*.ts'], allowJs: false, checkJs: false }),
    nodeResolve({ preferBuiltins: true })
  ]
}))

export default config
