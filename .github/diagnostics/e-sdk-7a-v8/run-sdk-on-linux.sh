#!/bin/sh
set -eu
: "${1:?pass the already verified 7a consumer directory}"
: "${2:?pass an empty evidence directory}"
root="$PWD"
trial="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
consumer="$(realpath "$1")"
output="$(realpath "$2")"
sha=7a7375bc022417485f8573d612818ca75a8fd5da
test "$(git rev-parse HEAD)" = "$sha"
test "$(node -p 'process.platform+"/"+process.arch+"/"+process.version')" = linux/x64/v22.22.0
test ! -e "$output/sdk-51-50.json"
test ! -e "$output/sdk-phases.jsonl"
export ACTQL_LOCAL_DIAG_CONSUMER="$consumer" ACTQL_LOCAL_DIAG_OUTPUT="$output"
export ACTQL_LOCAL_DIAG_PLAN="$trial/probe-plan.json" ACTQL_LOCAL_DIAG_DIGEST="$trial/candidate-abi.sha256"
export NODE_OPTIONS="--import=$trial/observe-sdk.mjs"
export ACTQL_TEST_PROJECT_FILE_STORE_REPORT="$output/sdk-51-50.json"
exec node "$root/scripts/test-installed-local-source-interop.mjs" "$consumer" \
  "$consumer/node_modules/@actql/cli-linux-x64-gnu" "$sha" \
  "$consumer/node_modules/@duckdb/node-bindings-linux-x64/libduckdb.so" \
  --project-file-store-inventory sdk-51-50
