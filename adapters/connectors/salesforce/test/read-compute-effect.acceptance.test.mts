// Read→Compute→Effect acceptance through the public Client on the Remote HTTP
// Host: a Program acquires Salesforce records, filters and derives a value
// locally, previews an update of the same records, waits for approval across
// a Host restart, writes, and publishes its Named Result. The org is a local
// stateful HTTPS mock; expected values come from read-compute-effect.fixture.
//
// Until the common Host runs an Effect from an acquisition, the path tests
// fail with ReadComputeEffectNotConnected: that is the path not being
// connected, not a Salesforce defect, and never counts as passing.
import assert from 'node:assert/strict';
import {readFile, readdir} from 'node:fs/promises';
import {request as httpsRequest} from 'node:https';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import type {RunReference, RunState} from '../../../../packages/sdk/index.mjs';
import {effectProgram} from './installed-salesforce-effect.fixture.mjs';
import {approveHeldSet, expectedBodies, expectedOrgAfterSuccess,
  expectedUpdates, fourRecords,
  readComputeEffectInstallation, submitReadComputeEffect, waitFor} from
  './read-compute-effect.fixture.mjs';

type Setup = Awaited<ReturnType<typeof readComputeEffectInstallation>>;
type Host = Awaited<ReturnType<Setup['openHost']>>;
type Run = {ref: RunReference};
type OpenOptions = NonNullable<Parameters<Setup['openHost']>[0]>;
type ProgramOptions = Parameters<Setup['program']>[0];
type RecordedWrite = ReturnType<Setup['writes']>[number];
type Diagnostics = NonNullable<OpenOptions['diagnostics']>;

const byId = (rows: readonly Record<string, unknown>[]) => [...rows].sort((a, b) =>
  (a.Id as string) < (b.Id as string) ? -1 : 1);
const targetOf = (write: RecordedWrite) => decodeURIComponent(write.path!.split('/').at(-1)!) as keyof typeof expectedBodies;

// Submit the acceptance Program and wait until its Set is held for approval.
async function heldForApproval(setup: Setup, host: Host, requestId: string, options?: ProgramOptions) {
  const client = await host.as('owner-token');
  const submissionRef = await setup.persistSubmission(client.newSubmission({nonce: requestId}));
  const execution = await submitReadComputeEffect(client,
    setup.program(options), submissionRef);
  await waitFor(async () => (await execution.status()).status ===
    'waiting_checkpoint');
  return execution;
}

// Resume the approved Run in a new Host process and wait for its end.
async function resumed(setup: Setup, execution: Run, options?: OpenOptions) {
  const host = await setup.openHost(options);
  const attached = await (await host.as('owner-token')).attach(execution.ref);
  const state = await waitFor(async () => {
    const current = await attached.status();
    return ['succeeded', 'failed', 'needs_reconciliation', 'cancelled']
      .includes(current.status) ? current : undefined;
  });
  return {host, attached, state};
}

// One direct request to the mock org, outside ActQL.
function orgRequest(org: Setup['org'], method: string, path: string, body?: string) {
  return new Promise<{status: number | undefined; body: string}>((resolve, reject) => {
    const request = httpsRequest(`${org.origin}${path}`, {method,
      ca: org.credential.ca,
      headers: {authorization: 'Bearer test-only-secret',
        'content-type': 'application/json'}}, response => {
      const chunks: Buffer[] = [];
      response.on('data', (chunk: Buffer) => chunks.push(chunk));
      response.on('end', () => resolve({status: response.statusCode,
        body: Buffer.concat(chunks).toString('utf8')}));
    });
    request.on('error', reject);
    request.end(body);
  });
}

test('the stateful org applies, loses and refuses writes as configured',
  async t => {
    const setup = await readComputeEffectInstallation(t, {records: fourRecords,
      org: {patchFields: ['Name'], loseReplyAfterApply: [2],
        rejectWrites: [3]}});
    const {org} = setup;
    const path = (id: string) => `/services/data/v62.0/sobjects/Test_Record__c/${id}`;
    const before = org.seen.length;
    // Applied with a reply.
    assert.equal((await orgRequest(org, 'PATCH', path('a00000000000001'),
      '{"Name":"one"}')).status, 204);
    // Applied, then the reply is lost.
    await assert.rejects(orgRequest(org, 'PATCH', path('a00000000000003'),
      '{"Name":"three"}'));
    // Rejected before saving: nothing changes.
    assert.equal((await orgRequest(org, 'PATCH', path('a00000000000004'),
      '{"Name":"four"}')).status, 400);
    assert.deepEqual(org.records()!.map(record => record.Name),
      ['one', 'record-2', 'three', 'record-4']);
    // A target read answers the current record; a deleted one is 404.
    assert.equal(JSON.parse((await orgRequest(org, 'GET',
      path('a00000000000001'))).body).Name, 'one');
    org.deleteRecord('a00000000000004');
    assert.equal((await orgRequest(org, 'GET', path('a00000000000004')))
      .status, 404);
    assert.equal(org.seen.length, before + 5);
  });

// The same damage on the Values-origin path, whose only held body is the
// Effect input. The Host must still start; only this Run is refused, before
// any write, and nothing is re-read. (Today the Host refuses to start: the
// common side's P2-1, which this test must not accept.)
test('Values-origin: a missing or altered durable Effect input is refused before any write',
  async t => {
    for (const kind of ['missing', 'altered']) {
      const setup = await readComputeEffectInstallation(t);
      const first = await setup.openHost();
      const client = await first.as('owner-token');
      const program = effectProgram({save: {update: {
        target: 'connector://crm-main/Test_Record__c',
        mapping: setup.mappingRef, from: {result: 'rows'}, id: 'id',
        set: {Name: {field: 'id'}}}}},
      [{id: 'a00000000000001'}, {id: 'a00000000000003'}]);
      const execution = await client.startSource(JSON.stringify(program), {
        format: 'json', submissionRef: await setup.persistSubmission(
          client.newSubmission({nonce: `values-input-${kind}`}))});
      await waitFor(async () => (await execution.status()).status ===
        'waiting_checkpoint');
      await first.close();
      const second = await setup.openHost();
      await approveHeldSet(second, execution);
      await second.close();
      await setup.damageHeld('effect-input', kind);
      const {state} = await resumed(setup, execution);
      assert.equal(state.status, 'failed', `${kind}: ${state.status}`);
      assert.equal(setup.writes().length, 0, kind);
      assert.equal(setup.queries(), 0, kind);
    }
  });

for (const boundary of ['before-capture-commit', 'after-capture-commit']) {
  test(`acquired Effect recovers after process death at ${boundary}`, async t => {
    const setup = await readComputeEffectInstallation(t);
    const invoke = await setup.embedded(boundary, setup.program(), {transport: 'https'});
    await assert.rejects(invoke(boundary), {code: 77, stderr: new RegExp(`Stopped at ${boundary}`)});
    assert.equal(setup.queries(), 1);
    assert.equal(setup.writes().length, 0);
    assert.deepEqual(await invoke.captureComputations(), [boundary]);

    const recovered = await invoke('recover-interrupted-capture');
    assert.equal(recovered.status, 'needs_reconciliation');
    assert.equal(setup.effectCustodyCounts().capture, 0);
    const publication = join(setup.root, 'state', 'publication');
    assert.deepEqual(await readdir(join(publication, 'physical-holdings')), []);
    assert.deepEqual(await readdir(join(publication, 'objects')), []);
    assert.deepEqual(await invoke('recover-interrupted-capture'), recovered);
    assert.equal(setup.queries(), 1);
    assert.equal(setup.writes().length, 0);
    assert.deepEqual(await invoke.captureComputations(), [boundary]);
  });
}

test('an expired approval writes nothing', async t => {
  const setup = await readComputeEffectInstallation(t);
  const ttl = {checkpointTtlMs: 8000};
  const first = await setup.openHost({authorization: ttl});
  const execution = await heldForApproval(setup, first, 'rce-expired');
  const reviewer = await first.as('reviewer-token');
  const [checkpoint] = (await reviewer.checkpoints()).items;
  await first.close();
  // Wait, bounded, until the approval window has surely passed.
  const expiresAt = Date.parse(checkpoint!.expiresAt);
  assert.ok(Number.isFinite(expiresAt) && expiresAt - Date.now() < 10_000);
  await new Promise(resolve => setTimeout(resolve,
    Math.max(0, expiresAt + 500 - Date.now())));
  assert.ok(Date.now() > expiresAt);
  const second = await setup.openHost({authorization: ttl});
  const attached = await (await second.as('owner-token')).attach(
    execution.ref);
  await waitFor(async () => ['failed', 'cancelled'].includes(
    (await attached.status()).status));
  assert.equal(setup.writes().length, 0);
});

test('a reply lost after the org applied the write is unknown and never resent',
  async t => {
    // The second write is applied by the org, and its reply is lost.
    const setup = await readComputeEffectInstallation(t, {
      org: {loseReplyAfterApply: [2]}});
    const first = await setup.openHost();
    const execution = await heldForApproval(setup, first, 'rce-lost');
    assert.equal(setup.queries(), 1);
    await first.close();
    const second = await setup.openHost();
    await approveHeldSet(second, execution);
    await second.close();
    const {host: third, state} = await resumed(setup, execution);
    assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
    assert.equal(state.result_available, false);
    assert.equal(setup.queries(), 1);
    // Each row was sent once; both are applied in the org.
    assert.equal(setup.writes().length, 2);
    assert.deepEqual(setup.org.records(), expectedOrgAfterSuccess);
    await third.close();
    // A restart does not resend the unknown row.
    const fourth = await setup.openHost();
    const again = await (await fourth.as('owner-token')).attach(execution.ref);
    const reopenedState = await again.status();
    assert.equal(reopenedState.status, 'needs_reconciliation');
    assert.equal(reopenedState.result_available, false);
    assert.equal(setup.queries(), 1);
    assert.equal(setup.writes().length, 2);
    await fourth.close();
    const retainedObjects = await setup.heldObjects();
    const queries = setup.queries();
    await setup.damageHeld('upstream-dependency', 'altered');
    const fifth = await setup.openHost();
    const uncertain = await (await fifth.as('owner-token')).attach(execution.ref);
    assert.equal((await uncertain.status()).status, 'needs_reconciliation');
    assert.equal(setup.writes().length, 2);
    assert.equal(setup.queries(), queries);
    await fifth.close();
    assert.deepEqual(await setup.heldObjects(), retainedObjects,
      'corruption must not retire the holdings of an unknown write');
  });

test('a deferred source read is refused before any provider request',
  async t => {
    const sourceRead = 'delegate';
    const setup = await readComputeEffectInstallation(t, {sourceRead});
    const diagnostics: Diagnostics = [];
    const host = await setup.openHost({diagnostics});
    const client = await host.as('owner-token');
    const before = setup.org.seen.length;
    const submissionRef = await setup.persistSubmission(
      client.newSubmission({nonce: `rce-read-${sourceRead}`}));
    const refused = await submitReadComputeEffect(client, setup.program(),
      submissionRef).then(async execution => {
      const state = await waitFor(async () => {
        const current = await execution.status();
        return ['failed', 'cancelled'].includes(current.status)
          ? current : undefined;
      });
      return state.status;
    }, error => {
      if ((error as {code?: string}).code === 'ReadComputeEffectNotConnected') throw error;
      return (error as {code?: string}).code;
    });
    assert.ok(refused, sourceRead);
    // Nothing reached the org: no describe, query, target read or write.
    assert.equal(setup.org.seen.length, before, sourceRead);
    const reviewer = await host.as('reviewer-token');
    assert.deepEqual((await reviewer.checkpoints()).items, [], sourceRead);
    assert.equal(diagnostics.filter(event => event.name === 'effect_computation_completed').length, 0);
  });

for (const outcome of ['cancelled', 'rejected'] as const) {
  test(`an acquired Effect ${outcome} before dispatch retires its inputs after restart`, async t => {
    const setup = await readComputeEffectInstallation(t);
    const first = await setup.openHost();
    const originalObjects = await setup.heldObjects();
    const owner = await first.as('owner-token');
    const submissionRef = await setup.persistSubmission(owner.newSubmission({nonce: `rce-${outcome}`}));
    const execution = await submitReadComputeEffect(owner, setup.program(), submissionRef);
    await waitFor(async () => (await execution.status()).status === 'waiting_checkpoint');
    assert.notDeepEqual(await setup.heldObjects(), originalObjects);
    assert.equal(setup.queries(), 1);
    assert.equal(setup.writes().length, 0);
    const reviewerBefore = await first.as('reviewer-token');
    const [originalCheckpoint] = (await reviewerBefore.checkpoints()).items;
    await first.close();

    const second = await setup.openHost();
    const attached = await (await second.as('owner-token')).attach(execution.ref);
    const reviewer = await second.as('reviewer-token');
    const [checkpoint] = (await reviewer.checkpoints()).items;
    assert.equal(checkpoint.checkpointCid, originalCheckpoint.checkpointCid);
    const targetReads = setup.targetReads();
    if (outcome === 'cancelled') {
      assert.equal((await attached.cancel()).kind, 'accepted');
    } else {
      const answer = await reviewer.resolveCheckpoints([{checkpoint, decision: 'rejected'}],
        {signer: {...setup.signer, authorityScopeCid: execution.ref.authorityScopeCid}});
      assert.equal(answer.results[0].status, 'committed');
    }
    assert.equal((await attached.wait({signal: AbortSignal.timeout(10_000)})).status, 'cancelled');
    await second.close();
    assert.deepEqual(await setup.heldObjects(), originalObjects);
    assert.deepEqual(setup.effectCustodyCounts(), {capture: 0, source: 0, continuation: 0});

    const third = await setup.openHost();
    const reader = await third.as('owner-token');
    const original = await reader.lookupSubmission(submissionRef);
    assert.equal(original.kind, 'ready');
    assert.deepEqual(original.submissionRef, submissionRef);
    assert.deepEqual(original.admission.ref, execution.ref);
    const restored = await reader.attach(execution.ref);
    assert.deepEqual(restored.ref, execution.ref);
    const terminal = await restored.status();
    assert.equal(terminal.status, 'cancelled');
    assert.equal(terminal.result_available, false);
    assert.deepEqual((await (await third.as('reviewer-token')).checkpoints()).items, []);
    assert.equal(setup.queries(), 1);
    assert.equal(setup.targetReads(), targetReads);
    assert.equal(setup.writes().length, 0);
    await third.close();
  });
}

// Each durable role is damaged separately: the existing Effect input body,
// and the upstream dependency body the acquired Program adds (its acquired
// Stage Result). The Host must still start; only this Run is refused, before
// any write, without re-reading the Source to refill it.
test('a missing or altered durable Effect input or upstream dependency is refused before any write, never refilled',
  async t => {
    const probe = process.env.ACTQL_TEST_EFFECT_CALL_LOG;
    const computeCalls = probe === undefined ? undefined : async () =>
      (await readFile(probe, 'utf8')).split('\n').filter(event => event === 'compute').length;
    for (const role of ['effect-input', 'upstream-dependency'] as const) {
      for (const kind of ['missing', 'altered']) {
        const label = `${role} ${kind}`;
        await t.test(label, async t => {
          const beforeCompute = await computeCalls?.();
          const setup = await readComputeEffectInstallation(t);
          const first = await setup.openHost();
          const owner = await first.as('owner-token');
          const healthyRows = [{id: 'healthy-result'}];
          const healthy = await owner.startSource(JSON.stringify(effectProgram({}, healthyRows)), {
            format: 'json', submissionRef: await setup.persistSubmission(
              owner.newSubmission({nonce: `rce-healthy-${role}-${kind}`})),
          });
          assert.equal((await healthy.wait({signal: AbortSignal.timeout(10_000)})).status, 'succeeded', label);
          assert.deepEqual(await healthy.result('answer').all(), healthyRows, label);
          const preserved = await setup.heldObjects();
          const execution = await heldForApproval(setup, first,
            `rce-${role}-${kind}`);
          const submittedCompute = await computeCalls?.();
          if (beforeCompute !== undefined) assert.equal(submittedCompute, beforeCompute + 1, label);
          await first.close();
          const second = await setup.openHost();
          await approveHeldSet(second, execution);
          await second.close();
          const damaged = await setup.damageHeld(role, kind, preserved[role]);
          const queries = setup.queries();
          const {host, state} = await resumed(setup, execution);
          assert.equal(state.status, 'failed', `${label}: ${state.status}`);
          assert.equal(state.result_available, false, label);
          assert.equal(setup.queries(), queries, label);
          assert.equal(setup.writes().length, 0, label);
          assert.deepEqual(setup.org.records(), [
            {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1'},
            {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2'},
            {Id: 'a00000000000003', Name: 'record-3', External_Key__c: 'key-3'},
          ], label);
          const same = await (await host.as('owner-token')).attach(healthy.ref);
          assert.deepEqual(same.ref, healthy.ref, label);
          assert.equal((await same.status()).status, 'succeeded', label);
          assert.deepEqual(await same.result('answer').all(), healthyRows, label);
          await host.close();
          assert.deepEqual(await setup.heldObjects(), preserved, label);
          assert.deepEqual(setup.effectCustodyCounts(), {capture: 0, source: 0, continuation: 0}, label);
          await assert.rejects(readFile(damaged), {code: 'ENOENT'}, label);
          const reopened = await setup.openHost();
          const reader = await reopened.as('owner-token');
          const kept = await reader.attach(healthy.ref);
          assert.deepEqual(await kept.result('answer').all(), healthyRows, label);
          assert.equal((await (await reader.attach(execution.ref)).status()).status, 'failed', label);
          await reopened.close();
          assert.equal(setup.queries(), queries, label);
          assert.equal(setup.writes().length, 0, label);
          if (submittedCompute !== undefined) assert.equal(await computeCalls?.(), submittedCompute, label);
        });
      }
    }
  });

// --- Embedded Local: each step is its own process, so each is a restart ----

// Submit on Embedded; not being connected is reported as such.
async function embeddedHeld(steps: Awaited<ReturnType<Setup['embedded']>>) {
  const submitted = await steps('submit');
  if (submitted.notConnected) {
    throw Object.assign(new Error('ReadComputeEffectNotConnected: ' +
      'Embedded Local refuses the Program (ClientProgramUnsupported).'),
    {code: 'ReadComputeEffectNotConnected'});
  }
  assert.deepEqual(submitted, {held: true});
}

test('Embedded: previews, waits across restarts, writes once and publishes',
  async t => {
    const setup = await readComputeEffectInstallation(t);
    const steps = await setup.embedded('rce-embedded', setup.program());
    await embeddedHeld(steps);
    assert.equal(setup.queries(), 1);
    assert.equal(setup.writes().length, 0);
    assert.deepEqual(await steps('answer'), {answered: ['committed']});
    assert.equal(setup.writes().length, 0);
    const queries = setup.queries();
    const done = await steps('resume');
    assert.equal(done.status, 'succeeded', JSON.stringify(done));
    assert.deepEqual(byId(done.rows as readonly Record<string, unknown>[]), expectedUpdates);
    assert.deepEqual(setup.writes().map(write => [targetOf(write), write.body])
      .sort(), [
      ['a00000000000001', expectedBodies.a00000000000001],
      ['a00000000000003', expectedBodies.a00000000000003]]);
    assert.equal(setup.queries(), queries);
    assert.deepEqual(setup.org.records(), expectedOrgAfterSuccess);
    // A further restart writes nothing more.
    assert.equal((await steps('resume')).status, 'succeeded');
    assert.equal(setup.writes().length, 2);
  });

test('Embedded: a target changed after the Preview is refused before any write',
  async t => {
    const setup = await readComputeEffectInstallation(t);
    const steps = await setup.embedded('rce-embedded-stale', setup.program());
    await embeddedHeld(steps);
    setup.org.setRecord('a00000000000003', {Name: 'changed-after-preview'});
    assert.deepEqual(await steps('answer'), {answered: ['committed']});
    const done = await steps('resume');
    assert.equal(done.status, 'failed', JSON.stringify(done));
    assert.equal(setup.writes().length, 0);
  });
