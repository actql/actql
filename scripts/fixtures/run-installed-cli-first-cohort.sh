#!/bin/sh
set -eu
if [ "$#" -ne 3 ]; then
  printf '%s\n' 'Run from the checkout as run-installed-cli-first-cohort.sh verify|all|g5|g8|g10 CONSUMER SOURCE_SHA' >&2
  exit 2
fi
case "$1" in
  verify|all|g5|g8|g10) selection=$1 ;;
  *) exit 2 ;;
esac
test "$(uname -s)/$(uname -m)" = Linux/x86_64
test "$(node --version)" = v22.22.0
repo=$(pwd -P)
consumer=$(CDPATH= cd -- "$2" && pwd -P)
source_sha=$3
platform="$consumer/node_modules/@actql/cli-linux-x64-gnu"
local_runtime="$consumer/node_modules/@actql/local-node/_build/local-runtime"
native_cli="$platform/bin/actql-native-client"
preload="$repo/scripts/fixtures/packed-salesforce-query-model-imports.mjs"
test -f "$preload"
cmp "$platform/artifact.json" "$local_runtime/artifact.json"
cmp "$platform/local-runtime.json" "$local_runtime/local-runtime.json"
node --input-type=module - "$platform" "$source_sha" <<'JS'
import {admitInstalledNativeArtifact} from './scripts/native-cli-artifact-reader.mjs';
const [platform, sourceSha] = process.argv.slice(2);
const artifact = await admitInstalledNativeArtifact(platform, sourceSha);
console.log(JSON.stringify({sourceSha: artifact.sourceSha, platform: artifact.platform, binarySha256: artifact.binarySha256}));
JS
export ACTQL_TEST_NATIVE_LOCAL_CLI="$native_cli"
export ACTQL_TEST_NATIVE_LOCAL_SOURCE_SHA="$source_sha"
export ACTQL_TEST_SALESFORCE_PACKED_CONSUMER="$consumer"
run_fixture() {
  case "$1" in
    g5)
      ACTQL_TEST_SALESFORCE_QUERY_MODEL_NATIVE_ENTRY=1 \
        node --import "$preload" --test \
        --test-name-pattern '^adopted DuckDB Query and Model supply one signed Salesforce UPDATE and its cold Result$' \
        "$repo/adapters/connectors/salesforce/test/adopted-salesforce-query-model.test.mjs"
      ;;
    g8)
      node "$repo/scripts/test-installed-local-source-interop.mjs" "$consumer" "$platform" "$source_sha" \
        "$consumer/node_modules/@duckdb/node-bindings-linux-x64/libduckdb.so" --ordered-file-model-effect-cli
      ;;
    g10)
      ACTQL_TEST_SALESFORCE_COMPOSED_NATIVE_ENTRY=1 \
        node --import "$preload" --test \
        --test-name-pattern '^a cold Salesforce approval sends only the unsent CREATE to its original organization after local receipt$' \
        "$repo/adapters/connectors/salesforce/test/adopted-salesforce-effect-recovery.test.mjs"
      ;;
  esac
}

case "$selection" in
  verify) exit 0 ;;
  all)
    evidence=${ACTQL_CLI_FIRST_EVIDENCE:?Set a fresh evidence directory for the three selections}
    mkdir "$evidence"
    failed=0
    for fixture in g5 g8 g10; do
      if run_fixture "$fixture" > "$evidence/$fixture.log" 2>&1; then
        printf '%s %s\n' "$fixture" passed
      else
        fixture_status=$?
        printf '%s %s %s\n' "$fixture" failed "$fixture_status"
        failed=1
      fi
    done
    exit "$failed"
    ;;
  *) run_fixture "$selection" ;;
esac
