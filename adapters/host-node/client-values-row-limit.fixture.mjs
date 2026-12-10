// Exercise the installed Host configuration entry, not a post-lowering edit.
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {userInfo} from 'node:os';
import {mock} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect} from '../../packages/sdk/index.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {connectEmbeddedLocal, openInstalledRemoteHttpHost} from './embedded-local.mjs';
import {observeHostSqlite} from './fixtures/host-sqlite-observation.mjs';
import {canonicalJson} from './local-account-config.mjs';

const {directory, entrance, output, ref, submissionRef: originalSubmission,
  interruptAfterRows, originalAttemptId} = JSON.parse(process.argv[2]);
const hostDirectory = join(await realpath(directory), 'host');
const legacyIndex = join(hostDirectory, 'publication', 'delivery-attempts.sqlite3');
const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
const combinedJournal = join(hostDirectory, stateDirectory, journalDatabaseFile);
const readAdmissions = observeHostSqlite({mock}, path => path === legacyIndex || path === combinedJournal);

// Read the Store's original START and grant use in one snapshot. A third row
// exposes an unexpected extra admission. No SDK lookup establishes these facts.
function savedAdmissions() {
  return readAdmissions((prepare, path) => {
    if (path === legacyIndex) {
      return prepare(`SELECT a.attempt_cid, a.run_cid, a.grant_cid,
        a.attempt_wire, a.grant_wire, a.ready, i.initial_cid, u.uses
        FROM attempts AS a LEFT JOIN initial_records AS i USING(attempt_cid)
        LEFT JOIN grant_uses AS u USING(grant_cid)
        ORDER BY a.attempt_cid LIMIT 3`).all();
    }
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
const keys = generateKeyPairSync('ed25519');
let computes = 0;
const authorization = {
  accountConfiguration: canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'read-row-capacity', entries: [{entry_id: 'owner-read', outcome: 'allow',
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
    console.log('INSTALLED_READ_121_OWNER', name, detail?.code ?? '', detail?.cause?.constructor?.name ?? '');
  },
};
const installation = {directory: join(directory, 'host'), authorization,
  ...(ref === undefined ? {valuesMaxRows: 121} : {})};
let client, host, server;
const originalCAs = getCACertificates('default');
try {
  if (entrance === 'local') client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation});
  else {
    const [key, cert] = await Promise.all(['host.key', 'host.crt'].map(name => readFile(join(directory, name))));
    setDefaultCACertificates([...originalCAs, cert.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({...installation, authenticate: () => userInfo().username});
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
    description, rows, attempt, readState: reader.state(), rowsYielded: reader.rowsYielded(), computes,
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
