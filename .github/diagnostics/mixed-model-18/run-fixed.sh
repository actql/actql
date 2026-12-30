#!/bin/bash
set -euo pipefail

# Run in an isolated, clean cohort 18 checkout with the normal tooling JS already emitted.
# Arguments: checkout, prepared test overlay, verified artifact directory, new evidence directory.
[[ $# == 4 && $(uname -s)/$(uname -m) == Linux/x86_64 && $(node -p process.versions.node) == 22.22.0 ]]
checkout=$(realpath "$1")
overlay=$(realpath "$2")
materials=$(realpath "$3")
evidence=$4
[[ $evidence == /* && $evidence != *[[:space:]]* ]]
revision=8b0b4e388084abd2a909ca6723551f8a5264d6fb
cd "$checkout"
[[ $(git rev-parse HEAD) == "$revision" && -z $(git status --porcelain) ]]
[[ $(node -p "require('$materials/proof.json').sourceSha") == "$revision" ]]
mkdir -m 700 "$evidence"
files=(scripts/fixtures/committed-effect-approval.fixture.mjs scripts/fixtures/packed-cli-model-approval.mjs scripts/test-packed-salesforce-source.mjs)
for file in "${files[@]}"; do
    git check-ignore --quiet "$file"
    test -f "$file" && test -f "$overlay/$file"
    mkdir -p "$evidence/original/$(dirname "$file")"
    cp "$file" "$evidence/original/$file"
done
restore() {
    for file in "${files[@]}"; do
        cp "$evidence/original/$file" "$file"
    done
}
trap restore EXIT
for file in "${files[@]}"; do cp "$overlay/$file" "$file"; done
sha256sum "${files[@]}" > "$evidence/overlay.sha256"
cp "$materials/proof.json" "$evidence/artifacts.json"
export ACTQL_PACKED_CLIENT_PACKAGES="$materials"
export ACTQL_TEST_NATIVE_LOCAL_CLI="$materials/actql-native-client"
mkdir -p ../.codex-scratch
failed=0
for entrance in cli sdk; do
    selection="--model-approval-$entrance-file-http-query-whole"
    status=0
    ACTQL_TEST_CLI_APPROVAL_TRACE="$evidence/$entrance-cli-trace.jsonl" \
        node scripts/test-packed-salesforce-source.mjs "$selection" --keep-artifacts \
        > "$evidence/$entrance.log" 2>&1 || status=$?
    printf '%s\n' "$status" > "$evidence/$entrance.exit"
    if [[ $status != 0 ]]; then failed=1; fi
done
if [[ $failed == 0 ]]; then
    node --input-type=module - "$evidence" > "$evidence/same-program.json" <<'JS'
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
const evidence = process.argv[2];
function report(file, prefix) {
    const lines = readFileSync(join(evidence, file), 'utf8').split('\n').filter(line => line.startsWith(prefix));
    assert.equal(lines.length, 1, prefix);
    return JSON.parse(lines[0].slice(prefix.length));
}
const cli = report('cli.log', 'packed CLI mixed Model Source reservations ');
const sdk = report('sdk.log', 'packed SDK mixed Model recovery ');
assert.equal(cli.programSha256, sdk.programSha256);
console.log(JSON.stringify({programSha256: cli.programSha256, cli, sdk}));
JS
fi
exit "$failed"
