import assert from 'node:assert/strict';
import test from 'node:test';

import {loadSelectedJournalAdapter} from './fixtures/selected-host-journal-adapter.fixture.mjs';

const originals = Object.freeze({host: {}, installation: {}, generation: {}});

test('selected Journal preparation uses the captured owner and passes through its original view', async () => {
  const view = Object.freeze({close: async () => ({pending: false})});
  const owner = {prepareCombinedHostJournal(actual: unknown) {
    assert.strictEqual(this, owner);
    assert.strictEqual(actual, originals);
    return view;
  }};
  const {prepareHostJournalInstallation} = await loadSelectedJournalAdapter(owner);
  owner.prepareCombinedHostJournal = () => assert.fail('The original preparation port was replaced');
  assert.strictEqual(await prepareHostJournalInstallation(originals), view);
});

test('selected Journal preparation refuses a missing combined port before calling any other opener', async () => {
  const owner = {
    prepareHostJournalInstallation() { return assert.fail('The retired preparation port was called'); },
    openHostJournalRequestJournal() { return assert.fail('The retired request opener was called'); },
  };
  const {prepareHostJournalInstallation} = await loadSelectedJournalAdapter(owner);
  Object.defineProperty(owner, 'prepareCombinedHostJournal', {
    value: () => assert.fail('A later port cannot act as the original'),
  });
  await assert.rejects(prepareHostJournalInstallation(originals), {code: 'HostJournalPreparationUnavailable'});
});

test('selected Journal preparation refuses a getter without entering it', async () => {
  const owner = {get prepareCombinedHostJournal() {
    return assert.fail('Reading a port must not invoke a getter');
  }};
  const {prepareHostJournalInstallation} = await loadSelectedJournalAdapter(owner);
  await assert.rejects(prepareHostJournalInstallation(originals), {code: 'HostJournalPreparationUnavailable'});
});

test('selected Journal preparation returns the original error and its same cleanup carrier', async () => {
  const cleanup = Object.freeze({status: () => ({pending: true}), retry: async () => ({pending: false})});
  const failure = Object.assign(new Error('OriginalNativeChildPending'), {cleanupHandle: cleanup});
  const owner = {prepareCombinedHostJournal(actual: unknown) {
    assert.strictEqual(this, owner);
    assert.strictEqual(actual, originals);
    throw failure;
  }};
  const {prepareHostJournalInstallation} = await loadSelectedJournalAdapter(owner);
  await assert.rejects(prepareHostJournalInstallation(originals), (error: typeof failure) => {
    assert.strictEqual(error, failure);
    assert.strictEqual(error.cleanupHandle, cleanup);
    return true;
  });
});
