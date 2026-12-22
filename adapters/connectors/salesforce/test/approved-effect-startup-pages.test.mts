import assert from 'node:assert/strict';
import test from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {effectProgram} from './installed-salesforce-provider.fixture.mjs';
import {readComputeEffectInstallation, signer, waitFor} from './read-compute-effect.fixture.mjs';

test('Host restart resumes every approved Effect across checkpoint pages',
  {timeout: 180_000}, async t => {
    // Leave enough approved Effects to reach a third page at Host start.
    const records = Array.from({length: 33}, (_, index) => ({
      Id: `a${String(index + 1).padStart(14, '0')}`,
      Name: `before-${index + 1}`,
      External_Key__c: `key-${index + 1}`,
    }));
    const setup = await readComputeEffectInstallation(t, {records});
    const answering = await setup.openHost({authorization: {resumeAfterAnswer: false}});
    const client = await answering.as('owner-token');
    const reviewer = await answering.as('reviewer-token');
    const runs = [];
    for (const {Id: id} of records) {
      const program = effectProgram({save: {update: {target: 'connector://crm-main/Test_Record__c',
        mapping: setup.mappingRef, from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}}, [{id}]);
      const run = await client.startSource(JSON.stringify(program), {format: 'json',
        submissionRef: client.newSubmission({nonce: `startup-${id}`})});
      const held = await waitFor(async () => {
        const state = await run.status();
        return ['waiting_checkpoint', 'failed', 'cancelled', 'succeeded', 'needs_reconciliation']
          .includes(state.status) ? state : undefined;
      });
      assert.equal(held.status, 'waiting_checkpoint', `${id}: ${JSON.stringify(held)}`);
      runs.push({id, ref: run.ref, runId: held.run_id});
    }

    const {items, next} = await reviewer.checkpoints({limit: records.length + 1});
    assert.equal(next, undefined);
    assert.deepEqual(items.map(checkpoint => {
      assert.equal(checkpoint.kind, 'effect_set');
      assert.equal(checkpoint.subject.kind, 'run_unit');
      return checkpoint.subject.runDefinitionCid;
    }).sort(), runs.map(run => run.ref.runDefinitionCid).sort());
    for (const checkpoint of items) {
      const {results} = await reviewer.resolveCheckpoints([{checkpoint, decision: 'approved'}],
        {signer: {...signer, authorityScopeCid: runs[0].ref.authorityScopeCid}});
      assert.deepEqual(results.map(({checkpointCid, status}) => ({checkpointCid, status})),
        [{checkpointCid: checkpoint.checkpointCid, status: 'committed'}]);
    }
    await answering.close();
    assert.equal(setup.writes().length, 0, 'approval alone must leave every write for the next Host');

    const restarted = await setup.openHost();
    // Observe provider writes before making any requests to the new Host.
    const signal = AbortSignal.timeout(60_000);
    try {
      while (setup.writes().length < records.length) await delay(25, undefined, {signal});
    } catch (cause) {
      throw new Error(`Host restart sent ${setup.writes().length} of ${records.length} writes`, {cause});
    }
    const targetOf = (write: ReturnType<typeof setup.writes>[number]) =>
      decodeURIComponent(write.path!.split('/').at(-1)!);
    assert.deepEqual(setup.writes().map(targetOf).sort(), records.map(({Id}) => Id));

    const owner = await restarted.as('owner-token');
    for (const {id, ref, runId} of runs) {
      const attached = await owner.attach(ref);
      const final = await attached.wait({signal, until: 'terminal'});
      assert.equal(final.run_id, runId, id);
      assert.equal(final.status, 'succeeded', `${id}: ${JSON.stringify(final)}`);
      assert.deepEqual(await attached.result('answer').all(), [{id}]);
    }
    await restarted.close();

    assert.deepEqual(setup.writes().map(write => ({
      id: targetOf(write), method: write.method, body: JSON.parse(write.body!),
    })).sort((a, b) => a.id.localeCompare(b.id)), records.map(({Id}) => ({
      id: Id, method: 'PATCH', body: {Name: Id},
    })));
  });
