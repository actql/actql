import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdirSync, mkdtempSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {checkConnectorDispatchBoundary, collectConnectorDispatchBoundary} from './check-connector-dispatch-boundary.mjs';

function fixture(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), 'actql-dispatch-boundary-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  execFileSync('git', ['init', '--quiet', root]);
  for (const directory of ['src/connectors/gmail', 'src/connectors/local', 'src/connectors/salesforce', 'adapters/connectors/hubspot']) {
    mkdirSync(join(root, directory), {recursive: true});
  }
  const write = (path: string, body: string) => {
    const file = join(root, path);
    mkdirSync(dirname(file), {recursive: true});
    writeFileSync(file, body);
  };
  const baseline = (counts: Record<string, unknown>) => write('scripts/connector-dispatch-baseline.json', JSON.stringify(counts));
  baseline({});
  return {root, write, baseline};
}

test('tracked common code matches the connector dispatch baseline', t => {
  const result = checkConnectorDispatchBoundary(process.cwd());
  assert(result.inspected > 0);
  t.diagnostic(`Checked ${result.inspected} common files; ${result.occurrences} occurrences in ${result.files} files match the baseline.`);
});

test('MoonBit and TypeScript dependencies include test imports and generic connector names', t => {
  const {root, write} = fixture(t);
  write('src/shared/moon.pkg', 'import { "actql/actql/connectors/local/driver" } for "wbtest"');
  write('adapters/shared/requests.test.mts', 'import type {Request} from "../connectors/hubspot/host/request.mjs";');
  write('packages/sdk/shared.ts', 'type Request = import("@actql-connectors/gmail").Request;');
  write('packages/sdk/async.cts', 'const driver = require("../../src/connectors/local/driver");');
  const {violations} = collectConnectorDispatchBoundary(root);
  assert.deepEqual([...violations].map(([path, hits]) => [path, hits[0].kind]), [
    ['adapters/shared/requests.test.mts', 'dependency'], ['packages/sdk/async.cts', 'dependency'],
    ['packages/sdk/shared.ts', 'dependency'], ['src/shared/moon.pkg', 'dependency'],
  ]);
  assert.throws(() => checkConnectorDispatchBoundary(root), /src\/shared\/moon\.pkg: expected 0, found 1/u);
});

test('new common directories check connector words in identifiers and strings', t => {
  const {root, write} = fixture(t);
  write('src/new/common.mbt', 'let sample = "salesforce"\npriv struct NativeHubSpotBinding { id : Int }\nlet action = "gmail:message:send"\n');
  write('adapters/new/request.mts', 'const install_gmail_reader = String.raw`x:${"openai"}`; class Bridge { #hubspot = 0; }');
  const {violations} = collectConnectorDispatchBoundary(root);
  assert.deepEqual(violations.get('src/new/common.mbt')?.map(hit => [hit.line, hit.token]),
    [[1, 'salesforce'], [2, 'HubSpot'], [3, 'gmail']]);
  assert.deepEqual(violations.get('adapters/new/request.mts')?.map(hit => hit.token), ['gmail', 'openai', 'hubspot']);
  assert.throws(() => checkConnectorDispatchBoundary(root), /src\/new\/common\.mbt: expected 0, found 3/u);
});

test('connector names are discovered from both implementation trees and provider names are included', t => {
  const {root, write} = fixture(t);
  write('adapters/connectors/future_source/reader.mts', 'export {};');
  write('src/connectors/new_engine/moon.pkg', 'supported_targets = "js"');
  write('src/shared/owner.mbt', 'let a = "future-source"\nlet b = NativeNewEngineLoader\nlet c = "anthropic:gemini:openai"\n');
  assert.deepEqual(collectConnectorDispatchBoundary(root).violations.get('src/shared/owner.mbt')?.map(hit => hit.token),
    ['future-source', 'NewEngine', 'anthropic', 'gemini', 'openai']);
});

test('comments and generic words are ignored without losing quoted identifiers', t => {
  const {root, write} = fixture(t);
  write('src/shared/ok.mbt', '// Gmail is only mentioned\n/* NativeHubSpotBinding */\nlet local = "mock calendar"\nlet notional = 1');
  write('adapters/shared/ok.mts', '/* import x from "../connectors/hubspot/host/index.mjs" */\n// salesforce\nconst mode = "local";');
  write('packages/shared/ok.py', '# Gemini is only mentioned\nlocal = "mock"');
  assert.deepEqual(checkConnectorDispatchBoundary(root), {inspected: 3, files: 0, occurrences: 0, productionImports: 0});
  write('src/shared/ok.mbt', '#|https://example.invalid/gmail:message:send\nlet name = "g\\u006dail"');
  write('packages/shared/ok.py', '#| Gmail comment\nquota = budget // gmail');
  const {violations} = collectConnectorDispatchBoundary(root);
  assert.deepEqual(violations.get('src/shared/ok.mbt')?.map(hit => hit.token), ['gmail', 'gmail']);
  assert.deepEqual(violations.get('packages/shared/ok.py')?.map(hit => hit.token), ['gmail']);
});

test('connector implementation, registration and exact assembly entries are exempt', t => {
  const {root, write} = fixture(t);
  write('src/connectors/gmail/driver.mbt', 'let name = "gmail"');
  write('src/connectors_builtin/register.mbt', 'let name = "gmail"');
  write('src/cmd/native_client/moon.pkg', 'import { "actql/actql/connectors/gmail/host" }');
  write('src/cmd/native_client/dispatch.mbt', 'let name = "gmail"');
  write('src/connectors_builtin_extra/dispatch.mbt', 'let name = "gmail"');
  write('packages/connectors/dispatch.mts', 'const name = "gmail";');
  assert.deepEqual([...collectConnectorDispatchBoundary(root).violations.keys()],
    ['packages/connectors/dispatch.mts', 'src/cmd/native_client/dispatch.mbt', 'src/connectors_builtin_extra/dispatch.mbt']);
});

test('only owned generator outputs are exempt from connector checks', t => {
  const {root, write} = fixture(t);
  const moonInfoHeader = "// Generated using `moon info`, DON'T EDIT IT";
  const descriptor = 'import { "actql/actql/connectors/gmail/host" }';
  write('src/shared/moon.pkg', '');
  write('src/shared/pkg.generated.mbti', `${moonInfoHeader}\n${descriptor}`);
  write('packages/client-wire/client-host.generated.js', 'export const name = "gmail";');
  write('src/orphan/pkg.generated.mbti', `${moonInfoHeader}\n${descriptor}`);
  write('src/shared/private.mbti', descriptor);
  write('adapters/new-common/reader.generated.mts', 'import "../connectors/hubspot/host/reader.mjs";');
  assert.deepEqual([...collectConnectorDispatchBoundary(root).violations].map(([path, hits]) => [path, hits[0].kind]), [
    ['adapters/new-common/reader.generated.mts', 'dependency'],
    ['src/orphan/pkg.generated.mbti', 'dependency'],
    ['src/shared/private.mbti', 'dependency'],
  ]);
  assert.throws(() => checkConnectorDispatchBoundary(root), /reader\.generated\.mts: expected 0, found 1/u);
});

test('common production imports cannot borrow fixture custody', t => {
  const {root, write} = fixture(t);
  write('adapters/shared/worker-fixture.mts', 'export {};');
  write('adapters/shared/entry.mts', 'const run = await import("./worker-fixture.mjs");');
  assert.throws(() => checkConnectorDispatchBoundary(root), /\(fixture dependency: "\.\/worker-fixture\.mjs"\)/u);
});

test('reviewed public fixtures can exercise only their selected connector', t => {
  const {root, write} = fixture(t);
  const entry = 'adapters/workers/adopted-operator-effect.fixture.mts';
  const manifest = 'src/query_integration/moon.pkg';
  const catalogImport = 'import { "actql/actql/connectors/notion/catalog" @property_catalog }';
  write('src/connectors/github/moon.pkg', '');
  write('src/connectors/notion/catalog/moon.pkg', '');
  const original = 'import "../connectors/github/test/github-comment-exchange.fixture.mjs";';
  write(entry, original);
  checkConnectorDispatchBoundary(root);
  write(entry, original + '\nconst foreign = "gmail:message:send";');
  assert.throws(() => checkConnectorDispatchBoundary(root), /adopted-operator-effect.fixture.mts: expected 0, found 1/u);
  write(entry, original);
  write('adapters/workers/product.mts', 'import "./adopted-operator-effect.fixture.mjs";');
  assert.throws(() => checkConnectorDispatchBoundary(root), /product.mts: expected 0, found 1/u);
  rmSync(join(root, 'adapters/workers/product.mts'));
  const formerFixture = 'src/query_integration/notion_original_mapping_wbtest.mbt';
  write(formerFixture, 'test "Notion" {}');
  assert.throws(() => checkConnectorDispatchBoundary(root), /notion_original_mapping_wbtest.mbt: expected 0, found 1/u);
  rmSync(join(root, formerFixture));
  write(manifest, catalogImport + ' for "wbtest"');
  assert.throws(() => checkConnectorDispatchBoundary(root), /src\/query_integration\/moon.pkg: expected 0, found 1/u);
  write(manifest, catalogImport);
  assert.throws(() => checkConnectorDispatchBoundary(root), /src\/query_integration\/moon.pkg: expected 0, found 1/u);
});

test('baseline rejects increases, decreases, removals and new violating files', t => {
  const {root, write, baseline} = fixture(t);
  const path = 'src/shared/existing.mbt';
  baseline({[path]: 1});
  write(path, 'let first = "gmail"');
  assert.deepEqual(checkConnectorDispatchBoundary(root), {inspected: 1, files: 1, occurrences: 1, productionImports: 0});
  write(path, 'let first = "gmail"\nlet second = "salesforce"');
  assert.throws(() => checkConnectorDispatchBoundary(root), /existing\.mbt: expected 1, found 2/u);
  write(path, 'let first = "local"');
  assert.throws(() => checkConnectorDispatchBoundary(root), /existing\.mbt: expected 1, found 0/u);
  rmSync(join(root, path));
  assert.throws(() => checkConnectorDispatchBoundary(root), /existing\.mbt: expected 1, found 0/u);
  write(path, 'let first = "gmail"');
  write('packages/sdk/new.test.mts', 'const operation = "gmail:message:send"');
  assert.throws(() => checkConnectorDispatchBoundary(root), /new\.test\.mts: expected 0, found 1/u);
});


test('Connector production imports must match the baseline in both directions', t => {
  const {root, write, baseline} = fixture(t);
  const existing = 'src/connectors/local/driver/moon.pkg';
  const added = 'src/connectors/local/new/moon.pkg';
  const production = 'import { "actql/actql/execution_relation" @execution }';
  const testOnly = '\nimport { "actql/actql/physical_resources" } for "wbtest"' +
    '\nimport { "actql/actql/source_value" } for "test"';
  baseline({connectorProductionImports: {[existing]: {imports: {execution_relation: 1}}}});
  write(existing, production + testOnly);
  write('src/connectors/gmail/tests/moon.pkg', production);
  assert.equal(checkConnectorDispatchBoundary(root).productionImports, 1);
  write(existing, testOnly);
  assert.throws(() => checkConnectorDispatchBoundary(root), /production import execution_relation: expected 1, found 0/u);
  rmSync(join(root, existing));
  assert.throws(() => checkConnectorDispatchBoundary(root), /production import execution_relation: expected 1, found 0/u);
  baseline({connectorProductionImports: {}});
  write(existing, testOnly);
  assert.equal(checkConnectorDispatchBoundary(root).productionImports, 0);
  baseline({connectorProductionImports: {[existing]: {imports: {execution_relation: 1}}}});
  write(existing, production.replace('execution_relation', 'physical_resources'));
  assert.throws(() => checkConnectorDispatchBoundary(root), /production import physical_resources: expected 0/u);
  write(existing, production);
  write(added, production);
  assert.throws(() => checkConnectorDispatchBoundary(root), /new\/moon\.pkg: production import execution_relation: expected 0/u);
});
