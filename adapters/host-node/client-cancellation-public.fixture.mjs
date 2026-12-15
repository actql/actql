// Use the installed Host without replacing its cancellation or dispatch owner.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {access, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {userInfo} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as delay} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect, explainCancellation, formatCancellation, getSubmissionAttempt} from '../../packages/sdk/index.mjs';
import {connectEmbeddedLocal, openInstalledRemoteHttpHost} from './embedded-local.mjs';
import {canonicalJson} from './local-account-config.mjs';

const {directory, entrance, phase, loss, output, cancelRef: originalRef,
  submissionRef: originalSubmission, additionalCancelRef, cancelByRequest = false,
  inspectPublication = false, boundary = 'publication'} = JSON.parse(process.argv[2]);
const requestId = 'original-cancel-successful-run';
const cancelId = phase === 'typed-initial' ? 'cancel-é' : 'original-cancel-operation';
const keys = generateKeyPairSync('ed25519');
let computes = 0;
let publicationReached, releasePublication;
const publicationReady = new Promise(resolve => { publicationReached = resolve; });
const publicationHeld = new Promise(resolve => { releasePublication = resolve; });
const authorization = {
  accountConfiguration: canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'cancel-operation-fixture', entries: [{entry_id: 'owner-read', outcome: 'allow',
      principal: {any_of: [userInfo().username]}, connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['result/answer', 'run']}, operation: {any_of: ['read']}, exclusions: []},
    {entry_id: 'write', outcome: 'allow',
      principal: {all: true}, connection: {all: true}, resource: {all: true},
      operation: {any_of: ['write']}, exclusions: []}]}),
  reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: userInfo().username,
    publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
  hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
  observe(name, detail) {
    if (name === 'computed') computes++;
    console.log('INSTALLED_CANCEL_OWNER', name, detail?.code ?? '', new Date().toISOString());
  },
  async faultInjection(name) {
    if (['initial', 'typed-initial', 'skipped-run-update'].includes(phase) && name === (boundary === 'physical-start' ? 'physical_start_reserved' : 'computed')) {
      // Hold the real dispatch after its physical start reservation, or
      // after Store publication, without claiming stop or cleanup success.
      publicationReached();
      await publicationHeld;
    }
  },
};
const installation = {directory: join(directory, 'host'), authorization};
const originalCAs = getCACertificates('default');
const originalExec = DatabaseSync.prototype.exec;
let client, host, server, database, faults = 0;
let injectFinalCancellation = false;
// The real Journal captures its original SQLite methods during installation.
// Install this fixture hook before that capture; activate only for the SAME
// cancellation's final transaction, after ordinary Run publication.
DatabaseSync.prototype.exec = function(sql) {
  let finalOperation = false;
  if (injectFinalCancellation && sql === 'COMMIT' && faults === 0) {
    try {
      finalOperation = this.prepare(`SELECT 1 FROM actql_records WHERE namespace = 'client_cancellations'
        AND json_extract(CAST(body AS TEXT), '$.cancel_id') = ?`).get(cancelId) !== undefined;
    } catch { /* Other existing Owner databases have no such table. */ }
  }
  if (finalOperation) {
    faults++;
    if (loss === 'after-commit') originalExec.call(this, sql);
    throw Object.assign(new Error('CANCELLATION_FINAL_COMMIT_REPLY_LOST'),
      {code: 'ClientCancellationRevisionConflict'});
  }
  return originalExec.call(this, sql);
};
const snapshot = () => ({
  journal: 'combined',
  operations: database.prepare(`SELECT record_key AS key, revision, CAST(body AS TEXT) AS body
    FROM actql_records WHERE namespace = 'client_cancellations' ORDER BY record_key`).all(),
  originals: database.prepare(`SELECT record_key AS key, revision, CAST(body AS TEXT) AS body
    FROM actql_records WHERE namespace = 'client_cancel_originals' ORDER BY record_key`).all(),
  issued: database.prepare(`SELECT revision, CAST(body AS TEXT) AS body FROM actql_records
    WHERE namespace = 'client_cancel_custody' AND record_key = 'issued'`).get(),
});
const publicationIndex = () => database.prepare(`SELECT record_key AS key, revision,
    CAST(body AS TEXT) AS body FROM actql_records
    WHERE namespace = 'public_index' ORDER BY record_key`).all();
function combinedRunClaim(ref) {
  const runs = database.prepare(`SELECT CAST(body AS TEXT) AS body
    FROM actql_records WHERE namespace = 'client_runs'`).all();
  assert.equal(runs.length, 1);
  const run = JSON.parse(runs[0].body);
  assert.equal(JSON.parse(run.run_definition).run_definition_cid, ref.runDefinitionCid);
  assert.equal(JSON.parse(run.request).authority_scope_cid, ref.authorityScopeCid);
  assert.equal(run.dispatch_reserved, true);
  assert.equal(run.physical_start_claimed, true);
  return run;
}

function assertCombinedCancellationCustody(ref, stopped, expectedReceipts) {
  const {operations, originals, issued} = snapshot();
  const count = expectedReceipts.length;
  assert.deepEqual({...issued}, {revision: count, body: String(count)});
  assert.equal(operations.length, count);
  assert.equal(originals.length, count);
  const run = combinedRunClaim(ref);
  let acceptedHead = null;
  for (const expected of expectedReceipts) {
    const {cancelId, expectedRevision} = expected.cancelRef;
    const key = createHash('sha256')
      .update(JSON.stringify([ref.namespaceId, ref.authorityScopeCid, cancelId])).digest('hex');
    const operation = operations.find(row => row.key === key);
    assert.ok(operation, `missing durable receipt for ${cancelId}`);
    assert.equal(operation.revision, 0);
    const receipt = JSON.parse(operation.body);
    assert.deepEqual({
      action: receipt.action, cancelId: receipt.cancel_id, namespaceId: receipt.namespace_id,
      expectedRevision: receipt.expected_revision, observedRevision: receipt.observed_revision,
      request: receipt.request, definition: receipt.run_definition,
    }, {
      action: expected.kind, cancelId, namespaceId: ref.namespaceId,
      expectedRevision: String(expectedRevision), observedRevision: String(expected.revision),
      request: run.request, definition: run.run_definition,
    });
    assert.deepEqual({...originals.find(row => row.key === key)}, {
      key, revision: 0, body: createHash('sha256').update(operation.body).digest('hex'),
    });
    if (expected.kind === 'accepted') {
      acceptedHead = {record_key: key, observed_revision: String(expected.revision)};
    }
  }
  assert.deepEqual(run.cancellation_head, acceptedHead);
  const submissions = database.prepare(`SELECT CAST(body AS TEXT) AS body
    FROM actql_records WHERE namespace = 'client_submitted_intents'`).all();
  assert.equal(submissions.length, 1);
  const saved = JSON.parse(JSON.parse(submissions[0].body).run_state_original);
  assert.equal(saved.run_definition_cid, ref.runDefinitionCid);
  const state = JSON.parse(saved.state);
  assert.equal(state.status, stopped.status);
  assert.equal(state.control.physical_stop, 'confirmed');
  assert.equal(state.control.cancellation_requested, stopped.control.cancellation_requested);
}

try {
  console.log('INSTALLED_CANCEL_PHASE', 'opening', phase, new Date().toISOString());
  if (entrance === 'local') client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation});
  else {
    const [key, cert] = await Promise.all(['host.key', 'host.crt'].map(name => readFile(join(directory, name))));
    setDefaultCACertificates([...originalCAs, cert.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({...installation, authenticate: () => userInfo().username});
    server = createServer({key, cert}, host.handler);
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', token: 'fixture-token',
      endpoint: `https://127.0.0.1:${server.address().port}/`});
  }
  database = new DatabaseSync(join(installation.directory, 'state/client.sqlite3'), {readOnly: true});
  await assert.rejects(access(join(installation.directory, 'requests/client-requests.sqlite3')), {code: 'ENOENT'});
  console.log('INSTALLED_CANCEL_PHASE', 'connected', new Date().toISOString());
  if (phase === 'typed-initial') {
    const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const submissionRef = client.newSubmission({nonce: requestId});
    const run = await client.start(program, {submissionRef});
    await publicationReady;
    const before = await run.status();
    assert.equal(before.status, 'running');
    const revision = before.control.revision;
    const cancelRef = {...run.ref, cancelId, expectedRevision: revision};
    assert.deepEqual(await run.lookupCancellation(cancelRef), {kind: 'unknown', cancelRef});
    const conflict = await run.cancel({cancelId: 'stale-operation', expectedRevision: revision - 1,
      attemptId: 'stale-invocation'});
    assert.deepEqual(conflict, {kind: 'conflict', reason: 'control_revision',
      attemptRef: {operation: 'cancel', attemptId: 'stale-invocation'},
      cancelRef: {...run.ref, cancelId: 'stale-operation', expectedRevision: revision - 1}});
    assert.deepEqual(snapshot().operations, []);
    const {originals, issued} = snapshot();
    assert.deepEqual(originals, []);
    assert.deepEqual({...issued}, {revision: 0, body: '0'});
    // These public operations overlap while the original physical task is
    // held. Submission replay must retain the original Run, and observation
    // progress cannot replace the cancellation's control revision.
    const [replayed, accepted, observations] = await Promise.all([
      client.start(program, {submissionRef, attemptId: 'concurrent-submission-invocation'}),
      run.cancel({cancelId, expectedRevision: revision, attemptId: 'accepted-invocation'}),
      run.observeOwners(),
    ]);
    const replayAttempt = getSubmissionAttempt(replayed);
    assert.equal(replayAttempt.kind, 'already_satisfied');
    assert.deepEqual(replayAttempt.attemptRef,
      {operation: 'submit', attemptId: 'concurrent-submission-invocation'});
    assert.deepEqual(replayed.ref, run.ref);
    assert.deepEqual(observations.ref, run.ref);
    assert.equal(observations.consistency, 'non_atomic');
    assert.equal(observations.revision, undefined);
    assert.equal(observations.owners[0].history.kind, 'not_provided');
    combinedRunClaim(run.ref);
    assert.equal(database.prepare(`SELECT COUNT(*) AS count FROM actql_records
      WHERE namespace = 'client_submitted_intents'`).get().count, 1);
    assert.deepEqual(accepted, {kind: 'accepted', attemptRef: {operation: 'cancel', attemptId: 'accepted-invocation'},
      cancellation: {kind: 'accepted', ref: run.ref, cancelRef, revision: revision + 1}});
    // The two spellings are canonically equivalent Unicode but identify
    // different operations, even for the same Run and owner.
    const alreadyId = 'cancel-e\u0301';
    assert.notEqual(alreadyId, cancelId);
    assert.equal(alreadyId.normalize(), cancelId);
    const already = await run.cancel({cancelId: alreadyId, expectedRevision: revision + 1,
      attemptId: 'already-invocation'});
    assert.deepEqual(already, {kind: 'already_satisfied',
      attemptRef: {operation: 'cancel', attemptId: 'already-invocation'},
      cancellation: {kind: 'already_requested', ref: run.ref,
        cancelRef: {...run.ref, cancelId: alreadyId, expectedRevision: revision + 1}, revision: revision + 1}});
    const originalLookup = await run.lookupCancellation(cancelRef);
    assert.deepEqual(originalLookup, {kind: 'found', cancellation: accepted.cancellation});
    releasePublication();
    const stopSignal = AbortSignal.timeout(15000);
    let stopped;
    do {
      stopped = await run.status();
      if (stopped.control.physical_stop === 'confirmed') break;
      await delay(10, undefined, {signal: stopSignal});
    } while (true);
    assert.equal(stopped.status, 'cancelled');
    assert.equal(stopped.result_available, false);
    assert.equal(computes, 0);
    assertCombinedCancellationCustody(run.ref, stopped, [accepted.cancellation, already.cancellation]);
    await writeFile(output, JSON.stringify({ref: run.ref, submissionRef, cancelRef,
      before, conflict, accepted, already, replayAttempt, replayedRef: replayed.ref,
      observations, originalLookup, stopped, computes, snapshot: snapshot()}));
  } else if (phase === 'skipped-run-update') {
    const submissionRef = client.newSubmission({nonce: requestId});
    const run = await client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef});
    await publicationReady;
    const before = await run.status();
    const previousRun = combinedRunClaim(run.ref);
    const beforeReceipts = snapshot();
    const cancelRef = {...run.ref, cancelId, expectedRevision: before.control.revision};
    const callerId = JSON.parse(previousRun.request).caller_request_id;
    const cancel = () => cancelByRequest
      ? client.cancelRequest(callerId)
      : run.cancel({cancelId, expectedRevision: cancelRef.expectedRevision, attemptId: 'same-run-update'});
    const writable = new DatabaseSync(join(installation.directory, 'state/client.sqlite3'));
    try {
      writable.exec(`CREATE TRIGGER skip_run_cancellation BEFORE UPDATE ON actql_records
        WHEN OLD.namespace = 'client_runs' AND NEW.body <> OLD.body
          AND (json_extract(CAST(NEW.body AS TEXT), '$.cancellation_head') IS NOT NULL
            OR json_extract(CAST(NEW.body AS TEXT), '$.cancellation_requested') = 1)
        BEGIN SELECT RAISE(IGNORE); END`);
      await assert.rejects(cancel(), error => {
        assert.equal(error.code, 'CancellationUnknown');
        if (cancelByRequest) assert.equal(error.requestId, callerId);
        else assert.deepEqual(error.cancelRef, cancelRef);
        return true;
      });
      assert.deepEqual(combinedRunClaim(run.ref), previousRun);
      assert.deepEqual(snapshot(), beforeReceipts);
      if (!cancelByRequest) assert.deepEqual(await run.lookupCancellation(cancelRef), {kind: 'unknown', cancelRef});
    } finally {
      writable.exec('DROP TRIGGER IF EXISTS skip_run_cancellation');
      writable.close();
    }
    const accepted = await cancel();
    assert.equal(accepted.kind, 'accepted');
    assert.equal((await run.status()).control.cancellation_requested, true);
    releasePublication();
    const stopped = await run.wait({signal: AbortSignal.timeout(15000)});
    assert.equal(stopped.status, 'cancelled');
    assert.equal(computes, 0);
    await writeFile(output, JSON.stringify({ref: run.ref, submissionRef,
      cancelRef: cancelByRequest ? undefined : cancelRef, accepted, stopped}));
  } else if (phase === 'initial') {
    const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const submissionRef = client.newSubmission({nonce: requestId});
    await writeFile(join(directory, 'submission-ref.json'), JSON.stringify(submissionRef),
      {flag: 'wx', mode: 0o600});
    const run = await client.start(program, {submissionRef});
    console.log('INSTALLED_CANCEL_PHASE', 'submitted', new Date().toISOString());
    await publicationReady;
    const publishedBeforeStop = await run.status();
    assert.equal(publishedBeforeStop.status, boundary === 'physical-start' ? 'running' : 'succeeded');
    assert.equal(publishedBeforeStop.result_available, boundary !== 'physical-start');
    assert.equal(publishedBeforeStop.control.physical_stop, 'unknown');
    const status = publishedBeforeStop;
    console.log('INSTALLED_CANCEL_PHASE', 'terminal', status.status, new Date().toISOString());
    assert.equal(status.status, boundary === 'physical-start' ? 'running' : 'succeeded');
    const rows = boundary === 'physical-start' ? [] : await run.result('answer').all();
    console.log('INSTALLED_CANCEL_PHASE', 'read', rows.length);
    assert.deepEqual(rows, boundary === 'physical-start' ? [] : [{id: 1}, {id: 2}]);
    const indexBeforeCancellation = publicationIndex();
    assert.equal(indexBeforeCancellation.length, boundary === 'physical-start' ? 0 : 1);
    const cancelRef = {...run.ref, cancelId, expectedRevision: status.control.revision};
    await writeFile(join(directory, 'cancel-ref.json'), JSON.stringify(cancelRef),
      {flag: 'wx', mode: 0o600});
    // Select the original cancellation's final transaction, which writes all three rows.
    injectFinalCancellation = true;
    const attemptRef = {operation: 'cancel', attemptId: 'lost-cancellation-invocation'};
    let failure, explanation;
    try { await run.cancel({cancelId, expectedRevision: cancelRef.expectedRevision, attemptId: attemptRef.attemptId}); }
    catch (error) {
      failure = {code: error.code, cancelRef: error.cancelRef, attemptRef: error.attemptRef};
      explanation = explainCancellation(error);
    }
    finally { injectFinalCancellation = false; }
    console.log('INSTALLED_CANCEL_PHASE', 'cancel-returned', failure?.code);
    assert.deepEqual(failure, {code: 'CancellationUnknown', cancelRef, attemptRef});
    assert.equal(faults, 1);
    const afterCancellationBeforeStop = await run.status();
    if (boundary === 'physical-start') {
      assert.equal(afterCancellationBeforeStop.status, 'running');
      assert.deepEqual(afterCancellationBeforeStop.control, {
        revision: cancelRef.expectedRevision + (loss === 'after-commit' ? 1 : 0),
        cancellation_requested: loss === 'after-commit', physical_stop: 'unknown'});
    } else {
      assert.deepEqual(afterCancellationBeforeStop.control, publishedBeforeStop.control,
        'a committed Result wins while its physical owner is still held');
      assert.equal(afterCancellationBeforeStop.status, 'succeeded');
    }
    const originalLookup = await run.lookupCancellation(cancelRef);
    assert.deepEqual(originalLookup, loss === 'after-commit'
      ? {kind: 'found', cancellation: {ref: run.ref, cancelRef,
        kind: boundary === 'physical-start' ? 'accepted' : 'already_terminal',
        revision: cancelRef.expectedRevision + (boundary === 'physical-start' ? 1 : 0)}}
      : {kind: 'unknown', cancelRef});
    releasePublication();
    const stopSignal = AbortSignal.timeout(15000);
    let stopped;
    try {
      do {
        stopped = await run.status();
        if (stopped.control.physical_stop === 'confirmed') break;
        await delay(10, undefined, {signal: stopSignal});
      } while (true);
    } catch (failure) {
      // Retain independent journal facts before reporting the failed boundary.
      // A timeout is neither a stop receipt nor a successful mutation check.
      await writeFile(output, JSON.stringify({ref: run.ref, submissionRef, cancelRef,
        status, afterCancellationBeforeStop, lastObserved: stopped, originalLookup,
        faults, computes, boundary, snapshot: snapshot(), stopUnconfirmed: true}));
      throw failure;
    }
    const cancellationCommitted = boundary === 'physical-start' && loss === 'after-commit';
    assert.equal(stopped.status, cancellationCommitted ? 'cancelled' : 'succeeded');
    assert.equal(stopped.control.cancellation_requested, cancellationCommitted);
    const indexAfterStop = publicationIndex();
    assert.equal(indexAfterStop.length, cancellationCommitted ? 0 : 1);
    if (boundary !== 'physical-start') assert.deepEqual(indexAfterStop, indexBeforeCancellation);
    assert.deepEqual(await run.lookupCancellation(cancelRef), originalLookup,
      'later physical-stop observation cannot rewrite the original cancel outcome');
    assertCombinedCancellationCustody(run.ref, stopped,
      originalLookup.kind === 'found' ? [originalLookup.cancellation] : []);
    await writeFile(output, JSON.stringify({ref: run.ref, submissionRef, cancelRef, status, rows,
      publishedBeforeStop, afterCancellationBeforeStop, stopped, originalLookup,
      failure, explanation, faults, computes, boundary, snapshot: snapshot(), indexAfterStop}));
  } else if (phase === 'skipped-request-restored') {
    const request = await client.lookupSubmission(originalSubmission);
    assert.equal(request.kind, 'ready');
    const run = await client.attach(request.admission.ref);
    const status = await run.status();
    assert.equal(status.status, 'cancelled');
    assert.equal(status.control.cancellation_requested, true);
    assert.equal(computes, 0);
    await writeFile(output, JSON.stringify({ref: run.ref, status, computes}));
  } else {
    const request = await client.lookupSubmission(originalSubmission);
    console.log('INSTALLED_CANCEL_PHASE', 'request-found');
    assert.equal(request.kind, 'ready');
    const run = await client.attach(request.admission.ref);
    const before = snapshot();
    const callerRef = {...originalRef};
    const lookup = await run.lookupCancellation(callerRef);
    callerRef.cancelId = 'edited-after-lookup';
    const repeated = await run.lookupCancellation(originalRef);
    const additional = additionalCancelRef === undefined ? undefined :
      await run.lookupCancellation(additionalCancelRef);
    if (lookup.kind === 'found') {
      await assert.rejects(run.lookupCancellation({...originalRef, expectedRevision: originalRef.expectedRevision + 1}),
        {code: 'ClientCancellationIntentConflict'});
    }
    console.log('INSTALLED_CANCEL_PHASE', 'looked-up', lookup.kind);
    assert.deepEqual(repeated, lookup);
    assert.deepEqual(snapshot(), before);
    const status = await run.status();
    const publication = inspectPublication ? {
      indexAfterReopen: publicationIndex(),
      rows: status.status === 'succeeded' ? await run.result('answer').all() : [],
    } : {};
    const explanation = explainCancellation(lookup);
    const formats = Object.fromEntries(['text', 'html', 'json'].map(format =>
      [format, formatCancellation(lookup, {format})]));
    await writeFile(output, JSON.stringify({ref: run.ref, request, lookup, repeated,
      explanation, repeatedExplanation: explainCancellation(repeated), additional, formats,
      copiedExplanationAbsent: explainCancellation({...lookup}) === undefined,
      status, computes, snapshot: snapshot(), ...publication}));
  }
} finally {
  releasePublication();
  DatabaseSync.prototype.exec = originalExec;
  database?.close();
  await client?.close();
  if (server) { server.closeAllConnections(); await new Promise(resolve => server.close(resolve)); }
  await host?.close();
  setDefaultCACertificates(originalCAs);
}
