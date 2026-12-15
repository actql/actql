import test, {type TestContext} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';

async function fixture(t: TestContext, options: {capacityBytes: number; maxObjectBytes: number; maxObjects: number}) {
  const directory = await mkdtemp(join(tmpdir(), 'store-budget-exact-'));
  const store = await openCombinedWorkspaceContent({directory,
    maxContractNodes: 4096, maxContractDepth: 64, ...options});
  t.after(async () => {
    assert.equal(await store.close(), true);
    await rm(directory, {recursive: true});
  });
  return store;
}

test('per-kind publication quote accepts exact and rejects one-byte-short Store capacity', async t => {
  const {completedPublicationCapacity} = await import('../host-common/publication-capacity.mjs');
  const c = (identity: string) => ({identity, wire: JSON.stringify({identity})});
  const plan = {runDefinition:c('run'),invocation:c('invocation'),
    results:Array.from({length:100},()=>({retention:c('retention'),evidenceContext:{inputRelationCids:[]}})),
    outputLimits:{maxWireBytes:68,maxSchemaBytes:128},contractLimits:{maxWireBytes:4096}};
  const quote = completedPublicationCapacity(plan,
    Array.from({length:100},(_,i)=>c('definition'+i)),c('request'),c('attempt'));
  const store = await fixture(t,{capacityBytes:quote.requiredBytes,
    maxObjectBytes:quote.maxObjectBytes,maxObjects:quote.objectCount});
  const before = store.status();
  assert.equal(store.publicationCapacitySupports(quote), true);
  assert.equal(store.publicationCapacitySupports({...quote,requiredBytes: quote.requiredBytes + 1}), false);
  assert.equal(store.publicationCapacitySupports({...quote, objectCount: quote.objectCount + 1}), false);
  assert.equal(store.publicationCapacitySupports({...quote, maxObjectBytes: quote.maxObjectBytes + 1}), false);
  assert.deepEqual(store.status(), before, 'preflight does not issue or consume reservation');
  const retainedCid = `sha256:${createHash('sha256').update('x').digest('hex')}`;
  await store.putSemantic('x', retainedCid);
  assert.equal(store.status().storedBytes, before.storedBytes + 1);
  assert.equal(store.publicationCapacitySupports(quote), false,
    'the retained byte must remain in the cumulative sum');
});
