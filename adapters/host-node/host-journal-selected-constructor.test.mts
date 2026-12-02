import assert from 'node:assert/strict';
import {existsSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {observeOriginalClientRequestJournalCustody} from './client-request-journal.mjs';
import {prepareHostJournalInstallation} from './node-host-journal-installation.mjs';

async function fixture() {
  const scratch = await createOwnedScratch({
    parent: fileURLToPath(new URL('../../_build/', import.meta.url)),
    prefix: 'selected-journal-', label: 'ordinary Host Journal selection',
  });
  const root = scratch.path;
  const selected = await prepareHostJournalInstallation({host: {}, installation: {root}, generation: {}});
  return {scratch, root, selected};
}

test('the ordinary Host admits the original root and opens its Journal only once', async () => {
  const {scratch, root, selected} = await fixture();
  const requests = join(root, 'requests');
  try {
    await assert.rejects(selected.admitRootFormat(join(root, 'foreign')), {message: 'ForeignInstalledHostRoot'});
    assert.equal(existsSync(join(root, 'host-format.json')), false);
    assert.equal(await selected.admitRootFormat(root), 'new');
    assert.equal(await selected.admitRootFormat(root), 'new');

    const original = await selected.openRequestJournal(requests, {});
    await assert.rejects(selected.openRequestJournal(requests, {}), {message: 'ForeignInstalledHostJournal'});
    assert.deepEqual(await selected.close(), {
      pending: false, journalPending: false, privateEvidencePending: false, ownershipPending: false,
    });
    const closed = observeOriginalClientRequestJournalCustody(original);
    assert.equal(closed.databaseClosed, true);
    assert.equal(closed.observationDatabaseClosed, true);
  } finally {
    assert.equal((await selected.close() as {pending: boolean}).pending, false);
  }
  scratch.passed();
});

test('a failed original request Journal open has no second constructor attempt', async () => {
  const {scratch, root, selected} = await fixture();
  const requests = join(root, 'requests'), originalOpen = DatabaseSync.prototype.open;
  const primary = new Error('OriginalNativeOpenRefused');
  let attempts = 0;
  try {
    await selected.admitRootFormat(root);
    DatabaseSync.prototype.open = function () { attempts++; throw primary; };
    await assert.rejects(selected.openRequestJournal(requests, {}),
      (failure: Error & {primaryFailure?: unknown}) => failure.primaryFailure === primary);
    await assert.rejects(selected.openRequestJournal(requests, {}), {message: 'ForeignInstalledHostJournal'});
    assert.equal(attempts, 1);
  } finally {
    DatabaseSync.prototype.open = originalOpen;
    assert.equal((await selected.close() as {pending: boolean}).pending, false);
  }
  scratch.passed();
});

test('the canonical Journal refuses an unrelated Publisher before acquiring SQLite', async () => {
  const {scratch, root, selected} = await fixture();
  const originalOpen = DatabaseSync.prototype.open;
  let opens = 0;
  try {
    await selected.admitRootFormat(root);
    const openValuesJournal = selected.openValuesJournal;
    assert.equal(typeof openValuesJournal, 'function');
    DatabaseSync.prototype.open = function (this: DatabaseSync, ...args: Parameters<DatabaseSync['open']>) {
      opens++;
      return Reflect.apply(originalOpen, this, args);
    };
    const publisher = {} as Parameters<NonNullable<typeof openValuesJournal>>[1];
    const account = {} as Parameters<NonNullable<typeof openValuesJournal>>[2];
    await assert.rejects(openValuesJournal!(Object.freeze({}), publisher, account),
      {message: 'ForeignInstalledHostJournal'});
    assert.equal(opens, 0);
    assert.equal(existsSync(join(root, 'state/client.sqlite3')), false);
    assert.equal(existsSync(join(root, 'requests/client-requests.sqlite3')), false);
  } finally {
    DatabaseSync.prototype.open = originalOpen;
    assert.equal((await selected.close() as {pending: boolean}).pending, false);
  }
  scratch.passed();
});
