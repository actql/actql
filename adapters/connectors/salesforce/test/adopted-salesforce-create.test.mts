import assert from 'node:assert/strict';
import test from 'node:test';
import {commitSalesforceUpdateApprovalBeforeRestart, holdAdoptedSalesforceUpdate,
  resource} from './adopted-salesforce-update.fixture.mjs';

const ids = ['a00000000000001', 'a00000000000002'];
const values = ids.map(id => ({id}));
const createPath = `/services/data/v62.0/sobjects/${resource}/`;

function createProgram(mapping: string) {
  return JSON.stringify({version: 'actql/0.1', id: 'client-values',
    stages: [{id: 'source', inputs: {},
      steps: [{values: {schema: {id: {type: 'string', nullable: false}}, rows: values}, as: 'selected'}],
      results: {rows: {from: 'selected', fields: ['id']}},
      effects: {save_0: {create: {target: `connector://crm-main/${resource}`, mapping,
        from: {result: 'rows'}}}}}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}});
}

for (const lostReply of [false, true]) {
  const label = lostReply ? 'keeps a lost POST reply unresolved' : 'publishes the approved rows';
  test(`adopted Salesforce CREATE ${label} after cold approval recovery`, async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-create-${lostReply}`, {
      create: true, valuesIds: ids, valuesProgram: createProgram, loseWriteReplyOnce: lostReply,
      initialTransport: 'local',
    });
    const {held, run, org, open, writes} = fixture;
    const signed = await commitSalesforceUpdateApprovalBeforeRestart(fixture);
    assert.deepEqual(writes(), []);

    const renewed = await open('local');
    const restored = await renewed.client.attach(run.ref);
    assert.deepEqual(restored.ref, run.ref);
    const state = await restored.reconcile({signal: AbortSignal.timeout(12_000)});
    assert.equal(state.run_id, held.run_id);
    assert.equal(state.status, lostReply ? 'needs_reconciliation' : 'succeeded', JSON.stringify(state));
    if (lostReply) {
      assert.equal(state.result_available, false);
      await assert.rejects(restored.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    } else {
      assert.deepEqual(await restored.result('answer').all(), values);
    }
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      (lostReply ? ids.slice(0, 1) : ids).map(id =>
        ['POST', createPath, JSON.stringify({External_Key__c: id, Name: id})]));
    assert.equal(org.seen.filter(({method, path}) => method === 'GET' &&
      path?.startsWith(createPath) && path !== createPath + 'describe').length, 0);
    const observed = await restored.status();
    assert.equal(observed.result_available, !lostReply);
    await renewed.close();

    const traffic = org.seen.length;
    const cold = await open('https');
    const saved = await cold.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    const coldState = await saved.status();
    assert.equal(coldState.run_id, observed.run_id);
    assert.equal(coldState.status, observed.status);
    assert.equal(coldState.revision, observed.revision);
    assert.deepEqual(coldState.control, observed.control);
    assert.equal(coldState.result_available, observed.result_available);
    if (!lostReply) assert.deepEqual(await saved.result('answer').all(), values);
    assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status),
      ['duplicate']);
    await cold.close();
    assert.equal(org.seen.length, traffic);
  });
}
