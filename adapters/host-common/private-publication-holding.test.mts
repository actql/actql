import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {openPhysicalPublication} from '../store-local/fixtures/physical-store.fixture.mjs';
import {preparePrivatePublicationHolding} from './private-publication-holding.mjs';

type HoldingStore = Parameters<typeof preparePrivatePublicationHolding>[0];
type HoldingOwner = ReturnType<typeof preparePrivatePublicationHolding>;
type CustodyFailure = Error & Readonly<{cleanupPending?: boolean; cleanupHandle?: HoldingOwner}>;

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const binding = Object.freeze({
  name: 'effect_preview', semanticCid: cid('a'),
  holdingCid: cid('b'), wire: '{"private":"preview"}',
});

async function fixture(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-private-owner-'));
  const {content: store, raw: publication, close} = await openPhysicalPublication({directory, namespace: 'publication-private',
    capacityBytes: 1024 * 1024, maxObjectBytes: 4096,
    maxObjects: 20, privateEvidenceKey: Buffer.alloc(32, 7)});
  t.after(async () => {
    assert.equal(await close(), true);
    await rm(directory, {recursive: true, force: true});
  });
  return {store, publication};
}

test('private holding reconciles a lost durable commit acknowledgement',
  async t => {
    const {store} = await fixture(t);
    let prepares = 0;
    let commits = 0;
    const observed: HoldingStore = {
      confirmPrivateEvidence: value => store.confirmPrivateEvidence(value),
      preparePrivateEvidence: (...args) => {
        prepares++;
        return store.preparePrivateEvidence(...args);
      },
      async commitPhysicalHolding(...args) {
        commits++;
        await store.commitPhysicalHolding(...args);
        throw new Error('LostHoldingAcknowledgement');
      },
    };
    const owner = preparePrivatePublicationHolding(observed, binding);
    const first = owner.commit();
    assert.equal(owner.commit(), first);
    const record = await first;
    assert.equal(record.holding_cid, binding.holdingCid);
    assert.equal(prepares, 1);
    assert.equal(commits, 1);
    assert.equal(owner.status().committed, true);
    assert.equal(await owner.abort(), false);
    assert.equal((await store.readPrivateEvidence(binding.name,
      binding.semanticCid, binding.holdingCid)).toString(), binding.wire);
    assert.equal((await store.retirePhysicalHolding(
      binding.holdingCid)).deleted, true);
  });

test('private holding retains one preparation across failed commit retry',
  async t => {
    const {store} = await fixture(t);
    let prepares = 0;
    let commits = 0;
    const observed: HoldingStore = {
      confirmPrivateEvidence: value => store.confirmPrivateEvidence(value),
      preparePrivateEvidence: (...args) => {
        prepares++;
        return store.preparePrivateEvidence(...args);
      },
      commitPhysicalHolding(...args) {
        commits++;
        if (commits === 1) throw new Error('BeforeHoldingCommit');
        return store.commitPhysicalHolding(...args);
      },
    };
    const owner = preparePrivatePublicationHolding(observed, binding);
    await assert.rejects(owner.commit(), error => {
      assert.equal((error as CustodyFailure).message, 'BeforeHoldingCommit');
      assert.equal((error as CustodyFailure).cleanupPending, true);
      assert.equal((error as CustodyFailure).cleanupHandle, owner);
      return true;
    });
    assert.equal(owner.status().preparedPending, true);
    assert.equal((await owner.commit()).holding_cid, binding.holdingCid);
    assert.equal(prepares, 1);
    assert.equal(commits, 2);
    assert.equal(owner.status().preparedPending, false);
    assert.equal((await store.retirePhysicalHolding(
      binding.holdingCid)).deleted, true);
  });

test('private holding abort requires confirmed non-commit', async t => {
  const {store} = await fixture(t);
  const owner = preparePrivatePublicationHolding(store, binding);
  assert.equal(await owner.abort(), true);
  await assert.rejects(owner.commit(),
    {code: 'PrivatePublicationHoldingAbandoned'});
  assert.equal(await store.inspectPhysicalHolding(binding.holdingCid),
    undefined);
});

test('source observation custody survives a failed write without replacement',
  async t => {
    const {store} = await fixture(t);
    const source = {...binding, name: 'source_evidence' as const};
    let preparations = 0;
    let commits = 0;
    const owner = preparePrivatePublicationHolding({
      confirmPrivateEvidence: value => store.confirmPrivateEvidence(value),
      preparePrivateEvidence: (...args) => {
        preparations++;
        return store.preparePrivateEvidence(...args);
      },
      commitPhysicalHolding: (...args) => {
        if (++commits === 1) throw new Error('SourceCustodyWriteFailed');
        return store.commitPhysicalHolding(...args);
      },
    }, source);
    await assert.rejects(owner.commit(), {message: 'SourceCustodyWriteFailed'});
    assert.equal(owner.status().preparedPending, true);
    await owner.retry();
    assert.equal(preparations, 1);
    assert.equal(commits, 2);
    assert.equal((await store.readPrivateEvidence(source.name,
      source.semanticCid, source.holdingCid)).toString(), source.wire);
    await assert.rejects(store.confirmPrivateEvidence({...source,
      wire: '{"private":"replacement"}'}));
    assert.equal((await store.retirePhysicalHolding(source.holdingCid)).deleted,
      true);
  });

test('private holding abort reclaims an uncommitted preparation', async t => {
  const {store, publication} = await fixture(t);
  const observed: HoldingStore = {
    confirmPrivateEvidence: value => store.confirmPrivateEvidence(value),
    preparePrivateEvidence: (...args) =>
      store.preparePrivateEvidence(...args),
    commitPhysicalHolding() { throw new Error('BeforeHoldingCommit'); },
  };
  const owner = preparePrivatePublicationHolding(observed, binding);
  await assert.rejects(owner.commit(), {cleanupPending: true});
  const first = owner.abort();
  assert.equal(owner.abort(), first);
  assert.equal(await first, true);
  assert.equal(owner.status().preparedPending, false);
  // The combined owner reports stored and reserved bytes as one charge.
  assert.equal(publication.usage().bytes, 0n);
  assert.equal(publication.usage().objects, 0n);
});
