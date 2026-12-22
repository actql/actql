// Values-origin Salesforce record updates through the public Client on the
// installed Remote HTTPS Host, against the stateful local org. Every expected
// value (provider bodies, stored records, write counts and Run states) is
// written by hand from the org's stored records and the Program's rows;
// nothing is derived from ActQL output. These expectations are fixed before
// the update path moves to the common author interface and must hold, unchanged,
// after it.
import assert from 'node:assert/strict';
import {existsSync} from 'node:fs';
import {mkdir, readFile, rename, rm, symlink, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {observeLegacyModelDatabaseOpens} from '../../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {publishInstalledEffect} from '../../../host-node/installed-effect.mjs';
import {DatabaseSync} from 'node:sqlite';
import {failFirstCombinedJournalClose} from '../../../site-node/combined-journal-close.fixture.mjs';
import test, {type TestContext} from 'node:test';
import type {RunReference, RunState, SubmissionOutcome} from '../../../../packages/sdk/index.mjs';
import type {createInstalledHostShutdown} from '../../../host-node/installed-host-cleanup.mjs';
import {getSubmissionOutcome, signCheckpointAnswer} from '../../../../packages/sdk/index.mjs';
import {effectProgram} from './installed-salesforce-provider.fixture.mjs';
import {numberText} from './salesforce-effect-site.fixture.mjs';
import {approveHeldSet, readComputeEffectInstallation, signer, waitFor} from
  './read-compute-effect.fixture.mjs';

type Setup = Awaited<ReturnType<typeof readComputeEffectInstallation>>;
type Host = Awaited<ReturnType<Setup['openHost']>>;
type Run = {ref: RunReference};
type RecordedWrite = ReturnType<Setup['writes']>[number];
type CloseCounts = {attempts: number; failed: number};
type CleanupStatus = ReturnType<ReturnType<typeof createInstalledHostShutdown>['status']>;
type ShutdownError = {code: string; cleanupErrors: readonly {error: unknown}[];
  cleanupHandle: {status(): CleanupStatus; retry(): Promise<unknown>}};

const terminal = ['succeeded', 'failed', 'needs_reconciliation', 'cancelled'];
const targetOf = (write: RecordedWrite) => decodeURIComponent(write.path!.split('/').at(-1)!);

// Two stored records with a Number(15,2), a datetime and a text value.
const typedRecords = Object.freeze([
  {Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1',
    Amount__c: numberText('1.2345678E7'),
    Due_At__c: '2012-07-12T17:49:01.123+0000', Due_Date__c: null},
  {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2',
    Amount__c: null, Due_At__c: null, Due_Date__c: null}]);
const typedWrite = {resource: 'Test_Record__c', kind: 'update',
  fields: ['Amount__c', 'Due_At__c', 'Name']};
const typedOrg = {numberFields: true, temporalFields: true,
  patchFields: ['Amount__c', 'Due_At__c', 'Name']};
const typedSchema = (nameNullable = false) => ({
  id: {type: 'string', nullable: false},
  amount: {type: 'decimal', precision: 15, scale: 2, nullable: true},
  at: {type: 'timestamp', nullable: true},
  name: {type: 'string', nullable: nameNullable}});

const typedProgram = (setup: Setup, rows: Parameters<typeof effectProgram>[1], nameNullable?: boolean) => JSON.stringify(effectProgram({save:
  {update: {target: 'connector://crm-main/Test_Record__c',
    mapping: setup.mappingRef, from: {result: 'rows'}, id: 'id',
    set: {Amount__c: {field: 'amount'}, Due_At__c: {field: 'at'},
      Name: {field: 'name'}}}}}, rows, typedSchema(nameNullable)));

// The rows of a Name-only update.
const nameProgram = (setup: Setup, ids: readonly string[]) => JSON.stringify(effectProgram({save:
  {update: {target: 'connector://crm-main/Test_Record__c',
    mapping: setup.mappingRef, from: {result: 'rows'}, id: 'id',
    set: {Name: {field: 'id'}}}}}, ids.map(id => ({id}))));

for (const transport of ['Local', 'HTTPS'] as const) {
  for (const boundary of ['before admission', 'before first dispatch'] as const) {
    test(`${transport}: an expired Effect authorization refuses work ${boundary}`,
      {timeout: 20_000}, async t => {
        const setup = await readComputeEffectInstallation(t);
        const diagnostics: {name: string; detail: unknown}[] = [];
        const journalPath = join(setup.root, 'state', 'state', 'client.sqlite3');
        let issued = false, committed = false, expiresAt: number;
        if (boundary === 'before first dispatch') {
          const exec = DatabaseSync.prototype.exec;
          // Install before opening the Host, which captures its SQLite methods.
          t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
            const admittingRun = issued && !committed && sql === 'COMMIT' &&
              this.location('main') === journalPath &&
              this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_runs' LIMIT 1").get();
            const result = exec.call(this, sql);
            if (admittingRun) {
              committed = true;
              t.mock.timers.setTime(expiresAt);
            }
            return result;
          });
        }
        const client = transport === 'Local' ? await setup.openLocal()
          : await (await setup.openHost({diagnostics})).as('owner-token');
        assert.equal(existsSync(journalPath), true, 'the installed Host selected its combined Journal');
        const submissionRef = client.newSubmission({nonce: 'effect-authorization-expiry'});
        const program = nameProgram(setup, ['a00000000000001']);
        const signal = AbortSignal.timeout(10_000);
        const providerBefore = setup.org.seen.length;
        const issuedAt = Date.now();
        expiresAt = issuedAt + 24 * 60 * 60 * 1000;
        assert.ok(submissionRef.epoch.notBefore <= issuedAt &&
          expiresAt < submissionRef.epoch.expiresAt, 'the submission epoch stays current when the Effect grant expires');
        t.mock.timers.enable({apis: ['Date'], now: issuedAt});
        const iso = Date.prototype.toISOString;
        t.mock.method(Date.prototype, 'toISOString', function(this: Date) {
          const timestamp = iso.call(this);
          // Only the original grant's deadline advances the clock here.
          // The submission reference was issued before the clock was armed.
          if (!issued && this.getTime() === expiresAt) {
            issued = true;
            if (boundary === 'before admission') t.mock.timers.setTime(expiresAt);
          }
          return timestamp;
        });
        const submission = await client.startSource(program, {format: 'json', submissionRef, signal})
          .then(run => ({run, error: undefined}), error => ({run: undefined, error}));
        const final = submission.run === undefined ? undefined : await submission.run.wait({signal})
          .catch(error => ({error: {code: error.code, message: error.message}}));
        const providerRequests = setup.org.seen.slice(providerBefore);
        t.diagnostic(JSON.stringify({issued, committed, issuedAt, expiresAt, now: Date.now(),
          submission: submission.error === undefined ? 'accepted' : {
            code: submission.error.code, outcome: getSubmissionOutcome(submission.error)?.kind,
            message: submission.error.message},
          final, provider: providerRequests.map(({method, path}) => ({method, path})),
          dispatchFailures: diagnostics.filter(event => event.name === 'dispatch_failed')}));
        assert.equal(issued, true, 'the original Effect grant was issued');
        assert.equal(Date.now(), expiresAt);
        assert.deepEqual(providerRequests, [], 'an expired grant must start no provider work');
        if (boundary === 'before admission') {
          const database = new DatabaseSync(journalPath, {readOnly: true});
          try {
            assert.equal(database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'")
              .get()?.n, 0, 'an expired grant must not admit a Run');
          } finally {database.close();}
          assert.equal(submission.error?.code, 'SubmissionPreparationFailed');
          const outcome = getSubmissionOutcome(submission.error);
          assert.equal(outcome?.kind, 'preparation_failed');
          assert.equal(outcome.problem.code, 'ClientEffectRunExpired');
        } else {
          assert.equal(committed, true, 'the original Run committed before expiry');
          assert.ok(submission.run, 'the original Run remains identifiable after expiry');
          assert.ok(final && 'status' in final, 'the admitted Run must report its terminal refusal');
          assert.equal(final.status, 'failed');
          assert.equal(final.control?.physical_stop, 'confirmed');
          assert.equal(final.terminal_error?.code, 'ACTQL_E_EFFECT_RUN_EXPIRED');
        }
      });
  }
}

async function submit(setup: Setup, host: Host, program: string, requestId: string) {
  const client = await host.as('owner-token');
  const execution = await client.startSource(program, {format: 'json',
    submissionRef: client.newSubmission({nonce: requestId})});
  const state = await waitFor(async () => {
    const current = await execution.status();
    return current.status === 'waiting_checkpoint' ||
      terminal.includes(current.status) ? current : undefined;
  });
  return {execution, state};
}

// Approve from a separate Host that is closed before anything else happens.
async function approveStopped(setup: Setup, first: Host, execution: Run) {
  await first.close();
  const reviewer = await setup.openHost();
  await approveHeldSet(reviewer, execution);
  await reviewer.close();
}

async function resumed(setup: Setup, execution: Run) {
  const host = await setup.openHost();
  const attached = await (await host.as('owner-token')).attach(execution.ref);
  const state = await waitFor(async () => {
    const current = await attached.status();
    return terminal.includes(current.status) ? current : undefined;
  });
  return {host, attached, state};
}

test('configured Salesforce Host admits only its unused installation shell', async t => {
  const setup = await readComputeEffectInstallation(t);
  const directory = join(setup.root, 'state');
  const publication = join(directory, 'publication');
  const index = join(publication, 'delivery-attempts.sqlite3');
  await assert.rejects(readFile(index), {code: 'ENOENT'});
  const declaration = join(setup.root, 'effect-publication.json');
  const publish = () => publishInstalledEffect({directory,
    effectProfilePath: join(setup.root, 'effect-profile.json'),
    resolveEffectSecret: async () => 'test-only-secret'});
  async function open() {
    const host = await setup.openHost();
    await host.close();
  }
  async function assertRefused(primaryCode = 'LocalAccountJournalOriginalUnavailable',
      operation: () => Promise<unknown> = open) {
    const original = await readFile(declaration);
    const initialRequests = setup.org.seen.length;
    await assert.rejects(operation(), error => {
      const issue = error as {code?: string; primaryFailure?: {code?: string}};
      assert.equal(issue.code, 'InstalledHostInitializationFailed');
      assert.equal(issue.primaryFailure?.code, primaryCode);
      return true;
    });
    assert.equal(setup.org.seen.length, initialRequests);
    assert.deepEqual(await readFile(declaration), original);
    await assert.rejects(readFile(join(directory, 'state', 'client.sqlite3')), {code: 'ENOENT'});
  }
  const foreign = join(directory, 'unselected.json');
  await writeFile(foreign, '{}');
  await assertRefused();
  await rm(foreign);
  const displaced = join(setup.root, 'publication-original');
  await rename(publication, displaced);
  await symlink(displaced, publication, 'dir');
  await assertRefused('UnknownPublicationStoreFormat');
  await rm(publication);
  await rename(displaced, publication);
  const objects = join(publication, 'objects');
  const displacedObjects = join(setup.root, 'objects-original');
  await mkdir(displacedObjects);
  await symlink(displacedObjects, objects, 'dir');
  await assertRefused();
  await rm(objects);
  const foreignObject = join(publication, 'retained');
  await writeFile(foreignObject, 'retained');
  await assertRefused();
  assert.equal(await readFile(foreignObject, 'utf8'), 'retained');
  await rm(foreignObject);

  const requests = join(directory, 'requests');
  await mkdir(requests);
  await assertRefused('LegacyHostRootFormat');
  await assertRefused('LegacyHostRootFormat', publish);
  await rm(requests, {recursive: true});

  // A delivery index is evidence of the retired layout even without its old
  // initialization marker. Preserve it and fail before a Run can be created.
  await writeFile(index, 'original delivery index');
  await assertRefused('LegacyHostRootFormat');
  assert.equal(await readFile(index, 'utf8'), 'original delivery index');
  await rm(index);

  const published = await publish() as {mappings: readonly {mappingRef: string}[]};
  assert.equal(published.mappings[0].mappingRef, setup.mappingRef);
  await assert.rejects(readFile(join(directory, 'state', 'client.sqlite3')), {code: 'ENOENT'});
  await open();
  assert.equal(existsSync(join(directory, 'state', 'client.sqlite3')), true);
  await assert.rejects(readFile(index), {code: 'ENOENT'});
});

test('a published Salesforce installation sends immediately without opening legacy databases', async t => {
  const setup = await readComputeEffectInstallation(t, {effect: 'allow'});
  const journal = join(setup.root, 'state', 'state', 'client.sqlite3');
  const verifyOpens = observeLegacyModelDatabaseOpens(journal);
  t.after(verifyOpens);
  const first = await setup.openHost();
  const id = 'a00000000000001';
  const {execution, state} = await submit(setup, first, nameProgram(setup, [id]), 'published-immediate-update');
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.deepEqual(setup.writes().map(write => [write.method, targetOf(write)]), [['PATCH', id]]);
  await first.close();

  const reopened = await setup.openHost();
  const same = await (await reopened.as('owner-token')).attach(execution.ref);
  assert.deepEqual(same.ref, execution.ref);
  assert.equal((await same.status()).status, 'succeeded');
  assert.equal(setup.writes().length, 1);
  await reopened.close();
});

test('typed values and nulls are held, approved across restarts and written once as approved',
  async t => {
    const setup = await readComputeEffectInstallation(t, {
      records: typedRecords, writes: [typedWrite], org: typedOrg});
    const first = await setup.openHost();
    const {execution, state} = await submit(setup, first, typedProgram(setup, [
      {id: 'a00000000000001', amount: '12.50',
        at: '2024-06-01T09:30:00.000Z', name: 'one'},
      {id: 'a00000000000002', amount: null, at: null, name: 'two'}]),
    'update-typed');
    assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(state));
    // Held: nothing is written before approval.
    assert.equal(setup.writes().length, 0);
    await approveStopped(setup, first, execution);
    assert.equal(setup.writes().length, 0);
    const {host: third, state: done} = await resumed(setup, execution);
    assert.equal(done.status, 'succeeded', JSON.stringify(done));
    // Exactly one PATCH per row: the decimal keeps its approved digits, the
    // datetime is sent as approved, and a null is sent as JSON null.
    assert.deepEqual(setup.writes().map(write =>
      [write.method, targetOf(write), write.body]).sort(), [
      ['PATCH', 'a00000000000001',
        '{"Amount__c":12.50,"Due_At__c":"2024-06-01T09:30:00.000Z","Name":"one"}'],
      ['PATCH', 'a00000000000002',
        '{"Amount__c":null,"Due_At__c":null,"Name":"two"}'],
    ]);
    assert.deepEqual(setup.org.records()!.map(record =>
      [record.Id, record.Name, record.Due_At__c]), [
      ['a00000000000001', 'one', '2024-06-01T09:30:00.000Z'],
      ['a00000000000002', 'two', null]]);
    await third.close();
    // A further restart writes nothing more.
    const fourth = await setup.openHost();
    const again = await (await fourth.as('owner-token')).attach(execution.ref);
    assert.equal((await again.status()).status, 'succeeded');
    assert.equal(setup.writes().length, 2);
  });

test('a nullable source for a non-nullable field is refused at submission',
  async t => {
    const setup = await readComputeEffectInstallation(t, {
      records: typedRecords, writes: [typedWrite], org: typedOrg});
    const host = await setup.openHost();
    const client = await host.as('owner-token');
    await assert.rejects(client.startSource(typedProgram(setup, [
      {id: 'a00000000000001', amount: '1.00',
        at: '2024-06-01T09:30:00.000Z', name: null}], true),
    {format: 'json', submissionRef: client.newSubmission({nonce: 'update-null-name'})}),
    error => {
      assert.equal((error as {code?: string}).code, 'SubmissionNotAccepted');
      assert.deepEqual((getSubmissionOutcome(error) as Extract<SubmissionOutcome, {kind: 'not_accepted'}>).problem,
        {code: 'ClientProgramRejected', classification: 'operation_failed'});
      return true;
    });
    assert.equal(setup.writes().length, 0);
  });

test('a rejected write fails the Set and halts the rows after it',
  async t => {
    const setup = await readComputeEffectInstallation(t,
      {org: {rejectWrites: [1]}});
    const first = await setup.openHost();
    const {execution} = await submit(setup, first, nameProgram(setup,
      ['a00000000000001', 'a00000000000003']), 'update-rejected');
    await approveStopped(setup, first, execution);
    const {state} = await resumed(setup, execution);
    assert.equal(state.status, 'failed', JSON.stringify(state));
    // The first row was sent and rejected; halt sends nothing after it.
    assert.equal(setup.writes().length, 1);
    assert.deepEqual(setup.org.records()!.map(record => record.Name),
      ['record-1', 'record-2', 'record-3']);
  });

test('a server error after the send is unknown and never resent',
  async t => {
    const setup = await readComputeEffectInstallation(t, {org: {writeReplies: {
      1: {status: 500, body: [{errorCode: 'SERVER_UNAVAILABLE',
        message: 'unavailable'}]}}}});
    const first = await setup.openHost();
    const {execution} = await submit(setup, first, nameProgram(setup,
      ['a00000000000001']), 'update-server-error');
    await approveStopped(setup, first, execution);
    const {host: second, state} = await resumed(setup, execution);
    assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
    assert.equal(setup.writes().length, 1);
    await second.close();
    const third = await setup.openHost();
    const again = await (await third.as('owner-token')).attach(execution.ref);
    assert.equal((await stopped(again)).status, 'needs_reconciliation');
    assert.equal(setup.writes().length, 1);
  });

test('a reply lost after the org applied the update is unknown and never resent',
  async t => {
    const setup = await readComputeEffectInstallation(t,
      {org: {loseReplyAfterApply: [1]}});
    const first = await setup.openHost();
    const {execution} = await submit(setup, first, nameProgram(setup,
      ['a00000000000001']), 'update-lost-reply');
    await approveStopped(setup, first, execution);
    const {host: second, state} = await resumed(setup, execution);
    assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
    // Applied at the org, sent exactly once.
    assert.equal(setup.org.records()![0]!.Name, 'a00000000000001');
    assert.equal(setup.writes().length, 1);
    await second.close();
    const third = await setup.openHost();
    const again = await (await third.as('owner-token')).attach(execution.ref);
    assert.equal((await waitFor(async () => {
      const current = await again.status();
      return terminal.includes(current.status) ? current : undefined;
    })).status, 'needs_reconciliation');
    assert.equal(setup.writes().length, 1);
  });

// Wait until the Run's physical work and its cleanup are confirmed stopped.
const stopped = (attached: {status(): Promise<RunState>}) => waitFor(async () => {
  const current = await attached.status();
  return current.control?.physical_stop === 'confirmed' ? current : undefined;
});

// The first close of a journal of `module` fails; every close is counted.
function failFirstClose(t: TestContext, module: string) {
  const original = DatabaseSync.prototype.close;
  const injected = new Error('InjectedJournalCloseFailure');
  const counts: CloseCounts = {attempts: 0, failed: 0};
  DatabaseSync.prototype.close = function () {
    if (new Error().stack!.includes(module)) {
      counts.attempts++;
      if (counts.failed === 0) {
        counts.failed++;
        throw injected;
      }
    }
    return original.call(this);
  };
  const restore = () => { DatabaseSync.prototype.close = original; };
  t.after(restore);
  return {injected, counts, restore};
}

// The installed Host's cleanup: a journal close that fails while the Host
// shuts down keeps the release pending, with its original error, and the
// Host's cleanup handle retries it without any provider I/O. The public Run
// state is checked separately from the internal release.
test('a failed journal close at Host shutdown is retried without provider I/O',
  async t => {
    const setup = await readComputeEffectInstallation(t);
    const first = await setup.openHost();
    const {execution} = await submit(setup, first, nameProgram(setup,
      ['a00000000000001']), 'update-cleanup');
    await approveStopped(setup, first, execution);
    const {host, attached} = await resumed(setup, execution);
    await stopped(attached);
    const seen = setup.org.seen.length;
    const fault = failFirstClose(t, 'sqlite-credential-journal.mjs');
    let pending: ShutdownError | undefined;
    await assert.rejects(host.close(), error => {
      const shutdown = error as ShutdownError;
      pending = shutdown;
      assert.equal(shutdown.code, 'InstalledHostCleanupPending');
      assert.ok(shutdown.cleanupErrors.some(item =>
        item.error === fault.injected));
      assert.ok(shutdown.cleanupHandle.status().pending.length > 0);
      return true;
    });
    // Internal release: the same handle's retry completes it.
    await pending!.cleanupHandle.retry();
    assert.deepEqual(pending!.cleanupHandle.status().pending, []);
    fault.restore();
    assert.equal(setup.org.seen.length, seen);
    // Public state: the Run stays succeeded with its one write.
    const after = await setup.openHost();
    const again = await (await after.as('owner-token')).attach(execution.ref);
    assert.equal((await again.status()).status, 'succeeded');
    assert.equal(setup.writes().length, 1);
  });

test('a failed close of the combined Journal after recovery is retried by the HTTPS Host',
  async t => {
    const setup = await readComputeEffectInstallation(t);
    const first = await setup.openHost();
    const {execution} = await submit(setup, first, nameProgram(setup,
      ['a00000000000001']), 'update-ledger-cleanup');
    await approveStopped(setup, first, execution);
    const fault = failFirstCombinedJournalClose(join(setup.root, 'state'), t.mock);
    const {host, attached, state} = await resumed(setup, execution);
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    await stopped(attached);
    assert.equal(setup.writes().length, 1);
    const seen = setup.org.seen.length;
    fault.arm();
    let cleanup: ShutdownError['cleanupHandle'] | undefined;
    await assert.rejects(host.close(), error => {
      const shutdown = error as ShutdownError;
      assert.equal(shutdown.code, 'InstalledHostCleanupPending');
      cleanup = shutdown.cleanupHandle;
      return true;
    });
    fault.assertPending();
    await cleanup!.retry();
    fault.assertClosed();
    assert.deepEqual(cleanup!.status().pending, []);
    assert.equal(setup.org.seen.length, seen);
    const after = await setup.openHost();
    const again = await (await after.as('owner-token')).attach(execution.ref);
    assert.equal((await again.status()).status, 'succeeded');
    assert.equal(setup.writes().length, 1);
  });

// --- Embedded Local: each step is its own process, so each is a restart ----

test('Local: held across restarts, approved, written once and never again',
  async t => {
    const setup = await readComputeEffectInstallation(t);
    const steps = await setup.embedded('update-local-once',
      nameProgram(setup, ['a00000000000001']), {resultName: 'answer'});
    assert.deepEqual(await steps('submit'), {held: true});
    assert.equal(setup.writes().length, 0);
    assert.deepEqual(await steps('answer'), {answered: ['committed']});
    assert.equal(setup.writes().length, 0);
    const done = await steps('resume');
    assert.equal(done.status, 'succeeded', JSON.stringify(done));
    assert.deepEqual(setup.writes().map(write => [targetOf(write),
      write.body]), [['a00000000000001', '{"Name":"a00000000000001"}']]);
    assert.equal((await steps('resume')).status, 'succeeded');
    assert.equal(setup.writes().length, 1);
  });

test('Local: a reply lost after the org applied the update stays unknown and is never resent',
  async t => {
    const setup = await readComputeEffectInstallation(t,
      {org: {loseReplyAfterApply: [1]}});
    const steps = await setup.embedded('update-local-lost',
      nameProgram(setup, ['a00000000000001']), {resultName: 'answer'});
    assert.deepEqual(await steps('submit'), {held: true});
    assert.deepEqual(await steps('answer'), {answered: ['committed']});
    assert.equal((await steps('resume')).status, 'needs_reconciliation');
    assert.equal(setup.org.records()![0]!.Name, 'a00000000000001');
    assert.equal(setup.writes().length, 1);
    assert.equal((await steps('resume')).status, 'needs_reconciliation');
    assert.equal(setup.writes().length, 1);
  });

test('Local: a rejected write fails the Set and halts the rows after it',
  async t => {
    const setup = await readComputeEffectInstallation(t,
      {org: {rejectWrites: [1]}});
    const steps = await setup.embedded('update-local-rejected',
      nameProgram(setup, ['a00000000000001', 'a00000000000003']),
      {resultName: 'answer'});
    assert.deepEqual(await steps('submit'), {held: true});
    assert.deepEqual(await steps('answer'), {answered: ['committed']});
    assert.equal((await steps('resume')).status, 'failed');
    assert.equal(setup.writes().length, 1);
  });

test('Local: a failed close of the combined Journal after recovery is retried by the client',
  async t => {
    const setup = await readComputeEffectInstallation(t);
    const steps = await setup.embedded('update-local-ledger-cleanup',
      nameProgram(setup, ['a00000000000001']),
      {resultName: 'answer', failCombinedClose: true});
    assert.deepEqual(await steps('submit'), {held: true});
    assert.deepEqual(await steps('answer'), {answered: ['committed']});
    const done = await steps('resume');
    // Public state: settled, written once.
    assert.equal(done.status, 'succeeded', JSON.stringify(done));
    assert.equal(setup.writes().length, 1);
    assert.equal(done.retriedSameJournalClose, true);
    const after = await steps('resume');
    assert.equal(after.status, 'succeeded');
    assert.deepEqual(after.rows, done.rows);
    assert.equal(setup.writes().length, 1);
  });

test('configured Salesforce Effect refuses a signed answer missing a required claim', async t => {
  const setup = await readComputeEffectInstallation(t);
  const requirements = ['effect_scope_approved', 'partial_application_accepted'];
  const open = () => setup.openHost({authorization: {effectRequiredClaims: requirements}});
  const first = await open();
  const {execution, state} = await submit(setup, first, nameProgram(setup,
    ['a00000000000001']), 'update-required-claims');
  assert.equal(state.status, 'waiting_checkpoint');
  assert.equal(setup.writes().length, 0);
  await first.close();

  const answers = await open();
  const reviewer = await answers.as('reviewer-token');
  const [checkpoint] = (await reviewer.checkpoints()).items;
  assert.equal(checkpoint?.kind, 'effect_set');
  assert.deepEqual(checkpoint.requirements, requirements);
  const signed = await signCheckpointAnswer({...checkpoint, requirements: ['effect_scope_approved']},
    'approved', {...signer, authorityScopeCid: execution.ref.authorityScopeCid});
  const refused = (await reviewer.resolveCheckpoints([signed])).results[0];
  t.diagnostic(JSON.stringify({answered: refused.status,
    reason: 'reason' in refused ? refused.reason : undefined, sendsBeforeApproval: setup.writes().length}));
  assert.equal(refused.status, 'invalid');
  assert.equal(refused.reason, 'InvalidResolution');
  assert.equal(setup.writes().length, 0);
  assert.equal((await reviewer.checkpoints()).items[0].checkpointCid, checkpoint.checkpointCid);
  await approveHeldSet(answers, execution);
  assert.equal(setup.writes().length, 0);
  await answers.close();

  const cold = await open();
  const attached = await (await cold.as('owner-token')).attach(execution.ref);
  const done = await waitFor(async () => {
    const observed = await attached.status();
    return terminal.includes(observed.status) ? observed : undefined;
  });
  assert.equal(done.status, 'succeeded', JSON.stringify(done));
  assert.equal(setup.writes().length, 1);
  const root = join(setup.root, 'state');
  const combined = existsSync(join(root, 'state', 'client.sqlite3'));
  const legacy = existsSync(join(root, 'checkpoints', 'journal', 'checkpoint-journal.sqlite3'));
  t.diagnostic(JSON.stringify({run: done.status, sendsAfterApproval: setup.writes().length,
    combined, legacy}));
  assert.equal(combined, true);
  assert.equal(legacy, false);
});

test('installed Salesforce Host refuses unknown Effect claims before opening a Run journal', async t => {
  const setup = await readComputeEffectInstallation(t);
  const seen = setup.org.seen.length;
  await assert.rejects(setup.openHost({authorization: {effectRequiredClaims: ['unknown_claim']}}), error => {
    const issue = error as {code?: string; primaryFailure?: {code?: string}};
    assert.equal(issue.code, 'InstalledHostInitializationFailed');
    assert.equal(issue.primaryFailure?.code, 'InvalidEffectApprovalClaims');
    return true;
  });
  assert.equal(setup.org.seen.length, seen);
  assert.equal(existsSync(join(setup.root, 'state', 'state', 'client.sqlite3')), false);
});
