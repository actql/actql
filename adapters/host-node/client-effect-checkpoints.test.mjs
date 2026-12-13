import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fsPromises, {mkdtemp, rm} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import test from 'node:test';
import './effect-authorization-options.test.mjs';
import './client-effect-target-checkpoints.test.mjs';
import './client-two-source-checkpoints.test.mjs';
import './effect-target-read-continuation.test.mjs';
import './acquired-effect-source-authorization.test.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {canonicalJson} from './local-account-config.mjs';
import {openContinuationEvidence} from './fixtures/retired-continuation-evidence.fixture.mjs';
import {createPrivateEvidenceKey, loadPrivateEvidenceKey} from './fixtures/raw-private-evidence-key.fixture.mjs';
import {INSTALLED_EFFECT_CHECKPOINT_LIMITS} from '../host-common/installed-checkpoint-codec-limits.mjs';
import {checkpointEffectReviewDouble} from './fixtures/checkpoint-effect-review.fixture.mjs';
import {installedEffectSettlements, installedHostShutdown} from './embedded-local-lifecycle.mjs';
import {openLocalPublicationStore} from '../store-local/publication-store.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;

test('Host first close joins the original pre-dispatch Effect resume Store reader', async t => {
  // Use the actual Effect drain, Checkpoint stop and Store FD. This fixture
  // supplies a resume reader without issuing a business Run or send.
  const latch = () => {let resolve; const promise = new Promise(done => {resolve = done;}); return {promise, resolve};};
  const allowRead = latch(), readEntered = latch(), drainEntered = latch();
  const originalOpen = fsPromises.open;
  let store, readFlight, closing, originalFd;
  t.after(async () => {
    allowRead.resolve();
    fsPromises.open = originalOpen; syncBuiltinESMExports();
    await readFlight?.catch(() => {});
    await closing?.catch(() => {});
    // Fixture hygiene after an original red, never a replacement first-close
    // positive. The same real FD must finish before this Store can release.
    if (store !== undefined && !store.status().closed) await store.close();
  });
  const root = await mkdtemp(join(tmpdir(), 'actql-effect-reader-close-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const directory = join(root, 'pending-publication');
  store = await openLocalPublicationStore({directory, storeAuthorityCid: cid('a'),
    capacityBytes: 1024 * 1024, maxObjectBytes: 65536, maxObjects: 100,
    maxContractNodes: 4096, maxContractDepth: 64}, createPublicationContractControlFixture());
  const wire = '{"answer":{"nullable":false,"type":"string"}}';
  const identity = 'sha256:' + createHash('sha256').update(wire).digest('hex');
  await store.putSemantic(wire, identity);
  const selected = join(directory, 'contracts', identity.slice(7) + '.json');
  fsPromises.open = async function(path, ...args) {
    const handle = await Reflect.apply(originalOpen, this, [path, ...args]);
    if (path === selected) {
      originalFd = handle;
      const stat = handle.stat;
      handle.stat = async function(...args) {
        readEntered.resolve(); await allowRead.promise;
        return Reflect.apply(stat, this, args);
      };
    }
    return handle;
  };
  syncBuiltinESMExports();
  const flights = new Map(), values = flights.values;
  flights.values = function() {drainEntered.resolve(); return Reflect.apply(values, this, []);};
  readFlight = store.readSemanticBytes(identity, false);
  flights.set('original-resume', readFlight);
  readFlight.finally(() => flights.delete('original-resume')).catch(() => {});
  const lifecycle = installedEffectSettlements();
  await readEntered.promise;
  assert(originalFd.fd >= 0, 'the same original semantic read really owns an open FD');
  let storeCloses = 0, fdAtStoreClose;
  const shutdown = installedHostShutdown({
    prepareShutdown: () => lifecycle.drain(flights), journal: {close() {}},
    store: {close() {storeCloses++; fdAtStoreClose = originalFd.fd; return store.close();}},
  });
  closing = shutdown.close();
  const boundary = await Promise.race([drainEntered.promise.then(() => ({kind: 'joined'})),
    closing.then(() => ({kind: 'closed'}), error => ({kind: 'failed', error}))]);
  if (boundary.kind === 'failed') {
    const original = boundary.error.cleanupErrors?.find(item => item.owner === 'store')?.error;
    t.diagnostic(JSON.stringify({code: boundary.error.code,
      storeCode: original?.code, semanticReaders: original?.cleanupDiagnostic?.resources?.semanticReaders}));
    throw boundary.error;
  }
  assert.equal(boundary.kind, 'joined');
  assert.equal(storeCloses, 0, 'stop must join this original before entering Store close');
  assert(originalFd.fd >= 0);
  allowRead.resolve();
  assert.equal((await readFlight).toString(), wire);
  await closing;
  assert.equal(storeCloses, 1, 'the first Host close succeeds without a retry');
  assert.equal(fdAtStoreClose, -1, 'only the original FD close supplied the physical observation');
  assert.equal(flights.size, 0);
  assert.equal(store.status().closed, true);
});

test('Effect review refuses a retained full-byte CID without artifact custody', async t => {
  const stateDirectory = await mkdtemp(join(tmpdir(), 'actql-effect-review-byte-cid-'));
  const contractControl = runtimeCore(moon).publicationControl;
  await createPrivateEvidenceKey(stateDirectory);
  const runId = 'unsupported-review';
  const runDefinitionCid = cid('1');
  const storageId = `effect-${runId}`;
  const requirements = ['effect_scope_approved'];
  const review = checkpointEffectReviewDouble(contractControl, cid('2'))({
    authorityScopeCid: cid('3'), approvalClaims: requirements, redactionPolicyCid: cid('7'),
  }, INSTALLED_EFFECT_CHECKPOINT_LIMITS);
  const fullCid = 'sha256:' + createHash('sha256').update(review.wire).digest('hex');
  assert.notEqual(fullCid, review.identity);
  const evidence = openContinuationEvidence({stateDirectory,
    ...await loadPrivateEvidenceKey(stateDirectory), contractControl,
    preparation() {return undefined;}, isTerminalRunOutcome: () => false});
  t.after(async () => {
    await evidence.close();
    await rm(stateDirectory, {recursive: true, force: true});
  });
  // Import unsupported evidence as fixture data in a fresh original. There
  // is no current artifact association and no existing holding is changed.
  const [savedCid, continuationCid] = await evidence.hold(storageId, runDefinitionCid, [
    {name: 'review_projection', wire: review.wire},
    {name: 'continuation_record', wire: canonicalJson({requestId: 'unsupported-review'})},
  ]);
  assert.equal(savedCid, fullCid);
  const held = await evidence.open(storageId);
  await assert.rejects(held.artifactBytes('review_projection', fullCid),
    {code: 'ContinuationEvidenceNotHeld'});
  assert.deepEqual(await held.bytes('review_projection', fullCid), Buffer.from(review.wire));
});
