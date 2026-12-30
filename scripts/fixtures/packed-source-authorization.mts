import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import type {Client} from '@actql/sdk';
import type {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {readFile, stat, writeFile} from 'node:fs/promises';
import {userInfo} from 'node:os';
import {join, resolve} from 'node:path';
import {canonicalJson} from '@actql/sdk/host-port';
import {observePackedQueryJournal, readPackedAcceptedRuns} from './packed-query-journal.mjs';

const journal = observePackedQueryJournal();
const transport = process.argv[2];
assert(transport === 'local' || transport === 'https');
const directory = resolve('source-authorization-' + transport);
const accountPath = join(directory, 'source', 'account.json');
const principal = userInfo().username;
const connection = 'cli';
const realization = 'salesforce-acquired';
const program = await readFile('source-program.json', 'utf8');
const adoptedAccount = await readFile(accountPath);
const account = JSON.parse(adoptedAccount.toString('utf8')) as {
  entries: readonly {entry_id: string; operation: {any_of: readonly string[]}}[];
};
let currentAccount: Uint8Array = adoptedAccount;
function withoutGrants(...ids: string[]) {
  const entries = account.entries.filter(entry => !ids.includes(entry.entry_id));
  assert.equal(account.entries.length - entries.length, ids.length);
  return Buffer.from(canonicalJson({...account, entries}));
}
async function selectAccount(wire: Uint8Array) {
  // Local owns the adopted file original. HTTPS receives the operator's current bytes.
  if (transport === 'local') await writeFile(accountPath, wire);
  else currentAccount = wire;
}

let client: Client | undefined;
let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
let server: Server | undefined;
let connectionPrincipal = principal;
const submissionStatuses: number[] = [];
try {
  const {connect} = await import('@actql/node');
  const openLocal = (installationDirectory: string) => connect({
    mode: 'local', owner: 'local', durability: 'durable', installation: {directory: installationDirectory},
  });
  if (transport === 'local') {
    const unadmittedDirectory = directory + '-no-submit';
    const writes = journal.writeCount(unadmittedDirectory);
    // The Host cannot issue a submission epoch for this adopted Account.
    const opening = openLocal(unadmittedDirectory);
    try {
      await assert.rejects(opening, {code: 'ClientConnectionDenied'});
    } finally {
      await (await opening.catch(() => undefined))?.close();
    }
    assert.equal(journal.writeCount(unadmittedDirectory), writes);
    assert.equal(readPackedAcceptedRuns(unadmittedDirectory), 0);
    client = await openLocal(directory);
  } else {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    host = await openInstalledRemoteHttpHost({directory, authorization: {principal, connection, realization,
      currentAccount: identity => identity === principal ? currentAccount : undefined},
      authenticate: value => value === 'Bearer source-authorization' ? connectionPrincipal : undefined});
    const handle = host.handler;
    server = createServer({key: await readFile('org.key'), cert: await readFile('org.crt')}, (request, response) => {
      if (request.url?.endsWith('/submit-intent') || request.url?.endsWith('/submit-named-intent')) {
        response.once('finish', () => submissionStatuses.push(response.statusCode));
      }
      return handle(request, response);
    });
    const listener = server;
    await new Promise<void>(resolve => listener.listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', durability: 'durable', token: 'source-authorization',
      endpoint: 'https://127.0.0.1:' + (listener.address() as AddressInfo).port + '/'});
  }
  journal.counts(directory);
  const requestName = 'configured-source-auth';
  const {getSubmissionAttempt, getSubmissionOutcome} = await import('@actql/sdk');

  const unadmittedSubmission = client.newSubmission({nonce: 'unadmitted-configured-source'});
  await selectAccount(withoutGrants('publish', 'source-write'));
  const writesBeforeDenial = journal.writeCount(directory);
  const statusesBeforeDenial = submissionStatuses.length;
  await assert.rejects(client.run('SELECT', {format: 'sql',
    submissionRef: unadmittedSubmission}), error => {
    assert(error instanceof Error && 'code' in error);
    assert.equal(error.code, 'SubmissionUnknown');
    assert(error.cause instanceof Error && 'code' in error.cause);
    assert.equal(error.cause.code, transport === 'local' ? 'ClientHostFailure' : 'ACTQL_E_ACCOUNT_NO_MATCH');
    assert.equal(getSubmissionAttempt(error), undefined);
    assert.equal(getSubmissionOutcome(error), undefined);
    return true;
  });
  assert.equal(journal.writeCount(directory), writesBeforeDenial);
  assert.equal(journal.counts(directory).runs, 0);
  if (transport === 'https') assert.deepEqual(submissionStatuses.slice(statusesBeforeDenial), [403]);

  // The saved syntax refusal needs submit and its original read authority.
  // Local opens the Account adopted with those grants. HTTPS supplies them
  // through the current Account callback on its existing connection.
  const refusedDirectory = transport === 'local' ? directory + '-submit-only' : directory;
  if (transport === 'https') await selectAccount(await readFile(directory + '-submit-only.json'));
  const refusedClient = transport === 'local' ? await openLocal(refusedDirectory) : client;
  try {
    const rejectedSubmission = refusedClient.newSubmission({nonce: 'invalid-configured-source'});
    await assert.rejects(refusedClient.run('SELECT', {format: 'sql',
      submissionRef: rejectedSubmission}), error => {
      assert(error instanceof Error && 'code' in error);
      const cause = error.cause;
      const diagnostic = cause instanceof Error && 'code' in cause && typeof cause.code === 'string'
        ? `Host refused with ${cause.code}` : undefined;
      assert.equal(error.code, 'SubmissionNotAccepted', diagnostic);
      assert.equal(getSubmissionAttempt(error)?.kind, 'recorded');
      const outcome = getSubmissionOutcome(error);
      assert.equal(outcome?.kind, 'not_accepted');
      assert.equal(outcome.problem.code, 'ClientProgramInvalidInput');
      assert.deepEqual(outcome.submissionRef, rejectedSubmission);
      return true;
    });
    assert.equal(journal.counts(refusedDirectory).runs, 0);
  } finally {
    if (refusedClient !== client) await refusedClient.close();
  }
  await selectAccount(adoptedAccount);
  const run = await client.run(program, {format: 'json', requestId: requestName});
  const outcome = getSubmissionOutcome(run);
  assert.equal(outcome?.kind, 'ready');
  const {epoch, nonce} = outcome.submissionRef;
  const cid = (value: object) => 'sha256:' + createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const epochCid = cid({authority_scope_cid: epoch.authorityScopeCid, epoch_nonce: epoch.epochNonce,
    expires_at: epoch.expiresAt, not_before: epoch.notBefore, version: epoch.version});
  const requestId = cid({caller_nonce: nonce, epoch_cid: epochCid, version: 'actql-submission-identity/0.1'});
  const state = await run.wait();
  assert.equal(state.status, 'succeeded');
  const rows = await run.result('records').all();
  assert.equal(rows.length, 2);
  assert.ok(state.control);
  const expectedRevision = state.control.revision;
  const cancelId = 'configured-source-cancel';
  const attemptId = 'configured-source-cancel-attempt';

  const observed = await run.cancel({cancelId, attemptId, expectedRevision});
  assert.equal(observed.kind, 'already_satisfied');
  assert.equal(observed.cancellation.kind, 'already_terminal');
  const cancelRef = observed.cancellation.cancelRef;
  assert.equal((await client.cancelRequest(requestId)).kind, 'already_terminal');

  if (transport === 'local') {
    const originalFile = await stat(accountPath, {bigint: true});
    const writes = journal.writeCount(directory);
    await selectAccount(withoutGrants('run-read'));
    try {
      const changedFile = await stat(accountPath, {bigint: true});
      assert.equal(changedFile.dev, originalFile.dev);
      assert.equal(changedFile.ino, originalFile.ino);
      await assert.rejects(run.lookupCancellation(cancelRef), {code: 'ClientHostFailure', cancelRef});
      assert.equal(journal.writeCount(directory), writes);
    } finally {
      await selectAccount(adoptedAccount);
    }
    assert.deepEqual(await run.result('records').all(), rows);
    const restored = await run.status();
    assert.equal(restored.status, state.status);
    assert.deepEqual(restored.control, state.control);
  } else {
    await selectAccount(withoutGrants('run-read'));
  }
  assert.deepEqual(await run.lookupCancellation(cancelRef),
    {kind: 'found', cancellation: observed.cancellation});

  if (transport === 'https') {
    const foreignSubmission = client.newSubmission({nonce: 'foreign-configured-source'});
    const before = journal.transactionCount(directory);
    const beforeStatus = submissionStatuses.length;
    connectionPrincipal += '-different';
    await assert.rejects(client.run(program, {format: 'json',
      submissionRef: foreignSubmission}), error => {
      assert(error instanceof Error && 'code' in error);
      assert.equal(error.code, 'SubmissionUnknown');
      assert(error.cause instanceof Error && 'code' in error.cause);
      assert.equal(error.cause.code, 'ClientConnectionDenied');
      assert.equal(getSubmissionAttempt(error), undefined);
      return true;
    });
    assert.deepEqual(submissionStatuses.slice(beforeStatus), [403]);
    await assert.rejects(run.cancel({cancelId: 'foreign-cancel', expectedRevision}), error => {
      assert(error instanceof Error && 'code' in error);
      assert.equal(error.code, 'CancellationUnknown');
      assert(error.cause instanceof Error && 'code' in error.cause);
      assert.equal(error.cause.code, 'ClientConnectionDenied');
      return true;
    });
    await assert.rejects(client.cancelRequest(requestId), {code: 'ClientConnectionDenied'});
    await assert.rejects(run.lookupCancellation(cancelRef), {code: 'ClientConnectionDenied'});
    assert.equal(journal.transactionCount(directory) - before, 0);
  }
  console.log(JSON.stringify({transport, unadmittedSubmit: 'no_attempt', submit: 'not_accepted', cancel: observed.kind,
    cancelRequest: 'already_terminal', lookupCancellation: 'found',
    ...(transport === 'https' ? {foreignPrincipal: 'ClientConnectionDenied', rejectedTransactions: 0} : {})}));
} finally {
  try {
    await client?.close();
    if (server !== undefined) {
      server.closeAllConnections();
      const listener = server;
      await new Promise<void>(resolve => listener.close(() => resolve()));
    }
    await host?.close();
  } finally {journal.restore();}
}
