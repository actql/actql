#!/usr/bin/env bash
set -euo pipefail

root=$1
observer=$(cd -- "$(dirname -- "$0")" && pwd -P)
base=40c50fd02ddc1eae5d8741450bae893296a7185d
[[ $(uname -s) == Linux && $(uname -m) == x86_64 && $(node -v) == v22.22.0 ]]
git merge-base --is-ancestor "$base" HEAD
mkdir "$root/evidence" "$root/.codex-scratch"
cp "$root/verified.json" "$root/evidence/"
git clone --quiet --shared --no-checkout "$PWD" "$root/source"
git -C "$root/source" checkout --quiet --detach "$base"
cd "$root/source"

# Emit the original fixture and its imports with the checkout's tooling.
npm ci --no-audit --no-fund
npm run build:typescript
node --check scripts/test-packed-salesforce-source.mjs
node --input-type=module - "$observer/entry.mts" <<'JS'
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
const {selectLocalCases} = await import(pathToFileURL(process.argv[2]));
const fixture = selectLocalCases(readFileSync('scripts/test-packed-salesforce-source.mjs', 'utf8'));
assert.match(fixture, /modelResponseTimeout \? \['infer-rate-limit-pure'\]/u);
assert.match(fixture, /for \(const transport of \['local'\]\)/u);
JS
test -z "$(git status --porcelain --untracked-files=no)"

# Verify the actual installation's VM wrapper before starting a Run.
printf '%s\n' '{"private":true,"type":"module"}' > "$root/consumer/package.json"
npm --prefix "$root/consumer" install --ignore-scripts --no-save --no-audit --no-fund \
  "$root/consumer"/actql-*-0.0.0-development.tgz
(cd "$root/consumer"
  ACTQL_MODEL_TERMINAL_ATTACHMENT=installed-wrapper ACTQL_MODEL_TERMINAL_PLAN="$observer/plan.json" \
    node "$observer/observe.mts") > "$root/evidence/attachment.json"
python3 - "$root/evidence/attachment.json" <<'PY'
import json
import sys
from pathlib import Path
assert json.loads(Path(sys.argv[1]).read_text())['observations'] == 0
PY

unset GH_TOKEN NODE_OPTIONS NODE_PATH ACTQL_LOCAL_SOURCE_PROFILE ACTQL_LOCAL_EFFECT_PROFILE ACTQL_LOCAL_STATE_DIR
export ACTQL_TEST_NATIVE_LOCAL_CLI="$root/actql-native-client"
export ACTQL_PACKED_CLIENT_PACKAGES="$root/consumer"
export ACTQL_K429_CLOSED="$root/evidence/terminal-closed.jsonl"
result=0
node --import "$observer/entry.mts" scripts/test-packed-salesforce-source.mjs \
  --model-approval-only --model-approval-response-timeout --keep-artifacts \
  > "$root/private-result.log" 2>&1 || result=$?

# Report only closed phases, counts and same-original comparisons.
python3 "$observer/summarize.py" "$root" "$result"
for scratch in "$root"/.codex-scratch/actql-packed-salesforce-*; do
  if [[ -f "$scratch/model-approval-checkpoint.json" && -f "$scratch/effect-ref.json" ]]; then
    python3 "$observer/read-retained.py" "$scratch" > "$root/evidence/retained-facts.json"
  fi
done
exit "$result"
