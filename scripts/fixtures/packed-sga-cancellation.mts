// Runs unchanged in the clean installation. Only the installed SDK and Host
// check, admit and control the independent machine-input Graph Program.
import assert from 'node:assert/strict';
import {generateKeyPairSync, randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {resolve} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import {connect} from '@actql/node';
import type {AddressInfo} from 'node:net';
import type {NodeConnectionOptions} from "../../packages/node/index.d.ts";
import type {Client, Execution, SubmissionLookup} from '../../packages/sdk/index.mjs';
import {openInstalledRemoteHttpHost} from
  '@actql/local-node/http-host';

const source = await readFile('fixtures/graph-parallel.program.json',
  'utf8');
const deferred = () => {
  let resolve!: () => void;
  const promise = new Promise<void>(done => { resolve = done; });
  return {promise, resolve};
};

for (const mode of ['local', 'remote'] as const) {
  const entered = deferred();
  const release = deferred();
  const steps: string[] = [];
  const keys = generateKeyPairSync('ed25519');
  const reviewer = generateKeyPairSync('ed25519');
  const authorization = {
    accountConfiguration: JSON.stringify({
      version: 'actql-execution-account-config/0.1',
      account_id: `sga-cancel-${mode}`, entries: [{
        entry_id: 'run', principal: {all: true}, connection: {all: true},
        resource: {all: true}, operation: {any_of: ['read', 'write']},
        exclusions: [], outcome: 'allow',
      }],
    }),
    reviewers: [{keyId: 'sga-cancel-reviewer', reviewerId: 'reviewer',
      principalId: userInfo().username, publicKey: reviewer.publicKey.export({
        type: 'spki', format: 'pem'})}],
    reviewReaders: [userInfo().username],
    hostKey: {keyId: 'sga-cancel-host', privateKey: keys.privateKey.export({
      type: 'pkcs8', format: 'pem'})},
    async faultInjection(name: string) {
      steps.push(name);
      if (name === 'dispatch_reserved') {
        entered.resolve();
        await release.promise;
      }
    },
  };
  let host;
  let server: ReturnType<typeof createServer> | undefined;
  let client: Client | undefined;
  let submission: Promise<Execution> | undefined;
  try {
    const directory = resolve(`sga-cancel-${mode}-state`);
    let options: NodeConnectionOptions;
    if (mode === 'local') {
      options = {mode, owner: 'local', durability: 'durable',
        installation: {directory, authorization}};
    } else {
      host = await openInstalledRemoteHttpHost({directory, authorization,
        authenticate: header => header === 'Bearer sga-cancel-token'
          ? userInfo().username : undefined});
      server = createServer({key: await readFile('remote.key'),
        cert: await readFile('remote.crt')}, host.handler);
      await new Promise<void>(done => server!.listen(0, '127.0.0.1', done));
      options = {mode, durability: 'durable', token: 'sga-cancel-token',
        endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`};
    }
    client = await connect(options);
    const submissionRef = client.newSubmission({nonce: `sga-cancel-${mode}-${randomUUID()}`});
    submission = client.startSource(source, {format: 'json', submissionRef});
    // Record a rejection immediately, even if intake fails before the hook.
    const submitFailure = submission.then(() => new Promise(() => {}),
      error => { throw error; });
    await Promise.race([entered.promise, submitFailure,
      delay(30000, undefined, {ref: false}).then(() => {
        throw new Error('SgaCancellationBoundaryNotReached');
      })]);
    const lookup = await client.lookupSubmission(submissionRef) as Extract<SubmissionLookup, {kind: 'ready'}>;
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.submissionRef, submissionRef);
    const execution = await client.attach(lookup.admission.ref);
    const running = await execution.status();
    assert.equal(running.status, 'running');
    if (mode === 'remote') {
      const foreign = {...execution.ref, authorityScopeCid: `sha256:${'0'.repeat(64)}`};
      const refused = await fetch(new URL('actql/client/0.1/cancel', options.endpoint), {
        method: 'POST', headers: {'content-type': 'application/json', authorization: 'Bearer sga-cancel-token'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', runners: [], consentRefs: []},
          ref: foreign, cancelId: 'foreign-run-cancellation', expectedRevision: running.control!.revision,
          attemptRef: {operation: 'cancel', attemptId: 'foreign-invocation'}}),
      });
      assert.equal(refused.status, 403);
      assert.deepEqual(await refused.json(), {code: 'ClientConnectionDenied'});
      assert.deepEqual((await execution.status()).control, running.control);
    }
    const cancelled = await execution.cancel();
    assert.equal(cancelled.kind, 'accepted');
    assert.equal((await execution.status()).control!.cancellation_requested, true);
    release.resolve();
    const accepted = await submission;
    assert.deepEqual(accepted.ref, execution.ref);
    const terminal = await execution.wait({signal: AbortSignal.timeout(30000)});
    assert.equal(terminal.status, 'cancelled', JSON.stringify(terminal));
    assert.equal(terminal.control!.physical_stop, 'confirmed');
    assert.equal(terminal.result_available, false);
    // This access-controlled Host requires a committed publication index.
    // A pre-start cancellation has none, so lookup is denied without payload.
    await assert.rejects(execution.result('answer').all(),
      error => (error as {code?: string}).code === 'ResultAccessDenied');
    assert.deepEqual((await client.startSource(source,
      {format: 'json', submissionRef})).ref, execution.ref);
    assert.deepEqual((await client.lookupSubmission(submissionRef) as Extract<SubmissionLookup, {kind: 'ready'}>).admission.ref, execution.ref);
    assert.equal((await (await client.attach(execution.ref)).status()).status,
      'cancelled');
    if (mode === 'local') {
      // Closing the last in-process Client drains and closes its installed
      // Host. Reconnect reads the durable cancelled Run instead of dispatching.
      await client.close();
      client = await connect(options);
      assert.deepEqual((await client.lookupSubmission(submissionRef) as Extract<SubmissionLookup, {kind: 'ready'}>).admission.ref, execution.ref);
      const restored = await client.attach(execution.ref);
      assert.equal((await restored.status()).status, 'cancelled');
      assert.deepEqual((await client.startSource(source,
        {format: 'json', submissionRef})).ref, execution.ref);
    }
    assert.equal(steps.filter(name => name === 'dispatch_reserved').length, 1);
    assert.equal(steps.filter(name => name === 'physical_start_reserved').length,
      0);
    assert.equal(steps.filter(name => name === 'computed').length, 0);
    console.log(`packed ${mode} Graph Run cancellation before physical start passed`);
  } finally {
    release.resolve();
    await submission?.catch(() => {});
    await client?.close();
    if (server !== undefined) {
      server.closeAllConnections();
      await new Promise<Error | undefined>(done => server!.close(done));
    }
    await host?.close();
  }
}
