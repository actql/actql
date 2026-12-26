// Exercise the installed Host configuration entry, not a post-lowering edit.
import assert from 'node:assert/strict';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {mock} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect} from '../../packages/node/index.mjs';
import {openInstalledRemoteHttpHost} from '../../packages/local-node/http-host.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {observeHostSqlite} from './fixtures/host-sqlite-observation.mjs';

const {directory, entrance, accountFile, output, ref, submissionRef: originalSubmission,
  interruptAfterRows, originalAttemptId} = JSON.parse(process.argv[2]);
const hostDirectory = join(await realpath(directory), 'host');
const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
const combinedJournal = join(hostDirectory, stateDirectory, journalDatabaseFile);
const readAdmissions = observeHostSqlite({mock}, path => {
  assert.notEqual(path, join(hostDirectory, 'publication', 'delivery-attempts.sqlite3'));
  return path === combinedJournal;
});

// Read the Store's original START and grant use in one snapshot. A third row
// exposes an unexpected extra admission. No SDK lookup establishes these facts.
function savedAdmissions() {
  return readAdmissions((prepare, path) => {
    assert.equal(path, combinedJournal);
    assert.equal(prepare('PRAGMA application_id').get().application_id, localSqliteCombinedFormat.applicationId);
    // The combined write group stores the immutable streaming record as a
    // contract. The head can advance, but the original START and use remain.
    return prepare(`WITH deliveries AS (
      SELECT member.record_key AS attempt_key, CAST(member.body AS TEXT) AS attempt_cid,
        CAST(attempt.body AS TEXT) AS attempt_wire,
        json_extract(CAST(attempt.body AS TEXT), '$.run_definition_cid') AS run_cid,
        json_extract(CAST(attempt.body AS TEXT), '$.result_read_grant_cid') AS grant_cid
      FROM actql_records AS member
      LEFT JOIN actql_records AS attempt
        ON attempt.namespace = 'publication_contract' AND attempt.record_key = CAST(member.body AS TEXT)
      WHERE member.namespace = 'delivery_attempt'
    )
    SELECT d.attempt_cid, d.run_cid, d.grant_cid, d.attempt_wire, CAST(grant_record.body AS TEXT) AS grant_wire,
      CASE WHEN initial.record_key IS NOT NULL AND head.record_key IS NOT NULL AND evidence.record_key IS NOT NULL
        THEN 1 ELSE 0 END AS ready,
      initial.record_key AS initial_cid,
      CASE WHEN EXISTS (SELECT 1 FROM json_each(CAST(usage.body AS TEXT), '$.delivery_attempt_cids')
        WHERE value = d.attempt_cid) THEN json_array_length(CAST(usage.body AS TEXT), '$.delivery_attempt_cids') END AS uses
    FROM deliveries AS d
    LEFT JOIN actql_records AS grant_record
      ON grant_record.namespace = 'publication_contract' AND grant_record.record_key = d.grant_cid
    LEFT JOIN actql_records AS initial ON initial.namespace = 'publication_contract'
      AND json_extract(CAST(initial.body AS TEXT), '$.version') = 'actql-delivery-record/0.1'
      AND json_extract(CAST(initial.body AS TEXT), '$.delivery_attempt_cid') = d.attempt_cid
      AND json_extract(CAST(initial.body AS TEXT), '$.sequence') = 0
      AND json_extract(CAST(initial.body AS TEXT), '$.state') = 'streaming'
      AND json_extract(CAST(initial.body AS TEXT), '$.delivery_record_cid') = initial.record_key
    LEFT JOIN actql_records AS head
      ON head.namespace = 'delivery_record_head' AND head.record_key = d.attempt_cid
    LEFT JOIN actql_records AS evidence
      ON evidence.namespace = 'client_local_read_evidence' AND evidence.record_key = d.attempt_key
    LEFT JOIN actql_records AS usage
      ON usage.namespace = 'result_read_grant_usage' AND usage.record_key = d.grant_cid
      AND json_extract(CAST(usage.body AS TEXT), '$.use_count') =
        json_array_length(CAST(usage.body AS TEXT), '$.delivery_attempt_cids')
    ORDER BY d.attempt_cid LIMIT 3`).all();
  });
}
let starts = 0;
function observe(name) {
  if (name === 'physical_start_reserved') starts++;
}
let client, host, server;
const originalCAs = getCACertificates('default');
try {
  if (entrance === 'local') client = await connect({mode: 'local',
    installation: {directory: hostDirectory, authorization: {observe}}});
  else {
    const [ca, key, cert, account] = await Promise.all(
      ['ca.crt', 'resource.key', 'resource.crt'].map(name => readFile(join(directory, name)))
        .concat(readFile(accountFile)));
    setDefaultCACertificates([...originalCAs, ca.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({directory: hostDirectory,
      authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
        currentAccount: principal => principal === 'operator' ? account : undefined, observe}});
    server = createServer({key, cert}, host.handler);
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', token: 'fixture-token', endpoint: `https://127.0.0.1:${server.address().port}/`});
  }
  console.log('INSTALLED_READ_121_PHASE', 'connected');
  const program = JSON.parse(await readFile(new URL('./fixtures/read-121.program.json', import.meta.url), 'utf8'));
  const submissionRef = originalSubmission ?? client.newSubmission({nonce: 'installed-read-121'});
  if (originalSubmission === undefined) await writeFile(join(directory, 'submission-ref.json'),
    JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
  const run = ref === undefined ? await client.start(program, {submissionRef}) : await client.attach(ref);
  console.log('INSTALLED_READ_121_PHASE', 'submitted');
  const status = await run.wait({signal: AbortSignal.timeout(15000)});
  console.log('INSTALLED_READ_121_PHASE', 'terminal', status.status);
  const view = await run.observeOwners();
  assert.equal(view.ordering, 'owner_local');
  const owner = view.owners.find(entry => entry.owner === 'run');
  assert.equal(owner.kind, 'observed');
  assert.equal(owner.history.kind, 'not_provided');
  assert.equal(owner.snapshot.value.run_id, status.run_id);
  assert.equal(owner.snapshot.value.status, status.status);
  assert.deepEqual(view.revisionVector[0].owner, owner.ownerRef);
  const request = await client.lookupSubmission(submissionRef);
  console.log('INSTALLED_READ_121_PHASE', 'request-found');
  const result = run.result('answer');
  let originalFirst, originalSecond, lookupBefore, lookupAfter;
  if (originalAttemptId !== undefined) {
    lookupBefore = savedAdmissions();
    originalFirst = await result.deliveryAttempt(originalAttemptId);
    originalSecond = await result.deliveryAttempt(originalAttemptId);
    lookupAfter = savedAdmissions();
  }
  const description = await result.describe();
  console.log('INSTALLED_READ_121_PHASE', 'described');
  const reader = result.rows();
  const rows = [];
  for await (const row of reader) {
    rows.push(row);
    if (rows.length === interruptAfterRows) break;
  }
  console.log('INSTALLED_READ_121_PHASE', 'read', rows.length);
  const attempt = await result.deliveryAttempt(reader.attemptId);
  const originalAfterRead = originalAttemptId === undefined ? undefined :
    await result.deliveryAttempt(originalAttemptId);
  const admissions = savedAdmissions();
  const attempts = admissions.map(row => row.attempt_wire);
  const grants = admissions.map(row => JSON.parse(row.grant_wire));
  console.log('INSTALLED_READ_121_PHASE', 'receipt', attempt.record?.state);
  await writeFile(output, JSON.stringify({pid: process.pid, ref: run.ref, submissionRef, status, request,
    description, rows, attempt, readState: reader.state(), rowsYielded: reader.rowsYielded(), starts,
    originalFirst, originalSecond, originalAfterRead, lookupBefore, lookupAfter, admissions, attempts, grants}));
} catch (error) {
  console.log('INSTALLED_READ_121_FAILURE', error.code ?? error.name, error.message);
  throw error;
} finally {
  await client?.close();
  if (server) {server.closeAllConnections(); await new Promise(resolve => server.close(resolve));}
  await host?.close();
  setDefaultCACertificates(originalCAs);
  mock.restoreAll();
}
