#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
checkout=${1:?checkout}
consumer=${2:?verified consumer}
native_zip=${3:?official Native ZIP}
node_zip=${4:?official Node ZIP}
output=${5:?new output dir}
fixture=${6:?compiled inventory fixture checkout}
selection=${ACTQL_TABLE111_SELECTION:-"$here/selection.json"}
test "$(git -C "$checkout" rev-parse HEAD)" = "$(jq -er .sourceSha "$selection")"
test "$(uname -s)/$(uname -m)" = Linux/x86_64
test "${RUNNER_OS:-}/${RUNNER_ARCH:-}" = Linux/X64
# Only test modules are added, after the normal consumer was installed. The
# official Native/Node packages are used from their existing installation.
for name in cases ledger evidence; do
  path="scripts/fixtures/project-file-store-cli-inventory-$name.mjs"
  test ! -e "$checkout/$path"
done
original="$fixture/scripts/fixtures"
destination="$checkout/scripts/fixtures"
for file in installed-project-file-store.mjs project-file-store-inventory-cases.mjs project-file-store-ledger-observation.mjs; do
  digest="$(jq -er --arg file "$file" '.fixtureInputs[$file]' "$selection")"
  printf '%s  %s\n' "$digest" "$original/$file" | sha256sum --check --status
done
cp "$original/project-file-store-inventory-cases.mjs" "$destination/project-file-store-cli-inventory-cases.mjs"
cp "$original/project-file-store-ledger-observation.mjs" "$destination/project-file-store-cli-inventory-ledger.mjs"
cp "$original/installed-project-file-store.mjs" "$destination/project-file-store-cli-inventory-evidence.mjs"
patch --batch "$destination/project-file-store-cli-inventory-evidence.mjs" "$here/cli-fixture-overlay.patch"
exec node "$here/cli-inventory.mjs" "$checkout" "$consumer" "$native_zip" "$node_zip" "$output"
