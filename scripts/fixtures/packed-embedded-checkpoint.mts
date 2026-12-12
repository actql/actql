// Exercise the public preparation refusal using a current submission reference.
import assert from 'node:assert/strict';
import {appendFileSync, readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {checkpointObservationSchedule, checkpointObservationRecord, createCheckpointDispatchObserver,
  createCheckpointFaultObserver, closeCheckpointClient, checkpointFailureData} from './checkpoint-observation.mjs';
import {connect} from '@actql/node';
import {getSubmissionOutcome, type SubmissionOutcome} from '@actql/sdk';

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
authorization.observe = createCheckpointDispatchObserver(record);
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
  const database = new DatabaseSync(join(directory, 'checkpoints/journal/checkpoint-journal.sqlite3'), {readOnly: true});
  const requests = new DatabaseSync(join(directory, 'requests/client-requests.sqlite3'), {readOnly: true});
  try {
    for (const table of ['preparations', 'checkpoints', 'runs']) {
      assert.equal(database.prepare(`SELECT COUNT(*) AS n FROM ${table}`).get()!.n, 0);
    }
    assert.equal(requests.prepare('SELECT COUNT(*) AS n FROM client_requests').get()!.n, 0);
    assert.deepEqual(requests.prepare('SELECT phase FROM client_submitted_intents').all().map(row => row.phase), ['preparation_failed']);
  } finally {database.close(); requests.close();}
  assert.deepEqual((await client.checkpoints()).items, []);
  await closeClient('before-submission-reopen');
  client = await open();
  assert.deepEqual(await client.lookupSubmission(submissionRef), outcome);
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
    console.error('CHECKPOINT_OBSERVATIONS', JSON.stringify(observations));
  }
}
