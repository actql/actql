import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtempSync, mkdirSync, writeFileSync, readFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {connectorDispatchViolations, checkConnectorDispatchBoundary, isConnectorTestFixture} from './check-connector-dispatch-boundary.mjs';

const names = ['local', 'duckdb', 'mock', 'reference_compute'];
test('native DATA keys remain distinct from registered connector keys and selector sentinels', () => {
  const source = readFileSync(new URL('../adapters/host-node/host-journal-directory.mjs', import.meta.url), 'utf8');
  const start = source.indexOf('export function hostJournalDirectoryNative(inspector)');
  assert.ok(start >= 0);
  const declaration = source.slice(start);
  for (const path of ['adapters/host-node/host-journal-directory.mjs', 'adapters/host-common/unrelated.mjs']) {
    assert.deepEqual(connectorDispatchViolations(declaration, names, path), []);
    for (const dispatch of [
      "if (provider === 'native') dispatch();",
      'match placement { Native(value) => execute(value) }',
      'const handlers = {local: execute};',
      String.raw`registry.get('d\u0075ckdb')`,
    ]) assert.ok(connectorDispatchViolations(declaration + '\n' + dispatch, names, path).length > 0);
  }
  // A real registration named native still has the same closed key rule.
  assert.ok(connectorDispatchViolations('const handlers = {native: execute};',
    [...names, 'native']).length > 0);
});

test('common implementation files reject concrete dispatch identities', () => {
  assert.ok(checkConnectorDispatchBoundary(process.cwd(), true) > 0);
});

test('a transport mode literal is admitted once and only in its owner', () => {
  const source = "if (!['local', 'remote'].includes(connection.mode)) fail('ForeignInstalledSourceProducer');";
  const owner = 'adapters/host-node/ordinary-source-request-custody.mjs';
  assert.deepEqual(connectorDispatchViolations(source, names, owner), []);
  assert.equal(connectorDispatchViolations(source + "\nif (provider === 'local') dispatch();", names, owner).length, 1);
  assert.equal(connectorDispatchViolations(source + "\nif (provider === 'duckdb') dispatch();", names, owner).length, 1);
  assert.equal(connectorDispatchViolations(source + '\nconst handlers = {local: execute};', names, owner).length, 1);
  for (const other of ['adapters/host-common/strategy.mjs', 'adapters/host-node/ordinary-source-managed.mjs']) {
    assert.equal(connectorDispatchViolations(source, names, other).length, 1);
  }
});

test('concrete comparisons variants and dispatch tables are rejected', () => {
  for (const source of [
    'if id == "duckdb" { run() }',
    'if (id === "local") run();',
    'switch (id) { case "duckdb": return run(); }',
    'match implementation { Native(value) => execute(value); Local(value) => execute(value) }',
    'enum Placement { Local; DuckDB }',
    'const handlers = { duckdb: execute, local: evaluate };',
    'new Map([["reference_compute", run]])',
    'registry.get("duckdb")',
    'registry.get("DuckDB")',
    'if (placement === "native") execute();',
    String.raw`if (id === "d\u0075ckdb") run();`,
    String.raw`if (id === 'd\x75ckdb') run();`,
    'switch (id) { case `duckdb`: run(); }',
  ]) assert.ok(connectorDispatchViolations(source, names).length > 0, source);
});

test('opaque lookup identity checks and transported labels are allowed', () => {
  for (const source of [
    'const implementation = installed.get(registration); implementation.run(task);',
    '@connector.capability_implementation(entries, registration)',
    'if (expected === actual) return output;',
    'return {label: description.name, reason: rejection};',
    '// DuckDB Local Native "duckdb"\ninstalled.get(id);',
    '/* case "duckdb": Local(value) */ installed.get(id);',
  ]) assert.deepEqual(connectorDispatchViolations(source, names), [], source);
});

test('measurement Host labels are admitted once and only in their owners', () => {
  const source = 'if value.host != "native" || value.concurrency != 1 { raise PolicyWireStop }';
  for (const path of ['src/physical_strategy_host/operational_conditions.mbt',
    'src/physical_strategy_host/operational_estimates.mbt']) {
    assert.deepEqual(connectorDispatchViolations(source, names, path), []);
    assert.equal(connectorDispatchViolations(source, names, 'src/physical_strategy/dispatch.mbt').length, 1);
    assert.equal(connectorDispatchViolations(source + '\nif id == "native" { dispatch() }', names, path).length, 1);
    assert.equal(connectorDispatchViolations(source + '\nmatch placement { Native(value) => execute(value) }', names, path).length, 1);
  }
});

test('test workers are excluded but a common implementation cannot import their custody', () => {
  assert.equal(isConnectorTestFixture('adapters/host-node/process.fixture.mjs'), true);
  assert.equal(isConnectorTestFixture('adapters/host-node/fixtures/process.mjs'), true);
  assert.equal(isConnectorTestFixture('adapters/host-node/finalizer-fixture.mjs'), true);
  assert.equal(isConnectorTestFixture('adapters/host-node/fixture-owner.mjs'), false);
  for (const suffix of ['mjs', 'mts', 'cts', 'ts', 'tsx']) {
    assert.equal(isConnectorTestFixture(`adapters/host-node/process.fixture.${suffix}`), true);
    assert.equal(isConnectorTestFixture(`adapters/host-node/process-fixture.${suffix}`), true);
    assert.equal(isConnectorTestFixture(`adapters/host-node/fixture-owner.${suffix}`), false);
  }
  const root = mkdtempSync(join(tmpdir(), 'actql-dispatch-boundary-'));
  try {
    for (const directory of ['src/connectors/local', 'src/connector_sdk',
      'src/query_planning', 'src/physical_host', 'src/physical_host_dispatch', 'src/physical_strategy', 'src/physical_strategy_host',
      'src/physical_resources', 'src/physical_cost', 'adapters/host-node/fixtures',
      'adapters/host-common', 'scripts/templates']) mkdirSync(join(root, directory), {recursive: true});
    writeFileSync(join(root, 'adapters/host-node/worker.fixture.mjs'), 'connect({mode: "local"})');
    writeFileSync(join(root, 'adapters/host-node/fixtures/process.mjs'), 'connect({mode: "local"})');
    const implementation = join(root, 'adapters/host-common/strategy.mjs');
    writeFileSync(implementation, 'installed.get(registration)');
    assert.equal(checkConnectorDispatchBoundary(root), 1);
    for (const statement of [
      "import {run} from '../host-node/worker.fixture.mjs';",
      "import '../host-node/fixtures/process.mjs';",
      "const run = await import('../host-node/worker.fixture.mjs');",
      "import {finalizerCase} from '../host-node/finalizer-fixture.mjs';",
    ]) {
      writeFileSync(implementation, statement);
      assert.throws(() => checkConnectorDispatchBoundary(root), /test fixture imported by common implementation/);
    }
  } finally {
    rmSync(root, {recursive: true, force: true});
  }
});

test('an observation scope default cannot hide concrete dispatch in the same owner', () => {
  const path = 'adapters/host-common/observation.mjs';
  const defaults = "const {deliver, scope = 'local', revision = 'metadata/0.1'} = options;";
  assert.deepEqual(connectorDispatchViolations(defaults, names, path), []);
  assert.equal(connectorDispatchViolations(defaults, names, 'adapters/host-common/strategy.mjs').length, 1);
  assert.equal(connectorDispatchViolations(defaults + "if (scope === 'local') dispatch();", names, path).length, 1);
});

test('native filesystem property lookups are admitted once and only in their owners', () => {
  const source = "const nativeRealpath = Object.getOwnPropertyDescriptor(realpathSync, 'native')?.value;";
  for (const path of ['adapters/host-node/client-request-journal-facility.mjs',
    'adapters/host-common/sqlite-format-inspection.mjs']) {
    assert.deepEqual(connectorDispatchViolations(source, names, path), []);
    assert.equal(connectorDispatchViolations(source.replace("'native'", "'local'"), names, path).length, 1);
    assert.equal(connectorDispatchViolations(source + "\nif (provider === 'native') selectNative();", names, path).length, 1);
  }
  assert.equal(connectorDispatchViolations(source, names, 'adapters/host-node/client-request-journal.mjs').length, 1);
});

test('an allowance that no longer matches its owner is reported', () => {
  const root = mkdtempSync(join(tmpdir(), 'actql-dispatch-allowance-'));
  try {
    for (const directory of ['src/connectors/local', 'src/connector_sdk',
      'src/query_planning', 'src/physical_host', 'src/physical_host_dispatch', 'src/physical_strategy', 'src/physical_strategy_host',
      'src/physical_resources', 'src/physical_cost', 'adapters/host-node',
      'adapters/host-common', 'scripts/templates']) mkdirSync(join(root, directory), {recursive: true});
    const owner = join(root, 'adapters/host-common/observation.mjs');
    writeFileSync(owner, "const {scope = 'local'} = options;");
    assert.equal(checkConnectorDispatchBoundary(root), 1);
    assert.throws(() => checkConnectorDispatchBoundary(root, true), /literal allowance for a file that is not inspected/);
    writeFileSync(owner, 'const {scope} = options;');
    assert.throws(() => checkConnectorDispatchBoundary(root), /unused literal allowance/);
  } finally {
    rmSync(root, {recursive: true, force: true});
  }
});
