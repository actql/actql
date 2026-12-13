import assert from 'node:assert/strict';
import test from 'node:test';
import {sourceReadRangeActualFixture} from './installed-source-read-range.actual.test.mjs';
import {prepareInstalledSourceCheckpointInventory} from './installed-source.mjs';
import {captureSourceAliasConstruction} from './source-alias-construction.mjs';
import {completeInstalledSourceInitialization, borrowInstalledSourceInitialization,
  installedSourceConfigurationReader} from './installed-host-services.mjs';
import {sourceAliasPublication, sourceAliasPublicationOriginal} from './source-alias-publication.mjs';
import {withCombinedEffectDecision} from './client-checkpoints.mjs';

// Exercise the installed Source inventory with the real account decisions
// used by combined Checkpoint construction. The Source still owns its exact
// completed original while the decision is borrowed.
async function checkpointFixture(t) {
  const f = await sourceReadRangeActualFixture(t, {viewCount: 129, originalAuthorization: true});
  const construct = captureSourceAliasConstruction(installedSourceConfigurationReader(f.services), f.moon);
  const inventory = prepareInstalledSourceCheckpointInventory(f.adapter, construct);
  const publication = sourceAliasPublication(f.moon, f.environmentOriginal.admitted);
  const original = sourceAliasPublicationOriginal(f.moon, f.environmentOriginal.admitted, publication);
  assert.ok(original);
  completeInstalledSourceInitialization(f.services, f.sourceInputOriginal,
    original.preparedEnvironment, f.environmentOriginal.wire, f.environmentOriginal);
  inventory.custody.holder = borrowInstalledSourceInitialization(f.services,
    f.sourceInputOriginal, original.preparedEnvironment);
  const options = {authorityScopeCid: `sha256:${'a'.repeat(64)}`, ownerPrincipal: 'operator',
    siteKey: 'fixture-site', realizationKey: 'installed-acquired',
    environmentCid: f.moon.clientProgramCheckingEnvironmentCid(f.environmentOriginal.admitted),
    sources: inventory.sources, sourceInventory: inventory,
    authorization: {accountConfiguration: f.authorization.accountConfiguration}};
  t.after(async () => {
    assert.equal(inventory.custody.retire(), true);
    await f.close();
  });
  return {...f, inventory, open(use, changes) {
    return withCombinedEffectDecision({...options, ...changes}, undefined, use);
  }};
}

test('completed Source inventory retains all 129 real Checkpoint bindings until its original is returned', async t => {
  const f = await checkpointFixture(t);
  const expected = [...f.inventory.accesses].map(({sourceRef}) => sourceRef);
  assert.equal(expected.length, 129);
  assert.deepEqual(f.inventory.sources.map(({sourceRef}) => sourceRef), expected);
  assert.deepEqual(f.inventory.bindings.map(({source_ref}) => source_ref), expected);
  const binding = await f.open(async ({binding, assertCurrent}) => {
    await assertCurrent();
    assert.ok(f.inventory.custody.holder);
    await f.adapter.close();
    assert.equal(f.retire(), false, 'the original Source body is still held by the Host');
    return binding;
  });
  assert.match(binding.authorizationContextCid, /^sha256:[0-9a-f]{64}$/u);
  const withoutLast = await f.open(({binding}) => binding,
    {sourceInventory: undefined, sources: f.inventory.sources.slice(0, -1)});
  assert.notEqual(withoutLast.authorizationContextCid, binding.authorizationContextCid);
  assert.equal(f.inventory.custody.retire(), true);
  assert.equal(f.inventory.custody.holder, undefined);
  assert.equal(f.retire(), true);
  assert.deepEqual(f.counts(), {reads: 0, grants: 0});
});

test('completed Source inventory refuses a foreign copied authority array before Checkpoint construction', async t => {
  const f = await checkpointFixture(t);
  await assert.rejects(f.open(() => assert.fail('unexpected Checkpoint admission'),
    {sources: [...f.inventory.sources]}), {code: 'InvalidRemoteHostSources'});
  assert.ok(f.inventory.custody.holder, 'the original initial owner still retains failed setup cleanup');
  assert.deepEqual(f.counts(), {reads: 0, grants: 0});
  assert.equal(f.inventory.custody.retire(), true);
  await f.close();
});

test('completed Source inventory quote refuses original-current loss before constructing authority slots', async t => {
  const f = await sourceReadRangeActualFixture(t, {viewCount: 129, originalAuthorization: true});
  const construct = captureSourceAliasConstruction(installedSourceConfigurationReader(f.services), f.moon);
  const fault = f.failCurrentBeforeNextConstruction();
  assert.throws(() => prepareInstalledSourceCheckpointInventory(f.adapter, construct),
    error => error.installedSourcePhase === 'ReserveInstalledSourceConstruction' &&
      /^[0-9]+$/u.test(error.installedSourceRetainedBytes) &&
      /^[0-9]+$/u.test(error.installedSourceExecutionBytes));
  assert.equal(fault.calls, 1);
  assert.deepEqual(f.counts(), {reads: 0, grants: 0});
  await f.close();
});

test('completed Source inventory refuses a copied Environment at the nominal completion join', async t => {
  const f = await sourceReadRangeActualFixture(t, {viewCount: 129, originalAuthorization: true});
  const publication = sourceAliasPublication(f.moon, f.environmentOriginal.admitted);
  const original = sourceAliasPublicationOriginal(f.moon, f.environmentOriginal.admitted, publication);
  assert.throws(() => completeInstalledSourceInitialization(f.services, f.sourceInputOriginal,
    original.preparedEnvironment, f.environmentOriginal.wire, {...f.environmentOriginal}),
  {code: 'ForeignInstalledEnvironmentOriginal'});
  assert.deepEqual(f.counts(), {reads: 0, grants: 0});
  await f.close();
});

test('completed Source inventory keeps its body until the Host returns the original', async t => {
  const f = await checkpointFixture(t);
  const original = f.inventory.custody.holder;
  await f.open(async ({assertCurrent}) => {
    await assertCurrent();
    assert.strictEqual(f.inventory.custody.holder, original);
    assert.equal(f.retire(), false, 'a live Source borrow cannot be acknowledged as closed');
  });
  assert.strictEqual(f.inventory.custody.holder, original,
    'quiescent Account gates alone cannot acknowledge the Source consumer');
  assert.equal(f.inventory.custody.retire(), true);
  assert.equal(f.inventory.custody.holder, undefined);
  await f.close();
});
