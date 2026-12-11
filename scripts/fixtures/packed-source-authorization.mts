import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createServer, type Server} from 'node:https';
import type {AddressInfo} from 'node:net';
import type {Client} from '../../packages/sdk/index.mjs';
import {readFile, writeFile} from 'node:fs/promises';
import {userInfo} from 'node:os';
import {resolve} from 'node:path';
import {observePackedQueryJournal} from './packed-query-journal.mjs';

const journal = observePackedQueryJournal();
const transport = process.argv[2];
const directory = resolve('source-authorization-' + transport);
const accountConfig = directory + '-account.json';
const principal = userInfo().username;
const siteKey = 'source-authorization-site';
const program = await readFile('source-program.json', 'utf8');
const grant = (entry_id: string, resource: string, operation: string) => ({entry_id, outcome: 'allow', exclusions: [],
  principal: {any_of: [principal]}, connection: {any_of: [siteKey]},
  resource: {any_of: [resource]}, operation: {any_of: [operation]}});
const read = grant('a-run-read', 'run', 'read');
const submit = [grant('c-run-submit', 'run', 'submit'),
  grant('d-source-write', 'salesforce-acquired', 'write')];
const result = grant('e-result-read', 'result/records', 'read');
const accounts = (...entries: ReturnType<typeof grant>[]) => writeFile(accountConfig, JSON.stringify({
  version: 'actql-execution-account-config/0.1',
  account_id: 'packed-current-source-account', entries,
}, (_, value) => value && typeof value === 'object' && !Array.isArray(value)
  ? Object.fromEntries(Object.entries(value).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0))
  : value), {mode: 0o600});
const installation = {directory, sourceProfilePath: process.env.ACTQL_LOCAL_SOURCE_PROFILE,
  authorization: {accountConfig, siteKey}};

type RemoteHost = typeof import('../../packages/local-node/http-host.js').openInstalledRemoteHttpHost;
let client: Client | undefined;
let host: Awaited<ReturnType<RemoteHost>> | undefined;
let server: Server | undefined;
let connectionPrincipal = principal;
const submissionStatuses: number[] = [];
try {
  await accounts(read, ...submit, result);
  if (transport === 'local') {
    const moduleName = '@actql/local-node' as string;
    const {connect} = await import(moduleName) as typeof import('../../packages/local-node/index.js');
    client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation});
  } else {
    assert.equal(transport, 'https');
    const hostModule = '@actql/local-node/http-host' as string;
    const clientModule = '@actql/node' as string;
    const {openInstalledRemoteHttpHost} = await import(hostModule) as {openInstalledRemoteHttpHost: RemoteHost};
    const {connect} = await import(clientModule) as typeof import('../../packages/node/index.js');
    host = await openInstalledRemoteHttpHost({...installation,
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
  journal.counts(directory, true);
  const requestName = 'configured-source-auth';
  const {getSubmissionAttempt, getSubmissionOutcome} = await import('@actql/sdk');
  const rejectedSubmission = client.newSubmission({nonce: 'invalid-configured-source'});
  await accounts(read, result);
  await assert.rejects(client.startSource('SELECT', {format: 'sql',
    submissionRef: rejectedSubmission}), error => {
    assert(error instanceof Error && 'code' in error);
    assert.equal(error.code, 'SubmissionNotAccepted');
    assert.equal(getSubmissionAttempt(error)?.kind, 'recorded');
    const outcome = getSubmissionOutcome(error);
    assert.equal(outcome?.kind, 'not_accepted');
    assert.equal(outcome.problem.code, 'ClientProgramInvalidInput');
    assert.deepEqual(outcome.submissionRef, rejectedSubmission);
    return true;
  });
  assert.equal(journal.counts(directory, true).runs, 0);
  await accounts(read, ...submit, result);
  const run = await client.startSource(program, {format: 'json', requestId: requestName});
  const outcome = getSubmissionOutcome(run);
  assert.equal(outcome?.kind, 'ready');
  const {epoch, nonce} = outcome.submissionRef;
  const cid = (value: object) => 'sha256:' + createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const epochCid = cid({authority_scope_cid: epoch.authorityScopeCid, epoch_nonce: epoch.epochNonce,
    expires_at: epoch.expiresAt, not_before: epoch.notBefore, version: epoch.version});
  const requestId = cid({caller_nonce: nonce, epoch_cid: epochCid, version: 'actql-submission-identity/0.1'});
  const state = await run.wait();
  assert.equal(state.status, 'succeeded');
  assert.equal((await run.result('records').all()).length, 2);
  assert.ok(state.control);
  const expectedRevision = state.control.revision;
  const cancelId = 'configured-source-cancel';
  const attemptId = 'configured-source-cancel-attempt';

  const observed = await run.cancel({cancelId, attemptId, expectedRevision});
  assert.equal(observed.kind, 'already_satisfied');
  assert.equal(observed.cancellation.kind, 'already_terminal');
  const cancelRef = observed.cancellation.cancelRef;
  assert.equal((await client.cancelRequest(requestId)).kind, 'already_terminal');

  await accounts(...submit, result);
  assert.deepEqual(await run.lookupCancellation(cancelRef),
    {kind: 'found', cancellation: observed.cancellation});

  if (transport === 'https') {
    const foreignSubmission = client.newSubmission({nonce: 'foreign-configured-source'});
    const before = journal.transactionCount(directory);
    const beforeStatus = submissionStatuses.length;
    connectionPrincipal += '-different';
    await assert.rejects(client.startSource(program, {format: 'json',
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
  console.log(JSON.stringify({transport, submit: 'not_accepted', cancel: observed.kind,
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
