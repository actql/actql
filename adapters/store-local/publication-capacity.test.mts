import test, {type TestContext} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {checkNodePublicationCapacity} from '../host-common/runtime-result-delivery-control.mjs';
import {openPhysicalPublication} from './fixtures/physical-store.fixture.mjs';

async function fixture(t: TestContext, options: {capacityBytes: number; maxObjectBytes: number; maxObjects: number}) {
  const directory = await mkdtemp(join(tmpdir(), 'store-budget-exact-'));
  const {raw, close} = await openPhysicalPublication({directory, ...options});
  t.after(async () => {
    assert.equal(await close(), true);
    await rm(directory, {recursive: true});
  });
  const limit = {bytes: BigInt(options.capacityBytes), objects: BigInt(options.maxObjects),
    maxObjectBytes: options.maxObjectBytes};
  return {raw, fits: (needed: Parameters<typeof checkNodePublicationCapacity>[3]) =>
    checkNodePublicationCapacity(moon, raw.usage(), {bytes: 0n, objects: 0n}, needed, limit)};
}

test('per-kind publication quote accepts exact and rejects one-byte-short Store capacity', async t => {
  const {completedPublicationCapacity} = await import('../host-common/publication-capacity.mjs');
  const c = (identity: string) => ({identity, wire: JSON.stringify({identity})});
  const plan = {runDefinition:c('run'),invocation:c('invocation'),
    results:Array.from({length:100},()=>({retention:c('retention'),evidenceContext:{inputRelationCids:[]}})),
    outputLimits:{maxWireBytes:68,maxSchemaBytes:128},contractLimits:{maxWireBytes:4096}};
  const quote = completedPublicationCapacity(plan,
    Array.from({length:100},(_,i)=>c('definition'+i)),c('request'),c('attempt'));
  const {raw, fits} = await fixture(t,{capacityBytes:quote.requiredBytes,
    maxObjectBytes:quote.maxObjectBytes,maxObjects:quote.objectCount});
  const before = raw.usage();
  assert.equal(fits(quote), true);
  assert.equal(fits({...quote,requiredBytes: quote.requiredBytes + 1}), false);
  assert.equal(fits({...quote, objectCount: quote.objectCount + 1}), false);
  assert.equal(fits({...quote, maxObjectBytes: quote.maxObjectBytes + 1}), false);
  assert.deepEqual(raw.usage(), before, 'preflight does not issue or consume reservation');
  const retainedCid = `sha256:${createHash('sha256').update('x').digest('hex')}`;
  await raw.putSemantic('x', retainedCid);
  assert.equal(raw.usage().bytes, before.bytes + 1n);
  assert.equal(fits(quote), false);
  const remaining = {...quote, objectCount: quote.objectCount - 1};
  assert.equal(fits(remaining), false, 'the retained byte must remain in the cumulative sum');
  assert.equal(fits({...remaining, requiredBytes: quote.requiredBytes - 1}), true);
});
