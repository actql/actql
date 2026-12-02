import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, open, readFile, rename, rm, stat, writeFile} from 'node:fs/promises';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createHash} from 'node:crypto';
import {admitHostRootFormat} from './host-root-format.mjs';
import {prepareOrdinaryLocalAccount} from './ordinary-local-account.mjs';
import {createLocalResultAuthorization} from './local-result-authorization.mjs';
import {openLocalPublicationStore, prepareLocalPublicationStoreOwnership,
  closePreparedLocalPublicationStoreOwnership} from '../store-local/publication-store.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';

// Actual selected Common, with a test-only artifact locator when the sole
// matching producer belongs to another checkout. Never a product override or
// ordinary installed qualification. Store codec is an explicit test fixture;
// file/format/exclusion/initialization operations below are the real owners.
type Prepared = NonNullable<Awaited<ReturnType<typeof prepareOrdinaryLocalAccount>>>;
type Subjects = Parameters<Prepared['adopt']>[1];
type Selection = NonNullable<Parameters<typeof prepareOrdinaryLocalAccount>[0]['operatorAuthorization']>;
type ResultRuntime = Parameters<typeof createLocalResultAuthorization>[0]['moon'];
type Runtime = Parameters<Prepared['adopt']>[0] & ResultRuntime & Readonly<{
  executionAuthorizationEvaluationJson(value: unknown): string;
}>;
type TestAuthorization = Selection & Readonly<{observe?: () => void}>;
type AccountDocument = Readonly<{
  bootstrap: Readonly<{profile_id: string}>;
  entries: {operation: {any_of: string[]}; outcome: string}[];
}>;
type TestContext = import('node:test').TestContext;

const runtime = process.env.ACTQL_TEST_COMMON_RUNTIME;
const moon: Runtime = await import(runtime === undefined ? new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href
  : pathToFileURL(runtime).href);
const cid = (value: string) => `sha256:${createHash('sha256').update(value).digest('hex')}`;
const scope = cid('ordinary local account fixture');
const subjects: Subjects = {controlConnection: 'local-host', configuredConnections: ['local-files'],
  modelTasks: [['provider', cid('registered Task')]], requestTarget: ['local-host', 'realization']};
const facts = {principalId: 'person', resultName: 'answer', indexKey: {namespaceId: 'local',
  authorityScopeCid: scope, runDefinitionCid: cid('Run fixture')}};

async function fixture(t: TestContext) {
  const parent = await mkdtemp(join(tmpdir(), 'actql-standard-account-'));
  const root = join(parent, 'host');
  let ownership: Awaited<ReturnType<typeof prepareLocalPublicationStoreOwnership>> | undefined,
    store: Awaited<ReturnType<typeof openLocalPublicationStore>> | undefined,
    prepared: Awaited<ReturnType<typeof prepareOrdinaryLocalAccount<TestAuthorization>>>,
    creation: Awaited<ReturnType<typeof admitHostRootFormat>>;
  const close = async () => {
    if (store !== undefined) {await store.close(); store = undefined;}
    if (ownership !== undefined) {
      assert.equal((await closePreparedLocalPublicationStoreOwnership(ownership)).pending, false);
      ownership = undefined;
    }
  };
  t.after(async () => {await close(); await rm(parent, {recursive: true, force: true});});
  const start = async (authorization?: TestAuthorization, requestedSubjects = subjects, prepareBeforeStore = false) => {
    creation = await admitHostRootFormat(root);
    ownership = await prepareLocalPublicationStoreOwnership(join(root, 'publication'));
    prepared = await prepareOrdinaryLocalAccount({root, principal: 'person', preparedOriginal: ownership,
      rootCreation: creation, operatorAuthorization: authorization});
    const installation = prepareBeforeStore ? await prepared!.installationOriginals(moon, requestedSubjects) : undefined;
    if (installation?.journalStartupKind === 'fresh') {
      await assert.rejects(stat(join(root, 'publication', 'store.json')), {code: 'ENOENT'});
      assert.deepEqual(JSON.parse(await readFile(join(root, 'host-format.json'), 'utf8')), {
        version: 'actql-local-host-root/0.1', isolation: 'execution-namespace'});
      await assert.rejects(prepared!.installationOriginals(moon, {...requestedSubjects}),
        {code: 'LocalAccountInitializationChanged'});
    }
    store = await openLocalPublicationStore({directory: join(root, 'publication'),
      storeAuthorityCid: cid(root), capacityBytes: 1024 * 1024, maxObjectBytes: 65536,
      maxObjects: 100, maxContractNodes: 4096, maxContractDepth: 64},
    createPublicationContractControlFixture(), undefined, undefined, ownership);
    const authorized = await prepared?.adopt(moon, requestedSubjects, store);
    if (installation !== undefined) assert.strictEqual(prepared!.journalInstallationOriginals(store), installation);
    return authorized;
  };
  return {root, start, close, marker: join(root, 'host-format.json'),
    journalOriginals() {
      assert(prepared && store);
      assert.throws(() => prepared!.journalInstallationOriginals({...store!}),
        {code: 'LocalAccountJournalOriginalUnavailable'});
      return prepared.journalInstallationOriginals(store);
    },
    config: join(root, 'account', 'account.json'), intent: join(root, 'account-initialization.json'),
    initialize: async () => {
      creation = await admitHostRootFormat(root);
      ownership = await prepareLocalPublicationStoreOwnership(join(root, 'publication'));
      prepared = await prepareOrdinaryLocalAccount({root, principal: 'person', preparedOriginal: ownership,
        rootCreation: creation});
    },
  };
}

test('ordinary Local durably adopts the actual standard profile and reopens without regrant', async t => {
  const f = await fixture(t);
  const authorization = await f.start();
  const config = await readFile(f.config), intent = await readFile(f.intent), marker = await readFile(f.marker);
  assert.equal((await stat(f.config)).mode & 0o777, 0o600);
  const parsed = JSON.parse(config as unknown as string) as AccountDocument;
  assert.equal(parsed.bootstrap.profile_id, 'actql-local-standard');
  const authorize = createLocalResultAuthorization({moon, authorization,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope});
  assert.equal(await authorize(facts), true);
  await f.close();
  const reopened = await f.start();
  assert.equal(reopened!.accountConfig, authorization!.accountConfig);
  assert.deepEqual(await readFile(f.config), config);
  assert.deepEqual(await readFile(f.intent), intent);
  assert.deepEqual(await readFile(f.marker), marker);
  await assert.rejects(stat(join(f.root, 'reviewer.pem')), {code: 'ENOENT'});
});

test('ordinary Local prepares one immutable installation Account before Publisher adoption', async t => {
  const f = await fixture(t);
  await f.start(undefined, subjects, true);
  const initial = f.journalOriginals();
  assert.equal(initial.journalStartupKind, 'fresh');
  const document = JSON.parse(initial.accountOriginal) as AccountDocument;
  for (const entry of document.entries) if (entry.operation.any_of.includes('read')) entry.outcome = 'deny';
  const restricted = JSON.stringify(document);
  await writeFile(f.config, restricted);
  await f.close();
  const reopened = await f.start(undefined, subjects, true);
  const retained = f.journalOriginals();
  assert.equal(retained.journalStartupKind, 'retained');
  assert.equal(retained.accountOriginal, initial.accountOriginal);
  assert.equal(retained.settingsOriginal, initial.settingsOriginal);
  assert.equal(await createLocalResultAuthorization({moon, authorization: reopened,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope})(facts), false);
  assert.equal(await readFile(f.config, 'utf8'), restricted);
});

test('ordinary Local adopts the complete Source and Model inventory beyond former independent counts', async t => {
  const f = await fixture(t);
  const selected: Subjects = {...subjects,
    configuredConnections: Array.from({length: 129}, (_, index) => `source-${index}`),
    modelTasks: Array.from({length: 65}, (_, index) => ['provider', cid(`registered Task ${index}`)])};
  const authorization = await f.start(undefined, selected);
  const original = await readFile(f.config, 'utf8');
  const account = moon.executionAuthorizationAdmit(original);
  const document = JSON.parse(original) as AccountDocument;
  assert.equal(document.entries.length, 198);
  const outcome = (connection: string, resource: string, operation: string) => JSON.parse(
    moon.executionAuthorizationEvaluationJson(moon.executionAuthorizationEvaluate(
      account, 'person', connection, resource, operation))).outcome;
  for (const connection of selected.configuredConnections) {
    assert.equal(outcome(connection, 'records', 'read'), 'allow');
  }
  for (const [connection, task] of selected.modelTasks) {
    assert.equal(outcome(connection, task, 'infer'), 'allow');
  }
  assert.equal(outcome('unregistered', 'records', 'read'), 'deny');
  const authorize = createLocalResultAuthorization({moon, authorization,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope});
  assert.equal(await authorize(facts), true);
  for (const entry of document.entries) {
    if (entry.operation.any_of.includes('read')) entry.outcome = 'deny';
  }
  const restricted = JSON.stringify(document);
  await writeFile(f.config, restricted);
  assert.equal(await authorize(facts), false);
  await f.close();
  const reopened = await f.start(undefined, selected);
  assert.equal(reopened!.accountConfig, authorization!.accountConfig);
  assert.equal(await readFile(f.config, 'utf8'), restricted,
    'Reopening the same inventory preserves actual operator restrictions');
  assert.equal(await createLocalResultAuthorization({moon, authorization: reopened,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope})(facts), false);
});

test('ordinary Local invalid Account subject preserves intent without publishing a partial configuration', async t => {
  const f = await fixture(t);
  const selected: Subjects = {controlConnection: 'local-host', modelTasks: [],
    configuredConnections: ['']};
  await assert.rejects(f.start(undefined, selected), {code: 'MoonBitHostFailure'});
  assert.ok((await readFile(f.intent)).length > 0);
  await assert.rejects(stat(f.config), {code: 'ENOENT'});
  await assert.rejects(stat(join(f.root, 'account', 'bootstrap.json')), {code: 'ENOENT'});
  await f.close();
});

test('ordinary Local preserves current Deny on the same Host and after reopening', async t => {
  const f = await fixture(t);
  const authorization = await f.start();
  const authorize = createLocalResultAuthorization({moon, authorization,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope});
  assert.equal(await authorize(facts), true);
  const config = JSON.parse(await readFile(f.config, 'utf8')) as AccountDocument;
  for (const entry of config.entries) if (entry.operation.any_of.includes('read')) entry.outcome = 'deny';
  const restricted = JSON.stringify(config);
  await writeFile(f.config, restricted);
  assert.equal(await authorize(facts), false);
  await f.close();
  const reopened = await f.start();
  assert.equal(await createLocalResultAuthorization({moon, authorization: reopened,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope})(facts), false);
  assert.equal(await readFile(f.config, 'utf8'), restricted);
});

test('ordinary Local retains its installation originals separately from current Account restrictions', async t => {
  const f = await fixture(t);
  const initial = await f.start();
  const original = f.journalOriginals();
  assert.equal(f.journalOriginals(), original);
  assert.equal(original.accountOriginal, await readFile(f.config, 'utf8'));
  assert.equal(original.settingsOriginal, await readFile(join(f.root, 'account', 'bootstrap.json'), 'utf8'));
  const selected = JSON.parse(moon.executionAuthorizationAccountJson(original.account));
  const config = JSON.parse(original.accountOriginal) as AccountDocument;
  for (const entry of config.entries) if (entry.operation.any_of.includes('read')) entry.outcome = 'deny';
  const restricted = JSON.stringify(config);
  await writeFile(f.config, restricted);
  assert.equal(await createLocalResultAuthorization({moon, authorization: initial,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope})(facts), false);
  await f.close();

  const reopened = await f.start();
  const cold = f.journalOriginals();
  assert.equal(cold.accountOriginal, original.accountOriginal);
  assert.equal(cold.settingsOriginal, original.settingsOriginal);
  assert.deepEqual(JSON.parse(moon.executionAuthorizationAccountJson(cold.account)), selected);
  assert.equal(await createLocalResultAuthorization({moon, authorization: reopened,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope})(facts), false);
  assert.equal(await readFile(f.config, 'utf8'), restricted);
});

test('diagnostic-only authorization preserves standard bootstrap and current Deny', async t => {
  const f = await fixture(t);
  let observations = 0;
  const observe = () => { observations++; };
  const authorization = await f.start({observe});
  assert.equal(authorization!.observe, observe);
  assert.equal(authorization!.accountConfig, f.config);
  assert.equal(JSON.parse(await readFile(f.config, 'utf8')).bootstrap.profile_id,
    'actql-local-standard');
  const authorize = createLocalResultAuthorization({moon, authorization,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope});
  assert.equal(await authorize(facts), true);
  const restricted = JSON.parse(await readFile(f.config, 'utf8')) as AccountDocument;
  for (const entry of restricted.entries) {
    if (entry.operation.any_of.includes('read')) entry.outcome = 'deny';
  }
  await writeFile(f.config, JSON.stringify(restricted));
  assert.equal(await authorize(facts), false,
    'Diagnostic delivery cannot preserve an earlier Allow after Account changes');
  assert.equal(observations, 0, 'Account checks do not fabricate diagnostic delivery');
  await f.close();
  const reopened = await f.start({observe});
  assert.equal(reopened!.observe, observe);
  assert.deepEqual(JSON.parse(await readFile(f.config, 'utf8')), restricted,
    'Reopening with diagnostics must not regrant the standard Account');
  assert.equal(await createLocalResultAuthorization({moon, authorization: reopened,
    principalId: 'person', namespaceId: 'local', authorityScopeCid: scope})(facts), false);
});

test('ordinary Local missing adopted configuration or intent refuses without recreation', async t => {
  for (const field of ['config', 'intent'] as const) {
    const f = await fixture(t);
    await f.start(); await f.close();
    await rename(f[field], f[field] + '.test-owned-original');
    await assert.rejects(f.start(), {code: 'LocalAccountAdoptedStateMissing'});
    await assert.rejects(stat(f[field]), {code: 'ENOENT'});
    assert.ok((await stat(f[field] + '.test-owned-original')).size > 0);
    await f.close();
  }
});

test('ordinary Local cannot infer first initialization from an old marker alone', async t => {
  const f = await fixture(t);
  await admitHostRootFormat(f.root);
  await assert.rejects(f.start(), {code: 'LocalAccountFirstInitializationUnavailable'});
  await assert.rejects(stat(f.intent), {code: 'ENOENT'});
});

test('ordinary Local explicit Account selection replaces bootstrap without materialization', async t => {
  const f = await fixture(t);
  assert.equal(await f.start({accountConfiguration: '{invalid explicit Account'}), undefined);
  await assert.rejects(stat(f.intent), {code: 'ENOENT'});
  await assert.rejects(stat(f.config), {code: 'ENOENT'});
  assert.deepEqual(JSON.parse(await readFile(f.marker) as unknown as string), {
    version: 'actql-local-host-root/0.1', isolation: 'execution-namespace'});
});

test('ordinary Local retains a same pending intent across unrelated initialization failure', async t => {
  const f = await fixture(t);
  await f.initialize();
  const intent = await readFile(f.intent);
  const record = JSON.parse(intent.toString('utf8'));
  assert.equal(record.version, 'actql-local-account-initialization/0.1');
  assert.equal(record.principal, 'person');
  assert.deepEqual(Object.keys(record).sort(), ['account_id', 'principal', 'record_id', 'version']);
  await assert.rejects(readFile(f.config), {code: 'ENOENT'});
  await f.close();
  await f.start();
  assert.deepEqual(await readFile(f.intent), intent);
});

test('ordinary Local confirms the same adoption after an uncertain directory commit', async t => {
  const f = await fixture(t);
  const original = fs.promises.open;
  const originalRename = fs.promises.rename;
  let injected = false, adoptionRenamed = false;
  fs.promises.rename = async function(from, to) {
    const result = await Reflect.apply(originalRename, this, [from, to]);
    if (to === f.marker) adoptionRenamed = true;
    return result;
  };
  fs.promises.open = async function(path, flags, ...args) {
    const handle: Awaited<ReturnType<typeof open>> = await Reflect.apply(original, this, [path, flags, ...args]);
    if (adoptionRenamed && path === f.root && flags === 0 && !injected) {
      handle.sync = async function() {
        injected = true;
        throw Object.assign(new Error('uncertain adoption directory commit'), {code: 'EIO'});
      };
    }
    return handle;
  };
  syncBuiltinESMExports();
  try {await assert.rejects(f.start(), {code: 'EIO'});}
  finally {fs.promises.open = original; fs.promises.rename = originalRename; syncBuiltinESMExports();}
  assert.equal(injected, true);
  const config = await readFile(f.config), marker = await readFile(f.marker);
  await f.close();
  await f.start();
  assert.deepEqual(await readFile(f.config), config);
  assert.deepEqual(await readFile(f.marker), marker);
});

test('ordinary Local partial materialization never restores a missing configuration', async t => {
  const f = await fixture(t);
  const original = fs.promises.rename;
  fs.promises.rename = async function(from, to) {
    if (to === f.marker) throw Object.assign(new Error('interrupted initial adoption'), {code: 'EIO'});
    return Reflect.apply(original, this, [from, to]);
  };
  syncBuiltinESMExports();
  try {await assert.rejects(f.start(), {code: 'EIO'});}
  finally {fs.promises.rename = original; syncBuiltinESMExports();}
  await f.close();
  await rename(f.config, f.config + '.test-owned-original');
  await assert.rejects(f.start(), {code: 'LocalAccountAdoptedStateMissing'});
  await assert.rejects(stat(f.config), {code: 'ENOENT'});
});
