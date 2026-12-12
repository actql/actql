// Preserve the original cancel operation without settling or resending an
// applied Effect whose reply was lost. Expected provider records are authored
// independently in the existing Source/Compute/Effect fixture.
import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {expectedOrgAfterSuccess, readComputeEffectInstallation} from
  '../connectors/salesforce/test/read-compute-effect.fixture.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';

const child = fileURLToPath(new URL('../../scripts/fixtures/client-effect-cancellation.child.mjs', import.meta.url));
const observe = (path, action, transport) => new Promise((resolve, reject) => {
  execFile(process.execPath, [child, path, action, transport], {timeout: 30_000},
    (error, stdout, stderr) => {
      if (error) { reject(Object.assign(error, {stdout, stderr})); return; }
      try { resolve(JSON.parse(stdout.trim().split('\n').at(-1))); }
      catch (cause) { reject(cause); }
    });
});
function cancellationCustody(directory) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const rows = database.prepare(`SELECT record_key AS key, revision, CAST(body AS TEXT) AS body
      FROM actql_records WHERE namespace = ? ORDER BY record_key`);
    return {operations: rows.all('client_cancellations'), originals: rows.all('client_cancel_originals'),
      issued: rows.all('client_cancel_custody'), runs: rows.all('client_runs')};
  } finally { database.close(); }
}

for (const transport of ['local', 'https']) {
  test(`${transport}: original cancellation cannot resolve an unknown Effect after restart`, async t => {
    const setup = await readComputeEffectInstallation(t, {org: {loseReplyAfterApply: [2]}});
    const requestId = `cancel-unknown-effect-${transport}`;
    const step = await setup.embedded(requestId, setup.program());
    assert.deepEqual(await step('submit'), {held: true});
    assert.equal(setup.writes().length, 0);
    assert.equal(setup.queries(), 1);
    assert.deepEqual(await step('answer'), {answered: ['committed']});
    assert.deepEqual(await step('resume'), {status: 'needs_reconciliation'});
    assert.equal(setup.writes().length, 2);
    assert.deepEqual(setup.org.records(), expectedOrgAfterSuccess);
    if (transport === 'https') execFileSync('openssl', ['req', '-x509', '-nodes',
      '-newkey', 'rsa:2048', '-keyout', 'cancel-host.key', '-out', 'cancel-host.crt',
      '-days', '1', '-subj', '/CN=localhost',
      '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: setup.root, stdio: 'ignore'});
    const path = join(setup.root, `embedded-${requestId}.json`);
    const {directory} = JSON.parse(await readFile(path, 'utf8'));
    const initial = await observe(path, 'cancel', transport);
    const cancelRef = JSON.parse(await readFile(`${path}.cancel-ref.json`, 'utf8'));
    const expected = {kind: 'found', cancellation: {ref: initial.ref, cancelRef,
      kind: 'accepted', revision: cancelRef.expectedRevision + 1}};
    assert.deepEqual(initial.first, expected);
    assert.deepEqual(initial.second, expected);
    assert.equal(initial.state.status, 'needs_reconciliation');
    assert.deepEqual(initial.state.next_action, {kind: 'reconcile', effects: ['save']});
    assert.equal(initial.state.control.physical_stop, 'confirmed');
    assert.equal(initial.state.control.cancellation_requested, true);
    assert.equal(initial.state.result_available, false);
    const custody = cancellationCustody(directory);
    assert.deepEqual(custody.issued.map(row => ({...row})), [{key: 'issued', revision: 1, body: '1'}]);
    assert.equal(custody.operations.length, 1);
    assert.equal(custody.runs.length, 1);
    const originalRun = JSON.parse(custody.runs[0].body);
    assert.equal(JSON.parse(originalRun.run_definition).run_definition_cid, initial.ref.runDefinitionCid);
    assert.equal(JSON.parse(originalRun.request).authority_scope_cid, initial.ref.authorityScopeCid);
    const [operation] = custody.operations;
    const recordKey = createHash('sha256').update(JSON.stringify(
      [initial.ref.namespaceId, initial.ref.authorityScopeCid, cancelRef.cancelId])).digest('hex');
    assert.equal(operation.key, recordKey);
    assert.equal(operation.revision, 0);
    const receipt = JSON.parse(operation.body);
    assert.equal(receipt.cancel_id, cancelRef.cancelId);
    assert.equal(receipt.namespace_id, initial.ref.namespaceId);
    assert.equal(receipt.expected_revision, String(cancelRef.expectedRevision));
    assert.equal(receipt.observed_revision, String(expected.cancellation.revision));
    assert.equal(receipt.action, expected.cancellation.kind);
    assert.equal(receipt.request, originalRun.request);
    assert.equal(receipt.run_definition, originalRun.run_definition);
    assert.deepEqual(originalRun.cancellation_head,
      {record_key: recordKey, observed_revision: String(expected.cancellation.revision)});
    assert.deepEqual(custody.originals.map(row => ({...row})), [
      {key: recordKey, revision: 0, body: createHash('sha256').update(operation.body).digest('hex')},
    ]);
    const counts = {writes: setup.writes().length, queries: setup.queries(), targetReads: setup.targetReads()};
    // The original cancellation child has exited: both its Host and execution
    // owner are stopped before this fresh process performs read-only lookup.
    const restored = await observe(path, 'lookup', transport);
    assert.deepEqual(restored.ref, initial.ref);
    assert.deepEqual(restored.cancelRef, cancelRef);
    assert.equal(restored.state.run_id, initial.state.run_id);
    assert.equal(restored.state.status, 'needs_reconciliation');
    assert.deepEqual(restored.state.next_action, {kind: 'reconcile', effects: ['save']});
    assert.equal(restored.state.control.physical_stop, 'confirmed');
    assert.deepEqual(restored.first, expected);
    assert.deepEqual(restored.second, expected);
    if (transport === 'https') assert.equal(restored.deniedLookupCode, 'ClientConnectionDenied');
    assert.deepEqual(cancellationCustody(directory), custody);
    assert.deepEqual({writes: setup.writes().length, queries: setup.queries(), targetReads: setup.targetReads()}, counts);
    assert.deepEqual(setup.org.records(), expectedOrgAfterSuccess);
  });
}
