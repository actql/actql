// Recovery through the normal installed Row Effect, independent of the
// separate JSON literal identity corpus exercised by installed-row-json tests.
import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {generateKeyPairSync, sign} from 'node:crypto';
import {once} from 'node:events';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';
import type {PartialApplyInput} from './installed-salesforce-partial-apply.child.mjs';
import {openSalesforceValuesHost} from './installed-salesforce-effect.fixture.mjs';
import {accountConfiguration, effectProgram, installedSalesforceValues, recordEntry}
  from './installed-salesforce-provider.fixture.mjs';

type Installation = Awaited<ReturnType<typeof installedSalesforceValues>>;
type Host = Awaited<ReturnType<typeof openSalesforceValuesHost>>;
type Run = Awaited<ReturnType<Host['start']>>;

const writesOf = (org: Installation['org']) => org.seen.filter(item => item.method === 'PATCH' ||
  item.method === 'POST');
const ids = ['a00000000000001', 'a00000000000002'];
const update = {resource: 'Test_Record__c', kind: 'update', fields: ['Name']};

function updateProgram(mappings: Host['installed']['mappings'], rows = ids.map(id => ({id}))) {
  return effectProgram(Object.fromEntries(mappings.map((mapping, index) =>
    [index === 0 ? 'save' : `save_${index}`, {update: {
      target: mapping.target, mapping: mapping.mappingRef,
      from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}])),
  rows);
}

function savedRowReceipts(installation: Installation) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(installation.root, 'host', stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    return new Map(database.prepare('SELECT record_key, body FROM actql_records WHERE namespace = ?')
      .all('client_effect_row_receipt').map(({record_key, body}) =>
        [record_key as string, Buffer.from(body as Uint8Array)]));
  } finally { database.close(); }
}

function savedEffectCapture(installation: Installation) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(installation.root, 'host', stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    return database.prepare(`SELECT namespace, record_key, body FROM actql_records
      WHERE namespace IN ('effect_capture_custody', 'effect_source_custody')
      ORDER BY namespace, record_key`).all().map(({namespace, record_key, body}) =>
      ({namespace, key: record_key, body: Buffer.from(body as Uint8Array)}));
  } finally { database.close(); }
}

type ColdHostOptions = Pick<PartialApplyInput, 'https' | 'checkpointTtlMs'>;

async function stopAfterAppliedRow(t: TestContext, leaseMs: number, options: ColdHostOptions = {}) {
  const orgId = '00D000000000001EAA';
  const installation = await installedSalesforceValues(t, {writes: [update],
    entries: [recordEntry(orgId, 'effect', 'delegate'), recordEntry(orgId, 'read')],
    org: {statefulRecords: true}});
  const loaded = await installation.load();
  const document = updateProgram(loaded.mappings);
  const keys = {host: generateKeyPairSync('ed25519'), reviewer: generateKeyPairSync('ed25519')};
  const pem = (pair: typeof keys.host) => pair.privateKey.export({type: 'pkcs8', format: 'pem'}).toString();
  const {root, profile, ledgerRoot, options: {principalId, runtimeBundleCid, baseEnvironmentWire}} = installation;
  const input: PartialApplyInput = {document, keys: {host: pem(keys.host), reviewer: pem(keys.reviewer)},
    installation: {root, profile, ledgerRoot, options: {principalId, runtimeBundleCid, baseEnvironmentWire}},
    leaseMs, ...options};
  const child = fork(fileURLToPath(new URL('./installed-salesforce-partial-apply.child.mjs', import.meta.url)), [],
    {execArgv: process.execArgv});
  const exited = once(child, 'exit');
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await exited;
  });
  const message = once(child, 'message');
  child.send(input);
  const [{ref, checkpointExpiresAt}] = await Promise.race([message, exited.then(([code, signal]) => {
    throw new Error(`Salesforce partial apply worker stopped before returning a reference (${code ?? signal})`);
  })]) as [{ref: Run['ref']; checkpointExpiresAt: string}];
  assert.deepEqual(await exited, [77, null]);
  assert.deepEqual(writesOf(installation.org).map(item => [item.path!.split('/').at(-1), item.body]),
    [[ids[0], JSON.stringify({Name: ids[0]})]]);
  assert.deepEqual(installation.org.records()!.map(record => record.Name), [ids[0], 'record-2', 'record-3']);
  return {installation, keys, ref, checkpointExpiresAt};
}

async function resumesPartialApply(t: TestContext, reopenBeforeExpiry: boolean, options: ColdHostOptions = {}) {
  const leaseMs = reopenBeforeExpiry ? 5_000 : 2_000;
  const {installation, keys, ref, checkpointExpiresAt} = await stopAfterAppliedRow(t, leaseMs, options);
  const receiptBeforeReopen = savedRowReceipts(installation);
  assert.equal(receiptBeforeReopen.size, 1);
  if (!reopenBeforeExpiry) {
    const approvalRemaining = options.checkpointTtlMs === undefined ? 0 : Date.parse(checkpointExpiresAt) - Date.now();
    await delay(Math.max(leaseMs, approvalRemaining) + 100);
  }
  if (options.checkpointTtlMs !== undefined) assert.ok(Date.now() > Date.parse(checkpointExpiresAt));
  const second = await openSalesforceValuesHost(installation, keys, {leaseMs, ...options});
  const resumed = await second.client.attach(ref);
  assert.deepEqual(resumed.ref, ref);
  if (reopenBeforeExpiry) {
    assert.equal((await resumed.status()).status, 'resuming');
    assert.equal(writesOf(installation.org).length, 1);
  }
  assert.equal((await resumed.wait({signal: AbortSignal.timeout(10_000)})).status, 'succeeded');
  assert.deepEqual(await resumed.result('answer').all(), ids.map(id => ({id})));
  assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').at(-1)), ids);
  assert.deepEqual(installation.org.records()!.map(record => record.Name), [...ids, 'record-3']);
  await second.close();
  const receipts = savedRowReceipts(installation);
  assert.equal(receipts.size, 2);
  for (const [key, original] of receiptBeforeReopen) assert.deepEqual(receipts.get(key), original);
}

test('a restart after a partial apply sends only the unsent rows', {timeout: 25_000},
  t => resumesPartialApply(t, false));
test('a restart before the approved Effect lease ends resumes the unsent row at expiry', {timeout: 25_000},
  t => resumesPartialApply(t, true));
test('HTTPS restart after a partial apply sends only the unsent Salesforce row', {timeout: 25_000},
  t => resumesPartialApply(t, false, {https: true}));
test('HTTPS restart after the approval deadline sends only the unsent Salesforce row', {timeout: 25_000},
  t => resumesPartialApply(t, false, {https: true, checkpointTtlMs: 3_000}));


test('revoking commit after a partial apply returns a typed refusal without another send',
  {timeout: 25_000}, async t => {
    const leaseMs = 2_000;
    const {installation, keys, ref} = await stopAfterAppliedRow(t, leaseMs);
    const originalReceipts = savedRowReceipts(installation);
    assert.equal(originalReceipts.size, 1);
    const {entries} = JSON.parse(installation.profile.accountConfigurationWire) as
      {entries: Parameters<typeof accountConfiguration>[0]};
    const denied = recordEntry(installation.org.orgId, 'effect', 'deny');
    const accountConfigurationWire = accountConfiguration(entries.map(entry =>
      entry.entry_id === denied.entry_id ? denied : entry));
    await delay(leaseMs + 100);
    const second = await openSalesforceValuesHost({...installation,
      profile: {...installation.profile, accountConfigurationWire},
      load: () => installation.load({accountConfigurationWire}),
    }, keys, {leaseMs});
    const resumed = await second.client.attach(ref);
    assert.deepEqual(resumed.ref, ref);
    const state = await resumed.wait({signal: AbortSignal.timeout(10_000)});
    assert.equal(state.status, 'failed');
    assert.equal(state.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').at(-1)), [ids[0]]);
    assert.deepEqual(installation.org.records()!.map(record => record.Name), [ids[0], 'record-2', 'record-3']);
    await second.close();
    assert.deepEqual(savedRowReceipts(installation), originalReceipts);
  });

for (const https of [false, true]) {
  const title = https ? 'HTTPS refuses a changed unsent row after a partial apply'
    : 'after a partial apply, an unsent row changed outside is refused before sending';
  test(title, {timeout: 25_000}, async t => {
    const leaseMs = 2_000;
    const {installation, keys, ref} = await stopAfterAppliedRow(t, leaseMs, {https});
    installation.org.setRecord(ids[1]!, {Name: 'changed-outside'});
    const beforeReopen = installation.org.seen.length;
    await delay(leaseMs + 100);
    const second = await openSalesforceValuesHost(installation, keys, {leaseMs, https});
    const resumed = await second.client.attach(ref);
    assert.deepEqual(resumed.ref, ref);
    const state = await resumed.wait({signal: AbortSignal.timeout(10_000)});
    assert.equal(state.status, 'failed');
    assert.equal(state.result_available, false);
    assert.ok(installation.org.seen.slice(beforeReopen).some(item =>
      item.method === 'GET' && item.path?.endsWith(`/${ids[1]}`)));
    assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').at(-1)), [ids[0]]);
    assert.deepEqual(installation.org.records()!.map(record => record.Name), [ids[0], 'changed-outside', 'record-3']);
    await second.close();
  });
}

test('an unknown row is never resent after a restart', async t => {
  // The org applies the first write and its reply is lost: the row is
  // unknown and, under halt, nothing more is sent.
  const installation = await installedSalesforceValues(t, {writes: [update],
    org: {statefulRecords: true, loseReplyAfterApply: [1]}});
  const first = await openSalesforceValuesHost(installation);
  const started = await first.start(updateProgram(first.installed.mappings), 'partial-unknown');
  await started.wait({signal: AbortSignal.timeout(12_000)}).catch((error: unknown) => {
    // The connection can report an error from the interrupted dispatch.
    // The saved Run must expose the unresolved outcome once reopened.
    assert.ok(error instanceof Error && 'code' in error);
    assert.equal(error.code, 'ClientHostFailure');
  });
  assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').at(-1)), [ids[0]]);
  await first.close();

  const second = await openSalesforceValuesHost(installation, first.keys);
  const resumed = await second.client.attach(started.ref);
  assert.deepEqual(resumed.ref, started.ref);
  assert.equal((await resumed.status()).status, 'needs_reconciliation');
  assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').at(-1)), [ids[0]]);
  assert.deepEqual(installation.org.records()!.map(record => record.Name), [ids[0], 'record-2', 'record-3']);
  await second.close();
});

test('an approved HTTPS Effect with a lost reply sends no further rows after reopening', async t => {
  const orgId = '00D000000000001EAA';
  const otherResource = 'Other_Record__c';
  const installation = await installedSalesforceValues(t, {writes: [update, {...update, resource: otherResource}],
    entries: [update.resource, otherResource].flatMap(resource =>
      [recordEntry(orgId, 'effect', 'delegate', resource), recordEntry(orgId, 'read', 'allow', resource)]),
    org: {statefulRecords: true, writableObjects: [otherResource], loseReplyAfterApply: [1]}});
  const first = await openSalesforceValuesHost(installation, undefined, {https: true});
  const original = await first.start(updateProgram(first.installed.mappings), 'approved-lost-reply');
  const waiting = await original.wait({signal: AbortSignal.timeout(10_000)});
  assert.equal(waiting.status, 'waiting_checkpoint');
  assert.deepEqual(writesOf(installation.org), []);
  const [checkpoint] = (await first.client.checkpoints()).items;
  assert.ok(checkpoint);
  assert.equal(checkpoint.kind, 'effect_set');
  const answer = await first.client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {
    signer: {keyId: 'reviewer', reviewerId: 'reviewer', authorityScopeCid: original.ref.authorityScopeCid,
      sign: bytes => sign(null, bytes, first.keys.reviewer.privateKey)},
  });
  assert.equal(answer.results[0]?.status, 'committed');
  const settled = await original.wait({since: waiting.revision, signal: AbortSignal.timeout(10_000)});
  assert.equal(settled.status, 'needs_reconciliation');
  assert.equal(settled.result_available, false);
  await first.close();
  const capture = savedEffectCapture(installation);
  assert.deepEqual(new Set(capture.map(record => record.namespace)),
    new Set(['effect_capture_custody', 'effect_source_custody']));
  assert.equal(savedRowReceipts(installation).size, 0);

  const second = await openSalesforceValuesHost(installation, first.keys, {https: true});
  const restored = await second.client.attach(original.ref);
  assert.deepEqual(restored.ref, original.ref);
  const state = await restored.status();
  assert.equal(state.status, 'needs_reconciliation');
  assert.equal(state.result_available, false);
  await second.close();
  assert.deepEqual(savedEffectCapture(installation), capture);
  assert.equal(savedRowReceipts(installation).size, 0);
  assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').slice(-2)), [[update.resource, ids[0]]]);
  assert.deepEqual(installation.org.records()!.map(record => record.Name), [ids[0], 'record-2', 'record-3']);
});

test('an HTTPS 202 stays unresolved without a second Salesforce write after reopening', async t => {
  const response = {id: 'pending-operation'};
  const installation = await installedSalesforceValues(t, {writes: [update],
    org: {statefulRecords: true, writeReplies: {1: {status: 202, body: response}}}});
  const first = await openSalesforceValuesHost(installation, undefined, {https: true});
  const original = await first.start(updateProgram(first.installed.mappings), 'partial-http-accepted');
  assert.equal((await original.wait({signal: AbortSignal.timeout(10_000)})).status, 'needs_reconciliation');
  await first.close();

  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const savedResponse = () => {
    const database = new DatabaseSync(join(installation.root, 'host', stateDirectory, journalDatabaseFile),
      {readOnly: true});
    try {
      const responses = database.prepare('SELECT body FROM actql_records WHERE namespace = ?');
      const [meta, ...otherMeta] = responses.all('client_effect_response_meta');
      const [body, ...otherBodies] = responses.all('client_effect_response_bytes');
      assert.ok(meta && body);
      assert.equal(otherMeta.length + otherBodies.length, 0);
      return {meta: Buffer.from(meta.body as Uint8Array), body: Buffer.from(body.body as Uint8Array)};
    } finally { database.close(); }
  };
  const before = savedResponse();
  assert.equal(before.meta.toString('utf8').split('\n')[1], '202');
  assert.deepEqual(JSON.parse(before.body.toString('utf8')), response);
  assert.equal(savedRowReceipts(installation).size, 0);
  assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').at(-1)), [ids[0]]);

  const second = await openSalesforceValuesHost(installation, first.keys, {https: true});
  const resumed = await second.client.attach(original.ref);
  assert.deepEqual(resumed.ref, original.ref);
  assert.equal((await resumed.status()).status, 'needs_reconciliation');
  assert.equal((await resumed.wait({signal: AbortSignal.timeout(10_000)})).status, 'needs_reconciliation');
  await second.close();
  assert.deepEqual(savedResponse(), before);
  assert.equal(savedRowReceipts(installation).size, 0);
  assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').at(-1)), [ids[0]]);
});
