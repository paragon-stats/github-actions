// See: https://rollupjs.org/introduction/
import nodeResolve from '@rollup/plugin-node-resolve'
import typescript from '@rollup/plugin-typescript'
import { smolTomlStores } from './script/smol-toml-stores.ts'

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
    nodeResolve({ preferBuiltins: true }),
    // Only release-policy bundles smol-toml; the plugin fails a build it does
    // not apply to.
    ...(action === 'release-policy' ? [smolTomlStores()] : [])
  ]
}))

export default config
