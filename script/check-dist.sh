#!/usr/bin/env bash
# Rebuilds every action bundle and fails when a */dist/ file differs from the
# build of the sources, or a built one is not in git. The test workflow runs it
# on the checkout; the pre-commit hook runs it on the staged bundles.
set -euo pipefail

bundles='*/dist/*'
npm run bundle

untracked="$(git ls-files --others --exclude-standard -- "$bundles")"
if [[ -n "$untracked" ]]; then
  echo "::error::bundles not in git: $untracked; git add them"
  exit 1
fi
if ! git diff --exit-code --text -- "$bundles"; then
  echo "::error::$bundles differs from the build of the sources: run npm run bundle and commit $bundles"
  exit 1
fi
echo "every $bundles bundle matches its sources"
