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
const cancel = grant('b-run-cancel', 'run', 'cancel');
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
const submissionStatuses: number[] = [];
try {
  await accounts(read, cancel, ...submit, result);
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
      authenticate: value => value === 'Bearer source-authorization' ? principal : undefined});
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
  const rejectedSubmission = client.newSubmission({nonce: 'deny-configured-source'});
  const requestName = 'configured-source-auth';
  const {getSubmissionAttempt, getSubmissionOutcome} = await import('@actql/sdk');
  function deniedWithoutAttempt(error: unknown) {
    assert(error instanceof Error && 'code' in error);
    assert.equal(error.code, 'SubmissionUnknown');
    assert(error.cause instanceof Error && 'code' in error.cause);
    assert.equal(error.cause.code, 'ClientConnectionDenied');
    assert.equal(getSubmissionAttempt(error), undefined);
    assert.equal(getSubmissionOutcome(error), undefined);
    return true;
  }
  await accounts(read, cancel, result);
  const beforeSubmit = journal.transactionCount(directory);
  await assert.rejects(client.startSource(program, {format: 'json',
    submissionRef: rejectedSubmission}), deniedWithoutAttempt);
  await assert.rejects(client.startSource(program, {format: 'json',
    requestId: requestName}), deniedWithoutAttempt);
  if (transport === 'https') assert.deepEqual(submissionStatuses, [403, 403]);
  const rejectedTransactions = journal.transactionCount(directory) - beforeSubmit;
  assert.equal(rejectedTransactions, 0);
  assert.equal(journal.counts(directory, true).runs, 0);
  await accounts(read, cancel, ...submit, result);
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

  await accounts(read, ...submit, result);
  const beforeCancel = journal.transactionCount(directory);
  const denied = await run.cancel({cancelId, attemptId, expectedRevision});
  assert.equal(denied.kind, 'refused');
  assert.equal(denied.reason, 'authorization');
  assert.equal(denied.guarantee, 'attempt_uncommitted_unconsumed');
  await assert.rejects(client.cancelRequest(requestId), {code: 'ClientRequestCancellationDenied', status: 403});
  assert.equal(journal.transactionCount(directory), beforeCancel);

  await accounts(read, cancel, ...submit, result);
  const allowed = await run.cancel({cancelId, attemptId, expectedRevision});
  assert.equal(allowed.kind, 'already_satisfied');
  assert.equal(allowed.cancellation.kind, 'already_terminal');
  const cancelRef = allowed.cancellation.cancelRef;
  assert.equal((await client.cancelRequest(requestId)).kind, 'already_terminal');

  await accounts(cancel, ...submit, result);
  const beforeLookup = journal.transactionCount(directory);
  await assert.rejects(run.lookupCancellation(cancelRef), {code: 'ClientCancellationDenied', status: 403});
  assert.equal(journal.transactionCount(directory), beforeLookup);
  await accounts(read, cancel, ...submit, result);
  assert.deepEqual(await run.lookupCancellation(cancelRef),
    {kind: 'found', cancellation: allowed.cancellation});
  console.log(JSON.stringify({rejectedTransactions, recordedAttempt: false,
    submit: 'ClientConnectionDenied', cancel: denied.reason, cancelRequest: 'ClientRequestCancellationDenied',
    lookupCancellation: 'ClientCancellationDenied', restored: {status: state.status, cancel: allowed.kind}}));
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
