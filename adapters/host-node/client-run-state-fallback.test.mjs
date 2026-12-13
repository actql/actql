import assert from 'node:assert/strict';
import test from 'node:test';
import {generateKeyPairSync} from 'node:crypto';
import {userInfo} from 'node:os';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import {DatabaseSync} from 'node:sqlite';
import {independentCid} from '../../scripts/fixtures/string-contract-identities.mjs';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {installedClientSdk, openInstalledClientHostFixture} from './fixtures/installed-client-host.fixture.mjs';

async function currentInstalledState(run) {
  const before = Date.now();
  const state = await run.status();
  const after = Date.now();
  // The real Store samples its current clock on each read. These two fields
  // are observations, not another durable state revision or a frozen clock.
  const observed = Date.parse(state.result_availability.answer.observed_at);
  assert.equal(new Date(observed).toISOString(), state.result_availability.answer.observed_at);
  assert.ok(observed >= before && observed <= after);
  assert.equal(state.updated_at, state.result_availability.answer.observed_at);
  return state;
}

function sameInstalledState(actual, original) {
  // Compare the complete public state. Only the separately checked clock
  // samples may differ; no identity, control, availability or revision is lost.
  assert.deepEqual(actual, {...original, updated_at: actual.updated_at,
    result_availability: {answer: {...original.result_availability.answer,
      observed_at: actual.result_availability.answer.observed_at}}});
}

function installedAuthorization(observePhysicalStart) {
  const keys = generateKeyPairSync('ed25519'), principalId = userInfo().username;
  return {
    accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'run-state-installed', entries: [{entry_id: 'execution', outcome: 'allow',
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['read', 'write']}, exclusions: []}]}),
    reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId,
      publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
    hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
    faultInjection(name) {if (name === 'physical_start_reserved') observePhysicalStart();},
  };
}

for (const transport of ['HTTP', 'in-process']) {
  test(`${transport} installed Host retains the same Run observation across reread and reopen`, async t => {
    const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
      prefix: 'run-state-installed-', label: `${transport} installed Run observation`});
    const principalId = userInfo().username;
    let physicalStarts = 0;
    const authorization = installedAuthorization(() => physicalStarts++);
    const certificates = transport === 'HTTP' ? await fixtureCertificates(scratch.path) : undefined;
    const configuration = {entrance: transport, installation: {
      directory: join(scratch.path, 'host'), authorization},
    authenticate: () => principalId, certificates};
    const firstHost = await openInstalledClientHostFixture(t, configuration);
    const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const run = await firstHost.client.start(program);
    const ref = run.ref;
    assert.equal((await run.wait()).status, 'succeeded');
    const first = await currentInstalledState(run);
    assert.equal(first.status, 'succeeded');
    sameInstalledState(await currentInstalledState(run), first);
    assert.equal(physicalStarts, 1);
    await firstHost.close();
    const reopened = await openInstalledClientHostFixture(t, configuration);
    const attached = await reopened.client.attach(ref);
    sameInstalledState(await currentInstalledState(attached), first);
    assert.deepEqual(await attached.result('answer').all(), [{id: 1}, {id: 2}]);
    assert.equal(physicalStarts, 1, 'reread and reopen must not dispatch another Run');
    await reopened.close();
    scratch.passed();
  });
}

test('HTTPS Values submission recovers the original Run and Result after a lost acceptance response', async t => {
  const document = await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8');
  const expected = JSON.parse(await readFile(
    new URL('../../packages/sdk/fixtures/values.expected.json', import.meta.url), 'utf8'));
  const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
    prefix: 'values-submission-recovery-', label: 'HTTPS Values admission and Result recovery'});
  let physicalStarts = 0;
  const directory = join(scratch.path, 'host');
  const configuration = {entrance: 'HTTP', installation: {directory,
    authorization: installedAuthorization(() => physicalStarts++)},
  authenticate: () => userInfo().username, certificates: await fixtureCertificates(scratch.path)};
  const first = await openInstalledClientHostFixture(t, configuration);
  const submissionRef = first.client.newSubmission({nonce: 'published-values-request'});
  const transport = globalThis.fetch;
  let replyLost = false;
  globalThis.fetch = async (url, options) => {
    const reply = await transport(url, options);
    if (!replyLost && new URL(url).pathname.endsWith('/submit-intent')) {
      replyLost = true;
      await reply.arrayBuffer();
      throw Error('Acceptance response lost after Host send');
    }
    return reply;
  };
  try {
    const submit = first.client.startSource(document, {format: 'json', submissionRef});
    await assert.rejects(submit, error => {
      assert.equal(error.code, 'SubmissionUnknown');
      const input = installedClientSdk.getSubmissionInput(error);
      assert.deepEqual(input.submissionRef, submissionRef);
      assert.equal(input.requestId, 'published-values-request');
      return true;
    });
    assert.equal(replyLost, true);
  } finally { globalThis.fetch = transport; }
  const recovered = await first.client.lookupSubmission(submissionRef);
  assert.equal(recovered.kind, 'ready');
  const accepted = await first.client.attach(recovered.admission.ref);
  assert.deepEqual(accepted.ref, recovered.admission.ref);
  assert.equal(accepted.profile.durability, 'durable');
  assert.equal((await accepted.wait()).status, 'succeeded');
  const initialRevision = (await accepted.status()).revision;
  assert.deepEqual((await first.client.startSource(document, {format: 'json', submissionRef})).ref, accepted.ref);

  const changed = document.replace('"id": 2', '"id": 3');
  assert.notEqual(changed, document);
  const attemptRef = {operation: 'submit', attemptId: 'published-values-changed-intent'};
  const intentCid = independentCid({version: 'actql-submitted-intent/0.1',
    intent: {kind: 'aql', input: {text: changed, format: 'json'}, parameters: null}});
  await assert.rejects(first.client.startSource(changed, {format: 'json', submissionRef,
    attemptId: attemptRef.attemptId}), error => {
    assert.equal(error.code, 'SubmissionConflict');
    assert.equal(error.cause, undefined);
    assert.deepEqual(installedClientSdk.getSubmissionAttempt(error),
      {kind: 'conflict', reason: 'intent', attemptRef, submissionRef, intentCid});
    assert.equal(installedClientSdk.getSubmissionOutcome(error), undefined);
    return true;
  });
  assert.deepEqual(await first.client.lookupSubmission(submissionRef), recovered);
  assert.equal((await first.client.lookupSubmission(first.client.newSubmission({nonce: 'absent-request'}))).kind,
    'unresolvable');
  const db = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  let requestId;
  try {
    const rows = db.prepare(`SELECT CAST(body AS TEXT) AS body FROM actql_records
      WHERE namespace = 'client_runs'`).all();
    assert.equal(rows.length, 1);
    const saved = JSON.parse(rows[0].body);
    assert.equal(JSON.parse(saved.run_definition).run_definition_cid, accepted.ref.runDefinitionCid);
    requestId = JSON.parse(saved.request).caller_request_id;
  } finally {db.close();}
  const found = await first.client.lookupRequest(requestId);
  assert.deepEqual(found.ref, accepted.ref);
  assert.equal(found.durability, 'durable');
  assert.equal(physicalStarts, 1);
  await first.close();

  const reopened = await openInstalledClientHostFixture(t, configuration);
  assert.deepEqual(await reopened.client.lookupRequest(requestId), found);
  const run = await reopened.client.attach(accepted.ref);
  assert.deepEqual(run.ref, accepted.ref);
  assert.equal(run.profile.durability, 'durable');
  const state = await run.status();
  assert.equal(state.status, 'succeeded');
  assert(Number.isSafeInteger(state.revision) && state.revision >= initialRevision);
  const result = run.result('answer');
  assert.deepEqual(await result.all(), expected);
  const reader = result.rows();
  assert.deepEqual(await Array.fromAsync(reader), expected);
  assert.equal(reader.state(), 'complete');
  let recorded;
  for (let tries = 0; tries < 100; tries++) {
    recorded = await result.deliveryAttempt(reader.attemptId);
    if (recorded.record?.state === 'succeeded') break;
    await delay(10);
  }
  assert.equal(recorded.kind, 'found');
  assert.equal(recorded.record.state, 'succeeded');
  assert.equal(physicalStarts, 1);
  await reopened.close();
  scratch.passed();
});
