#!/usr/bin/env bash
set -euo pipefail

root=$1
observer=$(realpath scripts/diagnostics/listing256/observe-listing-guards.mts)
summarizer=$(realpath scripts/diagnostics/listing256/summarize-run.mjs)
base=62c7cba690a0391487c23d7aa5b3705d524b6fd7
[[ $(uname -s) == Linux && $(uname -m) == x86_64 && $(node -v) == v22.22.0 ]]
git merge-base --is-ancestor "$base" HEAD
# Copy only authored fixtures and the support their original adopter imports.
git archive "$base" adapters scripts spec portability packages/native-cli | tar -xf - -C "$root/consumer"
cd "$root/consumer"
printf '%s\n' '{"private":true,"type":"module"}' > package.json
npm install --ignore-scripts --no-save --no-audit --no-fund \
  @duckdb/node-api@2.0.1-r.1 acorn@8.18.0 esbuild@0.28.2 typescript@5.9.3 vite@8.3.5 yaml@2.9.0 \
  ./actql-client-wire-0.0.0-development.tgz ./actql-sdk-0.0.0-development.tgz \
  ./actql-local-node-0.0.0-development.tgz ./actql-node-0.0.0-development.tgz
mkdir "$root/evidence"
cp "$root/verified.json" "$root/evidence/"
mkdir scratch
node --input-type=module - "$root" <<'NODE'
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import ts from 'typescript';
const root = process.argv[2];
const verified = JSON.parse(readFileSync(join(root, 'verified.json'), 'utf8'));
const sha = name => createHash('sha256').update(readFileSync(name)).digest('hex');
assert.equal(sha(join(root, 'actql-native-client')), verified.nativeCliSha256);
assert.equal(sha('node_modules/@actql/local-node/_build/js/release/build/client_values_host_abi/client_values_host_abi.js'), verified.packedAbiSha256);
const fixture = 'adapters/host-node/model-resume-public.test.mjs';
const original = readFileSync(fixture, 'utf8');
const declaration = '      const env = {...process.env};';
assert.equal(original.split(declaration).length, 2);
writeFileSync(fixture, original.replace(declaration, `${declaration}\n      if (phase === 'approve') env.ACTQL_TEST_LISTING256_APPROVE = '1';`));
// Emit the original fixture closure with the normal ES2022 settings. On the
// pinned Node version, neither .mjs alias resolution nor await using is implicit.
const authored = new Set();
function prepareFixture(path) {
  if (authored.has(path)) return;
  authored.add(path);
  const input = existsSync(path) ? path : path.replace(/\.mjs$/u, '.mts');
  const source = readFileSync(input, 'utf8');
  const emitted = path === input ? source : ts.transpileModule(source, {
    fileName: input,
    compilerOptions: {target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.NodeNext, verbatimModuleSyntax: true},
  }).outputText;
  const module = ts.createSourceFile(path, emitted, ts.ScriptTarget.ES2022, true);
  for (const statement of module.statements) {
    if (!(ts.isImportDeclaration(statement) || ts.isExportDeclaration(statement))) continue;
    const specifier = statement.moduleSpecifier;
    if (specifier && ts.isStringLiteral(specifier) && specifier.text.startsWith('.') &&
        /\.m[jt]s$/u.test(specifier.text)) {
      prepareFixture(resolve(dirname(path), specifier.text));
    }
  }
  if (path !== input) writeFileSync(path, emitted, {flag: 'wx'});
}
const fixtureInputs = [
  fixture,
  'scripts/fixtures/model-resume-public-process.mjs',
  'scripts/fixtures/native-source-infer-adoption.mjs',
  'scripts/fixtures/installed-infer-fixture.mjs',
  'scripts/fixtures/model-provider-binding-fixture.mjs',
  'scripts/fixtures/two-source-public-query.mjs',
  'scripts/fixtures/packed-query-journal.mjs',
];
for (const input of fixtureInputs) prepareFixture(resolve(input));
const url = name => pathToFileURL(resolve('scripts/fixtures', name)).href;
writeFileSync('inputs.json', JSON.stringify({scratch: resolve('scratch'), preserveArtifacts: true, runtime: {
  client: '@actql/node', httpHost: '@actql/local-node/http-host',
  inferFixture: url('installed-infer-fixture.mjs'), providerFixture: url('model-provider-binding-fixture.mjs'),
  environment: resolve('spec/local-check-environment.json'), sourceObserver: url('two-source-public-query.mjs'),
  journalObserver: url('packed-query-journal.mjs'),
  sourceEnvironment: resolve('adapters/host-node/fixtures/query-amount-environment.json'),
  duckdbPackage: resolve('node_modules/@actql/local-node/package.json'),
}}));
NODE
export ACTQL_MODEL_ACCEPTANCE_INPUTS="$PWD/inputs.json"
export ACTQL_TEST_NATIVE_LOCAL_CLI="$root/actql-native-client"
export ACTQL_TEST_INFER_SOURCE_ADOPTER="$PWD/scripts/fixtures/native-source-infer-adoption.mjs"
export ACTQL_TEST_LISTING256_DIAGNOSTIC_ROOT="$root"
node --check adapters/host-node/model-resume-public.test.mjs
node --check scripts/fixtures/model-resume-public-process.mjs
node "$observer" --validate-only > "$root/evidence/preflight.json"
export NODE_OPTIONS="--import=$observer"
unset GH_TOKEN ACTQL_TEST_LISTING256_APPROVE NODE_PATH ACTQL_LOCAL_SOURCE_PROFILE ACTQL_LOCAL_EFFECT_PROFILE ACTQL_LOCAL_STATE_DIR
# Load the parent against a registration-only test module. No test body can
# run during the import preflight, independently of Node's pattern filtering.
import_status=0
node --input-type=module - > "$root/private-import.log" 2>&1 <<'NODE' || import_status=$?
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {writeFileSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
const titles = [];
const key = Symbol.for('actql.listing256.fixture-registration');
globalThis[key] = name => {
  assert.equal(typeof name, 'string');
  titles.push(name);
};
const fixture = pathToFileURL(resolve('adapters/host-node/model-resume-public.test.mjs')).href;
const module = 'data:text/javascript,' + encodeURIComponent(
  "export const test = globalThis[Symbol.for('actql.listing256.fixture-registration')];" +
  "export default test; export const describe = (_name, ...args) => args.find(arg => typeof arg === 'function')();");
const hook = registerHooks({
  resolve(specifier, context, next) {
    if (specifier === 'node:test' && context.parentURL === fixture) return {url: module, shortCircuit: true};
    return next(specifier, context);
  },
});
try {
  await import(fixture);
} finally {
  hook.deregister();
  delete globalThis[key];
}
const expected = 'public Source and Model local: signed INFER resumes from 256 LIST_FILES reports in another process';
const matching = titles.filter(title => title === expected).length;
assert.equal(matching, 1);
writeFileSync(join(process.env.ACTQL_TEST_LISTING256_DIAGNOSTIC_ROOT, 'evidence', 'import-registration.json'),
  JSON.stringify({matching, executed: 0}));
NODE
if (( import_status != 0 )); then
  node --input-type=module - "$root" <<'NODE'
import {readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
const root = process.argv[2];
const log = readFileSync(join(root, 'private-import.log'), 'utf8');
const code = /\bERR_[A-Z0-9_]+\b/u.exec(log)?.[0] ?? 'IMPORT_ERROR';
const evidence = {stage: 'fixture-import', code};
writeFileSync(join(root, 'evidence', 'summary.json'), JSON.stringify(evidence));
console.log(JSON.stringify(evidence));
NODE
  exit "$import_status"
fi
result=0
timeout 360s node --test --test-reporter=./scripts/test-execution-reporter.mts \
  --test-name-pattern='^public Source and Model local: signed INFER resumes from 256 LIST_FILES reports in another process$' \
  adapters/host-node/model-resume-public.test.mjs > "$root/private-result.log" 2>&1 || result=$?
# Only bounded proof fields leave the runner. The TAP can contain private harness values.
NODE_OPTIONS='' node "$summarizer" "$root" "$result"
exit "$result"
