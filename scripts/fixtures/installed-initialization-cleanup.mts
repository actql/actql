import assert from 'node:assert/strict';
import {mkdtemp, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createInstalledConnectorTable} from '../../adapters/host-node/installed-connectors.mjs';

type Scenario = {mode: 'adapter' | 'multi-source'; kind: 'source' | 'effect';
  defect: 'registration' | 'revision' | 'environmentWire' | 'prepareCaptured' | 'prepareRecovered'; failClose?: boolean};
type Failure = {code: string; primaryFailure?: {code?: string}; cleanupPending: boolean;
  cleanupHandle: {retry(): Promise<unknown>; status(): {pending: boolean; owners: unknown[]; errors: {error: unknown}[]}}};
const scenario: Scenario = JSON.parse(process.argv[2]!);
const root = await mkdtemp(join(tmpdir(), 'actql-initialization-custody-'));
const sourceVersion = 'actql-installed-cleanup-source/0.1';
const effectVersion = 'actql-installed-cleanup-effect/0.1';
const registration = 'cleanup';
const revision = 'cleanup/0.1';
const closeFailure = Object.assign(new Error('InjectedInstalledCloseFailure'),
  {code: 'InjectedInstalledCloseFailure'});

function owner(blocked = false) {
  return {blocked, attempts: 0, completed: 0,
    close() {
      this.attempts++;
      if (this.blocked) throw closeFailure;
      this.completed++;
    }};
}

async function writeJson(name: string, value: unknown) {
  const path = join(root, name);
  await writeFile(path, JSON.stringify(value));
  return path;
}

async function rejected(action: () => Promise<unknown>) {
  let failure: Failure | undefined;
  await assert.rejects(action, error => { failure = error as Failure; return true; });
  return failure!;
}

function initializationFailure(failure: Failure, primaryCode: string, primary?: unknown) {
  assert.equal(failure.code, 'InstalledHostInitializationFailed');
  assert.equal(failure.primaryFailure?.code, primaryCode);
  if (primary !== undefined) assert.equal(failure.primaryFailure, primary);
  assert.equal(typeof failure.cleanupHandle?.status, 'function');
  assert.equal(typeof failure.cleanupHandle?.retry, 'function');
  assert.equal(failure.cleanupPending, failure.cleanupHandle.status().pending);
}

async function finishCleanup(failure: Failure, held: ReturnType<typeof owner>, assertNoReopen: () => void) {
  const handle = failure.cleanupHandle;
  const initial = handle.status();
  assert.equal(initial.pending, held.blocked);
  assert.equal(held.attempts, 1, 'initialization must attempt owned cleanup');
  assert.equal(held.completed, held.blocked ? 0 : 1);
  if (held.blocked) {
    assert.equal(initial.owners.length, 1);
    assert.ok(initial.errors.some(item => item.error === closeFailure),
      'the original close error remains inspectable');
    // Concurrent retries must share one drain of the exact acquired owner.
    await Promise.all([handle.retry(), handle.retry()]);
    assert.equal(handle.status().pending, true);
    assert.equal(held.attempts, 2);
    assert.equal(held.completed, 0);
    assertNoReopen();
    held.blocked = false;
    await Promise.all([handle.retry(), handle.retry()]);
    assert.equal(held.attempts, 3);
    assert.equal(held.completed, 1);
  }
  assert.equal(handle.status().pending, false);
  assert.deepEqual(handle.status().owners, []);
  assert.equal(failure.cleanupPending, false);
  const attempts = held.attempts;
  await handle.retry();
  await handle.retry();
  assert.equal(held.attempts, attempts, 'completed cleanup must not close twice');
  assert.equal(held.completed, 1);
  assertNoReopen();
}

type AdapterFixture = {
  connectorRegistration: string; connectorRevision: string; environmentWire: string | null;
  connectorBindings: unknown[]; prepareCaptured?(): void; prepareRecovered?(): void;
  sourceAccess: {sourceRef: string; connection: string; resource: string;
    authorization: {authorize(): Promise<{action: string}>}};
  admitsSource(ref: string): boolean; ledgerCapacity(): void; close(): void;
};
type SourceLoader = typeof import('../../adapters/host-node/installed-source.mjs')['loadInstalledSource'];
type EffectLoader = typeof import('../../adapters/host-node/installed-effect.mjs')['loadInstalledEffect'];

function adapter(held: ReturnType<typeof owner>, index = 0): AdapterFixture {
  const sourceRef = `connector://cleanup/resource-${index}#view`;
  const authorization = {authorize: async () => ({action: 'dispatch'})};
  return {connectorRegistration: registration, connectorRevision: revision,
    environmentWire: '{}', connectorBindings: [],
    prepareCaptured() {}, prepareRecovered() {},
    sourceAccess: {sourceRef, connection: `cleanup:${index}`,
      resource: `resource-${index}`, authorization},
    admitsSource: (ref: string) => ref === sourceRef, ledgerCapacity() {},
    close: () => held.close()};
}

function installConnector(load: (profile: {index: number}) => Promise<ReturnType<typeof adapter>>) {
  let sourceSelections = 0;
  let effectSelections = 0;
  const installation = {check: (profile: unknown) => profile,
    identityParts: (profile: unknown) => [profile], load};
  const connectorTable = createInstalledConnectorTable([{
    name: registration, registration, revision,
    source: {profileVersion: sourceVersion, load: async () => {
      sourceSelections++; return installation;
    }},
    effect: {profileVersion: effectVersion, load: async () => {
      effectSelections++; return installation;
    }},
  }]);
  return {connectorTable, sourceSelections: () => sourceSelections,
    effectSelections: () => effectSelections};
}

async function adapterFailure() {
  const held = owner(scenario.failClose);
  const installed = adapter(held);
  if (scenario.defect === 'registration') {
    installed.connectorRegistration = 'different';
  } else if (scenario.defect === 'revision') {
    installed.connectorRevision = 'cleanup/wrong';
  } else if (scenario.defect === 'environmentWire') {
    installed.environmentWire = null;
  } else {
    delete installed[scenario.defect];
  }
  let loads = 0;
  const selections = installConnector(async () => { loads++; return installed; });
  const path = await writeJson('profile.json', {version: scenario.kind === 'source'
    ? sourceVersion : effectVersion});
  const options = {root, principalId: 'fixture', moon: {}, connectorTable: selections.connectorTable,
    runtimeUrl: new URL(import.meta.url), baseEnvironmentWire: '{}'};
  const load = scenario.kind === 'source'
    ? (await import('../../adapters/host-node/installed-source.mjs')).loadInstalledSource
    : (await import('../../adapters/host-node/installed-effect.mjs')).loadInstalledEffect;
  const failure = await rejected(() => load(path, options as unknown as
    Parameters<SourceLoader>[1] & Parameters<EffectLoader>[1]));
  initializationFailure(failure,
    ['registration', 'revision'].includes(scenario.defect)
      ? 'InstalledConnectorRegistrationMismatch'
      : 'InvalidInstalledEffectInstallation');
  const primary = failure.primaryFailure;
  const assertNoReopen = () => {
    assert.equal(loads, 1, 'cleanup may not reload the adapter');
    assert.equal(selections.sourceSelections(), scenario.kind === 'source' ? 1 : 0);
    assert.equal(selections.effectSelections(), scenario.kind === 'effect' ? 1 : 0);
    assert.equal(failure.primaryFailure, primary);
  };
  await finishCleanup(failure, held, assertNoReopen);
}

async function multiSourceFailure() {
  const first = owner();
  const second = owner(true);
  const loaded = [adapter(first, 0), adapter(second, 1)];
  loaded[1]!.connectorRevision = 'cleanup/wrong';
  const loads = [0, 0];
  const selections = installConnector(async profile => {
    loads[profile.index]!++; return loaded[profile.index]!;
  });
  const paths = await Promise.all([0, 1].map(index =>
    writeJson(`source-${index}.json`, {version: sourceVersion, index})));
  const {loadInstalledSources} = await import('../../adapters/host-node/installed-source.mjs');
  const failure = await rejected(() => loadInstalledSources(paths,
    {root, principalId: 'fixture', moon: {}, connectorTable: selections.connectorTable,
      baseEnvironmentWire: '{}'} as unknown as Parameters<typeof loadInstalledSources>[1]));
  initializationFailure(failure, 'InstalledConnectorRegistrationMismatch');
  const handle = failure.cleanupHandle;
  assert.equal(handle.status().pending, true);
  assert.equal(second.completed, 0);
  assert.ok(second.attempts > 0, 'the failing second source must remain owned');
  assert.deepEqual(loads, [1, 1]);
  const primary = failure.primaryFailure;
  second.blocked = false;
  await Promise.all([handle.retry(), handle.retry()]);
  assert.equal(handle.status().pending, false);
  assert.equal(failure.cleanupPending, false);
  assert.equal(first.completed, 1, 'the already-held first source must close');
  assert.equal(second.completed, 1, 'the failed second source must close');
  const attempts = [first.attempts, second.attempts];
  await handle.retry();
  assert.deepEqual([first.attempts, second.attempts], attempts);
  assert.deepEqual(loads, [1, 1], 'neither source may reload on cleanup retry');
  assert.equal(selections.sourceSelections(), 2);
  assert.equal(selections.effectSelections(), 0);
  assert.equal(failure.primaryFailure, primary);
}

try {
  if (scenario.mode === 'adapter') await adapterFailure();
  else if (scenario.mode === 'multi-source') await multiSourceFailure();
  else throw new TypeError('UnknownInitializationCustodyScenario');
  console.log('initialization custody checked');
} finally {
  await rm(root, {recursive: true, force: true});
}
