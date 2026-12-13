// Exercise the public preparation refusal using a current submission reference.
import assert from 'node:assert/strict';
import {appendFileSync, readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {checkpointObservationSchedule, checkpointObservationRecord, createCheckpointDispatchObserver,
  createCheckpointFaultObserver, closeCheckpointClient, checkpointFailureData} from './checkpoint-observation.mjs';
import {observePackedQueryJournal} from './packed-query-journal.mjs';
import type {SubmissionOutcome} from '@actql/sdk';

const journal = observePackedQueryJournal();
const {connect} = await import('@actql/node');
const {getSubmissionOutcome} = await import('@actql/sdk');
const {localSqliteCombinedFormat} = await import(new URL(
  './adapters/store-local/local-sqlite-format.generated.mjs',
  import.meta.resolve('@actql/local-node')).href) as typeof import('../../adapters/store-local/local-sqlite-format.generated.mjs');

const authorization = JSON.parse(readFileSync('authorization.json', 'utf8'));
authorization.resumeAfterAnswer = false;
const schedule = checkpointObservationSchedule(authorization.leaseMs);
const observationPath = 'checkpoint-observations-unsupported.jsonl';
writeFileSync(observationPath, '', {flag: 'wx'});
const observations: Parameters<typeof checkpointObservationRecord>[0] = [];
const observationStarted = performance.now();
const record = (kind: string, data: object) => {
  const item = checkpointObservationRecord(observations, kind,
    {elapsedMs: performance.now() - observationStarted, ...data});
  if (item !== undefined) appendFileSync(observationPath, JSON.stringify(item) + '\n');
};
record('schedule', schedule);
const dispatchObserver = createCheckpointDispatchObserver(record);
let computes = 0;
authorization.observe = (name: string, detail: unknown) => {
  if (name === 'computed') computes++;
  dispatchObserver(name, detail);
};
authorization.faultInjection = createCheckpointFaultObserver(observations, record,
  name=>appendFileSync('embedded-events.log',`${name}\n`));
const directory = join(process.cwd(), 'epoch-state');
const open = () => connect({mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory, authorization}});
let client = await open();
const document = readFileSync('values.json', 'utf8');
const closedClients = new WeakSet();
const closeClient = (label: string) =>closeCheckpointClient(client,closedClients,record,label);
let primaryFailure, operationFailed = false;
try {
  const submissionRef = client.newSubmission({nonce: 'packed-new-epoch-values'});
  let outcome: SubmissionOutcome | undefined;
  await assert.rejects(client.startSource(document, {format: 'json', submissionRef}), error => {
    assert.equal((error as {code: string}).code, 'SubmissionPreparationFailed');
    outcome = getSubmissionOutcome(error);
    assert.equal(outcome!.kind, 'preparation_failed');
    assert.equal((outcome as Extract<SubmissionOutcome, {kind: 'preparation_failed'}>).problem.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
    assert.deepEqual(outcome!.submissionRef, submissionRef);
    return true;
  });
  assert.deepEqual(journal.databaseFiles(directory), {combined: 1, legacy: []});
  assert.deepEqual(journal.counts(directory, true), {runs: 0, dispatchReservations: 0, physicalReservations: 0});
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    assert.equal(database.prepare(`SELECT COUNT(*) AS n FROM actql_records
      WHERE namespace = 'client_checkpoint_id_index'`).get()!.n, 0);
    assert.deepEqual(database.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.phase') AS phase
      FROM actql_records WHERE namespace = 'client_submitted_intents'`).all().map(row => row.phase),
    ['preparation_failed']);
  } finally { database.close(); }
  assert.deepEqual((await client.checkpoints()).items, []);
  await closeClient('before-submission-reopen');
  client = await open();
  assert.deepEqual(await client.lookupSubmission(submissionRef), outcome);
  assert.deepEqual(journal.databaseFiles(directory), {combined: 1, legacy: []});
  assert.equal(computes, 0);
  assert.equal(observations.some(item => item.kind === 'first-physical_start_reserved'), false);
  console.log('unsupported');
} catch (error) {
  primaryFailure = error; operationFailed = true;
  record('operation-failed', checkpointFailureData(error));
  throw error;
} finally {
  try { await closeClient('final'); }
  catch (cleanup) {
    if (operationFailed) throw new AggregateError([primaryFailure, cleanup],
      'PackedCheckpointOperationAndCleanupFailed', {cause: primaryFailure});
    throw cleanup;
  } finally {
    journal.restore();
    console.error('CHECKPOINT_OBSERVATIONS', JSON.stringify(observations));
  }
}
