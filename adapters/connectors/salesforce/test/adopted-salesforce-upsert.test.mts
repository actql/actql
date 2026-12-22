import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {once} from 'node:events';
import test from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import type {RunReference} from '@actql/node';
import type {SignedCheckpointAnswer, SubmissionReference} from '@actql/sdk';
import {commitSalesforceUpdateApprovalBeforeRestart, holdAdoptedSalesforceUpdate,
  openUpdateClient, resource, type Transport, type UpdateHost} from './adopted-salesforce-update.fixture.mjs';

const recordPath = `/services/data/v62.0/sobjects/${resource}/External_Key__c/`;
const stateName = 'old value';
const changedName = 'new value';
const providerRecord = (id: string, index: number) => ({
  Id: 'a0000000000000' + (index + 1), External_Key__c: id, Name: stateName,
});

function upsertProgram(ids: readonly string[], valueField: 'id' | 'name' = 'name') {
  const text = {type: 'string', nullable: false};
  const schema = valueField === 'id' ? {id: text} : {id: text, name: text};
  const rows = ids.map(id => valueField === 'id' ? {id} : {id, name: changedName});
  return (mapping: string) => JSON.stringify({version: 'actql/0.1', id: 'client-values',
    stages: [{id: 'source', inputs: {},
      steps: [{values: {rows, schema}, as: 'selected'}],
      results: {rows: {from: 'selected', fields: Object.keys(schema)}},
      effects: {save: {upsert: {target: `connector://crm-main/${resource}`, mapping,
        from: {result: 'rows'}, key: 'id', set: {Name: {field: valueField}}}}}}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}});
}

type ColdRead = Readonly<{host: UpdateHost; transport: Transport; ref: RunReference; runId: string;
  revision: number; rows?: readonly unknown[];
  approval?: {submission: SubmissionReference; answers: readonly SignedCheckpointAnswer[]}}>;

async function checkCold({host, transport, ref, runId, revision, rows, approval}: ColdRead) {
  setDefaultCACertificates([...getCACertificates('default'), host.ca]);
  const connection = await openUpdateClient(host, transport);
  try {
    const saved = await connection.client.attach(ref);
    assert.deepEqual(saved.ref, ref);
    const status = await saved.status();
    assert.equal(status.run_id, runId);
    assert.equal(status.revision, revision);
    assert.equal(status.status, rows === undefined ? 'needs_reconciliation' : 'succeeded');
    assert.equal(status.result_available, rows !== undefined);
    if (approval !== undefined) {
      const found = await connection.client.lookupSubmission(approval.submission);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, ref);
      assert.deepEqual(await saved.reconcile(), status);
      assert.deepEqual((await connection.client.resolveCheckpoints(approval.answers)).results.map(result => result.status),
        ['duplicate']);
    }
    if (rows === undefined) {
      await assert.rejects(saved.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    } else {
      assert.deepEqual(await saved.result('answer').all(), rows);
    }
  } finally {
    await connection.close();
  }
}

async function verifyCold(input: ColdRead) {
  const child = fork(fileURLToPath(import.meta.url), ['read-upsert']);
  const closed = once(child, 'close');
  try {
    child.send(input);
    assert.deepEqual(await closed, [0, null]);
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await closed;
  }
}

if (process.argv[2] === 'read-upsert') {
  const [input] = await once(process, 'message') as [ColdRead];
  await checkCold(input);
  process.disconnect?.();
} else {
  const escapedTargets = [['.', '.'], ['..', '..'], ['a.b', 'a.b'], ['%2E', '%252E'],
    ['a/b', 'a%2Fb'], ['100%', '100%25'], ['é', '%C3%A9'], ['a?b#c', 'a%3Fb%23c']] as const;
  const cases = [
    {name: 'reuses exact present and absent target keys', targets: escapedTargets,
      present: escapedTargets.slice(0, 4).map(([id]) => id), dispatchOrder: undefined},
    {name: 'dispatches guarded and absent targets in canonical order',
      targets: [['c-key', 'c-key'], ['b-key', 'b-key'], ['a-key', 'a-key']] as const,
      present: ['c-key', 'a-key'], dispatchOrder: ['a-key', 'b-key', 'c-key']},
  ];
  for (const transport of ['local', 'https'] as const) for (const {name, targets, present, dispatchOrder} of cases) {
    test(`adopted Salesforce UPSERT ${name} on ${transport}`, async t => {
      const ids = targets.map(([id]) => id);
      const fixture = await holdAdoptedSalesforceUpdate(t, `upsert-keys-${transport}`, {
        upsert: true, valuesProgram: upsertProgram(ids), initialTransport: transport,
        sourceProvider: {storedRecords: present.map(providerRecord)},
      });
      const {held, run, open, org, writes, hostInput} = fixture;
      const reads = () => org.seen.filter(({method, path}) => method === 'GET' && path?.startsWith(recordPath))
        .map(({path}) => path).sort();
      const paths = targets.map(([, encoded]) => recordPath + encoded).sort();
      assert.deepEqual(reads(), paths);
      const signed = await commitSalesforceUpdateApprovalBeforeRestart(fixture);
      assert.deepEqual(writes(), []);
      const owner = await open(transport);
      const attached = await owner.client.attach(run.ref);
      assert.deepEqual(attached.ref, run.ref);
      const settled = await attached.reconcile({signal: AbortSignal.timeout(12_000)});
      assert.equal(settled.status, 'succeeded', JSON.stringify(settled));
      assert.equal(settled.run_id, held.run_id);
      const rows = await attached.result('answer').all();
      assert.deepEqual(rows, ids.map(id => ({id, name: changedName})));
      assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]).sort(),
        paths.map(path => ['PATCH', path, JSON.stringify({Name: changedName})]).sort());
      if (dispatchOrder !== undefined) {
        assert.deepEqual(writes().map(({path}) => path), dispatchOrder.map(id => recordPath + id));
      }
      assert.deepEqual(reads(), [...paths, ...paths].sort());
      assert.deepEqual(org.records()?.map(record => [record.External_Key__c, record.Name]).sort(),
        ids.map(id => [id, changedName]).sort());
      assert.deepEqual((await owner.client.resolveCheckpoints(signed)).results.map(result => result.status),
        ['duplicate']);
      const observed = await attached.status();
      assert.equal(observed.status, settled.status);
      await owner.close();
      const providerTraffic = org.seen.length;
      await verifyCold({host: hostInput, transport: transport === 'local' ? 'https' : 'local',
        ref: run.ref, runId: held.run_id, revision: observed.revision, rows});
      assert.equal(org.seen.length, providerTraffic);
    });
  }

  for (const [change, present] of [
    ['present to absent', true], ['absent to present', false], ['present to a changed version', true],
  ] as const) {
    test(`adopted Salesforce UPSERT refuses a change from ${change} before dispatch`, async t => {
      const target = 'reviewed-key';
      const record = providerRecord(present ? target : 'unrelated-key', 0);
      const fixture = await holdAdoptedSalesforceUpdate(t, `upsert-${change.replaceAll(' ', '-')}`, {
        upsert: true, valuesProgram: upsertProgram([target]), sourceProvider: {storedRecords: [record]},
      });
      const {held, run, open, org, writes} = fixture;
      await commitSalesforceUpdateApprovalBeforeRestart(fixture);
      if (change === 'present to absent') org.deleteRecord(record.Id);
      else if (change === 'absent to present') org.setRecord(record.Id, {External_Key__c: target});
      else org.setRecord(record.Id, {Name: 'changed since review'});
      const connection = await open('local');
      const attached = await connection.client.attach(run.ref);
      assert.deepEqual(attached.ref, run.ref);
      const status = await attached.reconcile({signal: AbortSignal.timeout(12_000)});
      assert.equal(status.status, 'failed', JSON.stringify(status));
      assert.equal(status.run_id, held.run_id);
      assert.equal(status.result_available, false);
      await assert.rejects(attached.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.deepEqual(org.seen.filter(({method, path}) => method === 'GET' && path === recordPath + target)
        .map(({path}) => path), [recordPath + target, recordPath + target]);
      assert.deepEqual(writes(), []);
      await connection.close();
    });
  }

  test('adopted Salesforce UPSERT leaves a 300 unknown and never resends it', async t => {
    const ids = ['a00000000000001', 'a00000000000002'];
    const fixture = await holdAdoptedSalesforceUpdate(t, 'upsert-300', {
      upsert: true, valuesProgram: upsertProgram(ids, 'id'), initialTransport: 'https', sourceProvider: {
        storedRecords: ids.map(providerRecord),
        writeReplies: {1: {status: 300, body: [
          '/services/data/v62.0/sobjects/Test_Record__c/a01',
          '/services/data/v62.0/sobjects/Test_Record__c/a02']}},
      },
    });
    const {held, run, open, org, writes, hostInput, submissionRef} = fixture;
    const signed = await commitSalesforceUpdateApprovalBeforeRestart(fixture);
    assert.deepEqual(writes(), []);
    const owner = await open('https');
    const attached = await owner.client.attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    const status = await attached.reconcile({signal: AbortSignal.timeout(12_000)});
    assert.equal(status.status, 'needs_reconciliation', JSON.stringify(status));
    assert.equal(status.run_id, held.run_id);
    assert.equal(status.terminal_error, undefined);
    assert.equal(status.result_available, false);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      [['PATCH', recordPath + ids[0], JSON.stringify({Name: ids[0]})]]);
    await assert.rejects(attached.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    assert.deepEqual(org.records()?.map(record => record.Name), ids.map(() => stateName));
    await owner.close();
    const providerTraffic = org.seen.length;
    await verifyCold({host: hostInput, transport: 'local', ref: run.ref,
      runId: held.run_id, revision: status.revision, approval: {submission: submissionRef, answers: signed}});
    assert.equal(org.seen.length, providerTraffic);
  });
}
