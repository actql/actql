import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {once} from 'node:events';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import type {RunReference} from '../../../../packages/sdk/index.mjs';
import type {LeaseFixtureInput} from './installed-salesforce-effect-lease.child.mjs';
import {openSalesforceValuesHost} from './installed-salesforce-effect.fixture.mjs';
import {accountConfiguration, effectProgram, installedSalesforceValues, recordEntry}
  from './installed-salesforce-provider.fixture.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';

function effectJournal(root: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = new DatabaseSync(join(root, 'host', stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const records = (namespace: string) => journal.prepare(
      'SELECT body FROM actql_records WHERE namespace = ? ORDER BY record_key').all(namespace)
      .map(row => Buffer.from(row.body as Uint8Array));
    const ledger = records('client_effect_ledger_entries').map(body => JSON.parse(body.toString('utf8')));
    const predecessors = new Set(ledger.map(entry => entry.prior_entry_cid));
    return {heads: ledger.filter(entry => !predecessors.has(entry.self_cid)).map(entry => entry.state).sort(),
      receipts: records('client_effect_row_receipt'), publicResults: records('public_index').length};
  } finally {
    journal.close();
  }
}

async function stopAfterFirstReceipt(t: TestContext, leaseMs: number, checkpointTtlMs: number) {
  const orgId = '00D000000000001EAA';
  const installed = await installedSalesforceValues(t, {org: {statefulRecords: true},
    entries: [recordEntry(orgId, 'effect', 'delegate'), recordEntry(orgId, 'read')],
    writes: [{resource: 'Test_Record__c', kind: 'update', fields: ['Name']}]});
  const {root, profile, ledgerRoot, options: {principalId, runtimeBundleCid, baseEnvironmentWire}} = installed;
  const {target, mappingRef} = (await installed.load()).mappings[0]!;
  const ids = ['a00000000000001', 'a00000000000002'];
  const document = effectProgram({save: {update: {target, mapping: mappingRef,
    from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}}, ids.map(id => ({id})));
  const keys = {host: generateKeyPairSync('ed25519'), reviewer: generateKeyPairSync('ed25519')};
  const pem = (pair: typeof keys.host) => pair.privateKey.export({type: 'pkcs8', format: 'pem'}).toString();
  const input: LeaseFixtureInput = {installation: {root, profile, ledgerRoot,
    options: {principalId, runtimeBundleCid, baseEnvironmentWire}}, document,
    keys: {host: pem(keys.host), reviewer: pem(keys.reviewer)}, leaseMs, checkpointTtlMs};
  const child = fork(new URL('./installed-salesforce-effect-lease.child.mjs', import.meta.url));
  const exited = once(child, 'exit');
  t.after(async () => {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await exited;
  });
  const message = once(child, 'message');
  child.send(input);
  const [ref] = await Promise.race([message, exited.then(([code, signal]) => {
    throw new Error(`Effect process stopped before returning the Run reference (${code ?? signal})`);
  })]) as [RunReference];
  assert.deepEqual(await exited, [77, null]);
  const writes = () => installed.org.seen.filter(request => request.method === 'PATCH')
    .map(request => request.path!.split('/').at(-1));
  assert.deepEqual(writes(), [ids[0]]);
  return {installed, keys, ref, writes};
}

test('HTTPS Effect lease lost during cold Stage preparation returns ResumeClaimStale',
  {timeout: 40_000}, async t => {
    const leaseMs = 30_000;
    const checkpointTtlMs = 60_000;
    const {installed, keys, ref, writes} = await stopAfterFirstReceipt(t, leaseMs, checkpointTtlMs);
    const {root} = installed;
    const originalWrites = writes();
    const originalReceipts = effectJournal(root).receipts;
    assert.equal(originalReceipts.length, 1);

    t.mock.timers.enable({apis: ['Date'], now: Date.now() + checkpointTtlMs + 1});
    let returnedStage: (() => boolean) | undefined;
    const events: unknown[] = [];
    const reopened = await openSalesforceValuesHost(installed, keys, {
      https: true, leaseMs, checkpointTtlMs, afterRecoveredPreparation(stage) {
        assert.equal(returnedStage, undefined);
        const owner = stage.cleanupOwner!;
        assert.equal(owner.cleanupPending(), true);
        returnedStage = () => owner.cleanupPending();
        t.mock.timers.tick(leaseMs + 1);
      }, observe(event, detail) {
        if (event === 'dispatch_failed') events.push((detail as {code?: string}).code);
      },
    });
    installed.onClose(reopened.close);
    const run = await reopened.client.attach(ref);
    assert.deepEqual(run.ref, ref);
    await assert.rejects(run.wait({signal: AbortSignal.timeout(10_000)}),
      {code: 'ResumeClaimStale', status: 409});
    assert.equal((await run.status()).result_available, false);
    assert.deepEqual(writes(), originalWrites);
    assert.deepEqual(effectJournal(root).receipts, originalReceipts);
    await reopened.close();
    assert.equal(returnedStage?.(), false);
    assert.ok(events.includes('ResumeClaimStale'));
  });

for (const boundary of ['read', 'commit'] as const) {
  test(`HTTPS Effect revalidation fails after the first row when ${boundary} is revoked`,
    {timeout: 30_000}, async t => {
      const leaseMs = 2_000;
      const checkpointTtlMs = 60_000;
      const {installed, keys, ref, writes} = await stopAfterFirstReceipt(t, leaseMs, checkpointTtlMs);
      const before = effectJournal(installed.root);
      assert.deepEqual(before.heads, ['applied', 'prepared']);
      assert.equal(before.receipts.length, 1);
      assert.equal(before.publicResults, 0);
      const originalWrites = writes();
      const providerRequests = installed.org.seen.length;
      const {entries} = JSON.parse(installed.profile.accountConfigurationWire) as
        {entries: Parameters<typeof accountConfiguration>[0]};
      const denied = recordEntry(installed.org.orgId, boundary === 'read' ? 'read' : 'effect', 'deny');
      const accountConfigurationWire = accountConfiguration(entries.map(entry =>
        entry.entry_id === denied.entry_id ? denied : entry));
      const revoked = {...installed,
        profile: {...installed.profile, accountConfigurationWire},
        load: () => installed.load({accountConfigurationWire})};
      t.mock.timers.enable({apis: ['Date'], now: Date.now() + leaseMs + 1});
      const open = async () => {
        const host = await openSalesforceValuesHost(revoked, keys, {https: true, leaseMs, checkpointTtlMs});
        installed.onClose(host.close);
        return host;
      };
      const host = await open();
      const run = await host.client.attach(ref);
      const state = await run.wait({signal: AbortSignal.timeout(10_000)});
      assert.deepEqual(run.ref, ref);
      assert.equal(state.status, 'failed');
      assert.equal(state.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
      assert.equal(state.result_available, false);
      await host.close();
      const reopened = await open();
      const saved = await (await reopened.client.attach(ref)).status();
      assert.deepEqual([saved.run_id, saved.status, saved.terminal_error],
        [state.run_id, state.status, state.terminal_error]);
      assert.equal(saved.control?.physical_stop, 'confirmed');
      await reopened.close();
      assert.deepEqual(effectJournal(installed.root), before);
      assert.deepEqual(writes(), originalWrites);
      assert.equal(installed.org.seen.length, providerRequests);
    });
}
