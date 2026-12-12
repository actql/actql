import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {access, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {tmpdir, userInfo} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {promisify} from 'node:util';
import {connect, type Client, type Execution, type RunReference} from '../../packages/sdk/index.mjs';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {connectEmbeddedLocal, openInstalledRemoteHttpHost} from './embedded-local.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

const connection = {mode: 'remote', owner: 'remote', runners: [], consentRefs: []};
const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
const authorization = {accountConfiguration: JSON.stringify({
  version: 'actql-execution-account-config/0.1', account_id: 'combined-public-control',
  entries: [{entry_id: 'allow', outcome: 'allow', principal: {all: true},
    connection: {all: true}, resource: {all: true}, operation: {any_of: ['read', 'write']}, exclusions: []}],
})};
const execFileAsync = promisify(execFile);

function controlScratch(t: TestContext) {
  return createOwnedScratch({parent: tmpdir(), prefix: 'combined-public-control-', label: t.name});
}

async function installed(t: TestContext, mode: 'local' | 'remote', beforeDispatch?: (ref: RunReference) => unknown,
  scratch?: Awaited<ReturnType<typeof controlScratch>>) {
  scratch ??= await controlScratch(t);
  const directory = join(scratch.path, 'host');
  if (mode === 'local') {
    const client = await connectEmbeddedLocal({mode, owner: mode, installation: {directory}});
    t.after(() => client.close());
    return {client, directory, passed: () => scratch.passed()};
  }
  const certificates = await fixtureCertificates(scratch.path);
  const trust = getCACertificates('default');
  setDefaultCACertificates([...trust, certificates.ca.toString('utf8')]);
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  let client: Client | undefined;
  t.after(async () => {
    try {
      await client?.close();
    } finally {
      if (server) {
        server.closeAllConnections();
        await new Promise<void>(resolve => server!.close(() => resolve()));
      }
      try {await host?.close();} finally {setDefaultCACertificates(trust);}
    }
  });
  host = await openInstalledRemoteHttpHost({directory, authorization, beforeDispatch,
    authenticate: header => {
      if (header === 'Bearer combined-control') return userInfo().username;
      if (header === 'Bearer another-control-principal') return 'another-control-principal';
      return undefined;
    }});
  server = createServer({key: certificates.key, cert: certificates.cert}, host.handler);
  await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  assert.ok(address !== null && typeof address === 'object');
  const endpoint = `https://127.0.0.1:${address.port}/`;
  client = await connect({mode, endpoint, token: 'combined-control'});
  return {client, directory, endpoint, passed: () => scratch.passed()};
}

async function requireCombined(directory: string) {
  await access(join(directory, 'state/client.sqlite3'));
  await assert.rejects(access(join(directory, 'requests/client-requests.sqlite3')), {code: 'ENOENT'});
}

async function stoppedRun(run: Execution) {
  const signal = AbortSignal.timeout(10_000);
  assert.equal((await run.wait({signal})).status, 'succeeded');
  for (;;) {
    const state = await run.status({signal});
    if (state.control?.physical_stop === 'confirmed') return state;
    await delay(10, undefined, {signal});
  }
}

for (const mode of ['local', 'remote'] as const) {
  test(`${mode}: combined wait holds the same revision until its deadline`, async t => {
    const fixture = await installed(t, mode);
    const run = await fixture.client.start(program);
    const state = await stoppedRun(run);
    await requireCombined(fixture.directory);
    await assert.rejects(run.wait({since: state.revision, signal: AbortSignal.timeout(250)}), {code: 'WaitTimeout'});
    const controller = new AbortController();
    const interrupted = assert.rejects(run.wait({since: state.revision, signal: controller.signal}),
      {code: 'WaitAborted'});
    controller.abort();
    await interrupted;
    assert.equal((await run.status()).revision, state.revision);
    fixture.passed();
  });

  test(`${mode}: combined status samples the current Result without publishing a revision`, async t => {
    const fixture = await installed(t, mode);
    const run = await fixture.client.start(program);
    const settled = await stoppedRun(run);
    await requireCombined(fixture.directory);
    for (let read = 0; read < 2; read++) {
      await delay(5);
      const before = Date.now();
      const status = await run.status();
      const after = Date.now();
      const observed = Date.parse(status.result_availability.answer!.observed_at);
      assert.ok(before <= observed && observed <= after, JSON.stringify({before, observed, after}));
      assert.equal(status.updated_at, status.result_availability.answer!.observed_at);
      assert.equal(status.revision, settled.revision);
    }
    fixture.passed();
  });

  test(`${mode}: combined cancellation lookup distinguishes a different revision of the same operation`, async t => {
    const fixture = await installed(t, mode);
    const run = await fixture.client.start(program);
    await run.wait({signal: AbortSignal.timeout(10_000)});
    await requireCombined(fixture.directory);
    const {control} = await run.status();
    assert.ok(control);
    const cancelRef = {...run.ref, cancelId: 'cancel-original', expectedRevision: control.revision};
    const accepted = await run.cancel(cancelRef);
    assert.ok(accepted.kind === 'already_satisfied' || accepted.kind === 'accepted');
    assert.equal(accepted.cancellation.kind, 'already_terminal');
    assert.deepEqual(await run.lookupCancellation(cancelRef), {kind: 'found', cancellation: accepted.cancellation});
    await assert.rejects(run.lookupCancellation({...cancelRef, expectedRevision: control.revision + 1}),
      {code: 'ClientCancellationIntentConflict'});
    fixture.passed();
  });
}

test('HTTPS combined wait observes the original source-free Run after a cold Host restart', async t => {
  const scratch = await controlScratch(t);
  const {caPath} = await fixtureCertificates(scratch.path);
  const {stdout} = await execFileAsync(process.execPath, ['--input-type=module', '--eval', `
    import assert from 'node:assert/strict';
    import {readFile} from 'node:fs/promises';
    import {createServer} from 'node:https';
    import {userInfo} from 'node:os';
    import {join} from 'node:path';
    import {connect} from ${JSON.stringify(new URL('../../packages/sdk/index.mjs', import.meta.url).href)};
    import {openInstalledRemoteHttpHost} from ${JSON.stringify(new URL('./embedded-local.mjs', import.meta.url).href)};
    const [root, authorization, program] = process.argv.slice(1);
    const host = await openInstalledRemoteHttpHost({directory: join(root, 'host'),
      authorization: JSON.parse(authorization),
      authenticate: header => header === 'Bearer combined-control' ? userInfo().username : undefined});
    const server = createServer({key: await readFile(join(root, 'resource.key')),
      cert: await readFile(join(root, 'resource.crt'))}, host.handler);
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    try {
      const client = await connect({mode: 'remote', token: 'combined-control',
        endpoint: 'https://127.0.0.1:' + server.address().port + '/'});
      try {
        const run = await client.start(JSON.parse(program));
        assert.equal((await run.wait({signal: AbortSignal.timeout(10_000)})).status, 'succeeded');
        console.log(JSON.stringify(run.ref));
      } finally {await client.close();}
    } finally {
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
      await host.close();
    }
  `, scratch.path, JSON.stringify(authorization), JSON.stringify(program)], {
    env: {...process.env, NODE_EXTRA_CA_CERTS: caPath}, timeout: 30_000,
  });

  const original: RunReference = JSON.parse(stdout.trim());
  const fixture = await installed(t, 'remote', undefined, scratch);
  await requireCombined(fixture.directory);
  const run = await fixture.client.attach(original);
  assert.deepEqual(run.ref, original);
  const state = await stoppedRun(run);
  await assert.rejects(run.wait({since: state.revision, signal: AbortSignal.timeout(250)}), {code: 'WaitTimeout'});
  assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
  const journal = new DatabaseSync(join(fixture.directory, 'state/client.sqlite3'), {readOnly: true});
  try {
    // A separate connection detects any committed change to the Journal.
    const dataVersion = journal.prepare('PRAGMA data_version');
    const before = dataVersion.get();
    const operationRef = {run_ref: original, operation_id: 'unobserved-original-command',
      command_cid: `sha256:${'e'.repeat(64)}`, accepted_from_revision: 1};
    assert.deepEqual(await run.lookupControlOperation(operationRef),
      {state: 'unknown', reason: 'control_operation_unobserved'});
    const foreignScope = {...original, authorityScopeCid: `sha256:${'f'.repeat(64)}`};
    for (const [token, target] of [['another-control-principal', original], ['combined-control', foreignScope]] as const) {
      const response = await fetch(new URL('actql/client/0.1/lookup-control-operation', fixture.endpoint), {
        method: 'POST', headers: {authorization: `Bearer ${token}`, 'content-type': 'application/json'},
        body: JSON.stringify({connection, ref: target, operationRef: {...operationRef, run_ref: target},
          maxWireBytes: 65536, maxNodes: 1000, maxDepth: 32}),
      });
      assert.equal(response.status, 403);
      assert.equal((await response.json()).code, 'ClientConnectionDenied');
      assert.deepEqual(dataVersion.get(), before);
    }
  } finally {
    journal.close();
  }
  fixture.passed();
});

test('HTTPS combined status refuses an unregistered Run with the public access code', async t => {
  const fixture = await installed(t, 'remote');
  const run = await fixture.client.start(program);
  await run.wait({signal: AbortSignal.timeout(10_000)});
  await requireCombined(fixture.directory);
  const response = await fetch(new URL('actql/client/0.1/status', fixture.endpoint), {
    method: 'POST', headers: {authorization: 'Bearer combined-control', 'content-type': 'application/json'},
    body: JSON.stringify({connection, ref: {...run.ref, runDefinitionCid: `sha256:${'0'.repeat(64)}`}}),
  });
  assert.equal(response.status, 403);
  assert.deepEqual(await response.json(), {code: 'RunStateAccessDenied'});
  fixture.passed();
});

test('combined cancellation COMMIT refused before SQLite still allows cleanup of the same Run', {timeout: 20_000}, async t => {
  const beforeDispatch = Promise.withResolvers<void>(), continueDispatch = Promise.withResolvers<void>();
  const exec = DatabaseSync.prototype.exec;
  let faults = 0, armed = false;
  DatabaseSync.prototype.exec = function(this: DatabaseSync, sql: string) {
    if (armed && faults === 0 && sql === 'COMMIT' && this.prepare(`SELECT 1 FROM actql_records
      WHERE namespace = 'client_cancellations' AND json_extract(CAST(body AS TEXT), '$.cancel_id') = 'cancel-uncommitted'`).get()) {
      faults++;
      throw new Error('TEST_CANCELLATION_COMMIT_REFUSED');
    }
    return exec.call(this, sql);
  };
  t.after(() => {DatabaseSync.prototype.exec = exec;});
  const fixture = await installed(t, 'remote', () => {
    beforeDispatch.resolve();
    return continueDispatch.promise;
  });
  const signal = AbortSignal.timeout(12_000);
  const submissionRef = fixture.client.newSubmission({nonce: 'uncommitted-cancellation'});
  const submit = fixture.client.start(program, {submissionRef, signal});
  void submit.catch(() => {});
  try {
    await Promise.race([beforeDispatch.promise, submit.then(() => beforeDispatch.promise),
      delay(12_000, undefined, {signal: t.signal}).then(() => {
        assert.fail('The original dispatch did not reach its barrier');
      })]);
    await requireCombined(fixture.directory);
    const saved = await fixture.client.lookupSubmission(submissionRef, {signal});
    assert.equal(saved.kind, 'ready');
    const run = await fixture.client.attach(saved.admission.ref, {signal});
    const original = new DatabaseSync(join(fixture.directory, 'state/client.sqlite3'), {readOnly: true});
    let expectedRevision: number;
    try {
      const row = original.prepare("SELECT revision FROM actql_records WHERE namespace = 'client_runs'").get();
      assert.ok(typeof row?.revision === 'number');
      expectedRevision = row.revision;
    } finally {original.close();}
    const cancelRef = {...run.ref, cancelId: 'cancel-uncommitted', expectedRevision};
    armed = true;
    await assert.rejects(run.cancel({...cancelRef, signal}), {code: 'CancellationUnknown', cancelRef});
    assert.equal(faults, 1);
    armed = false;
    assert.deepEqual(await run.lookupCancellation(cancelRef, {signal}), {kind: 'unknown', cancelRef});
    t.diagnostic('Observed the original unknown cancellation after one refused COMMIT');
    continueDispatch.resolve();
    assert.deepEqual((await submit).ref, run.ref);
    assert.equal((await run.wait({signal})).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
    await fixture.client.close();
    fixture.passed();
  } finally {armed = false; continueDispatch.resolve();}
});

test('combined wait polls a new process revision while holding only the original authorization', async () => {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-combined-wait-',
    label: 'combined wait observes a revision from another process'});
  const path = join(scratch.path, 'state.json');
  const makeState = (revision: number) => ({version: 'actql-run-state/0.1', run_id: 'original',
    status: 'needs_reconciliation', revision, updated_at: '2026-10-16T00:00:00.000Z',
    result_available: false, result_availability: {},
    next_action: {kind: 'reconcile_run', reason: 'execution_unknown'},
    control: {revision: 99, cancellation_requested: true, physical_stop: 'unknown'}});
  await writeFile(path, JSON.stringify(makeState(7)));
  let authorizations = 0, observations = 0;
  let observedEqual!: () => void;
  const equal = new Promise<void>(resolve => {observedEqual = resolve;});
  const controller = new AbortController();
  const waiting = moon.clientNodeWaitRun({
    since: 7, until: null, signal: AbortSignal.any([controller.signal, AbortSignal.timeout(5000)]),
  }, async () => {authorizations++; return true;}, async () => {}, async () => {},
  async () => {
    const state = JSON.parse(await readFile(path, 'utf8'));
    observations++;
    if (state.revision === 7) observedEqual();
    return state;
  });
  try {
    await Promise.race([equal, waiting.then(outcome => {
      assert.fail(`wait returned before the external revision changed: ${JSON.stringify(outcome)}`);
    })]);
    await execFileAsync(process.execPath, ['-e',
      'const fs = require("node:fs"); fs.writeFileSync(process.argv[1] + ".next", process.argv[2]); fs.renameSync(process.argv[1] + ".next", process.argv[1]);',
      path, JSON.stringify(makeState(8))]);
    assert.deepEqual(await waiting, {state: makeState(8)});
    assert.equal(authorizations, 1);
    assert.ok(observations >= 2);
    scratch.passed();
  } finally {controller.abort(); await waiting;}
});

test('combined wait observes the authorized failed Run after a rejected execution notification', async () => {
  const request = {since: null, until: null};
  const state = {version: 'actql-run-state/0.1', run_id: 'original',
    status: 'failed', revision: 3, updated_at: '2026-10-16T00:00:00.000Z',
    result_available: false, result_availability: {}, next_action: {kind: 'none'},
    control: {revision: 3, cancellation_requested: false, physical_stop: 'confirmed'}} as const;
  const actions: string[] = [];
  const authorize = (allowed: boolean) => async () => {actions.push('authorize'); return allowed;};
  const notification = async () => {actions.push('notification'); throw new Error('ExecutionFailed');};
  const cleanup = async () => {actions.push('cleanup');};
  const observe = async () => {actions.push('observe'); return state;};
  const result = await moon.clientNodeWaitRun(request, authorize(true), notification, cleanup, observe);
  assert.deepEqual(result, {state});
  assert.deepEqual(actions.splice(0), ['authorize', 'notification', 'cleanup', 'observe']);

  const invalid = new Error('MissingEntry');
  const unresolved = await moon.clientNodeWaitRun(request, authorize(true),
    async () => {throw invalid;}, cleanup, async () => ({...state, status: 'needs_reconciliation'}));
  assert.deepEqual(unresolved, {failure: invalid});
  assert.deepEqual(actions.splice(0), ['authorize', 'cleanup']);

  const problem = new Error('CredentialCleanupFailed');
  const refused = await moon.clientNodeWaitRun(request, authorize(true), notification, async () => {
    actions.push('cleanup');
    throw problem;
  }, observe);
  assert.deepEqual(refused, {failure: problem});
  assert.deepEqual(actions.splice(0), ['authorize', 'notification', 'cleanup']);

  const denied = await moon.clientNodeWaitRun(request, authorize(false), notification, cleanup, observe);
  assert.equal('failure' in denied && (denied.failure as {code: string}).code, 'RunStateAccessDenied');
  assert.deepEqual(actions, ['authorize']);
});
