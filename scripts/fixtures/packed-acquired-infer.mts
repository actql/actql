// Runs in the installed consumer. The Native adopter owns the Source and Model configuration.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {appendFileSync, existsSync, readFileSync, renameSync, writeFileSync, writeSync} from 'node:fs';
import type {IncomingMessage} from 'node:http';
import {basename, join, resolve} from 'node:path';
import {setImmediate as nextIoTurn} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect, type Client, type RunReference} from '@actql/node';
import * as duckdb from '@duckdb/node-api';
import {stopAfterCommittedModelSettlement} from './committed-model-settlement.fixture.mjs';
import {expected, instructions, program} from './installed-acquired-infer-fixture.mjs';
import {withPackedAdoptedHost} from './packed-adopted-source-free.mjs';
import {packedInferHttpPeer} from './packed-infer-http-peer.mjs';
import {observeTwoSourceProvider} from './public-query-input.mjs';

const [mode, transport = 'local', adopter = process.env.ACTQL_TEST_INFER_SOURCE_ADOPTER] = process.argv.slice(2);
assert(['success', 'cancel', 'cancel-replay', 'capture', 'replay',
  'capture-change', 'replay-changed'].includes(mode));
assert(transport === 'local' || transport === 'remote');
assert(adopter, 'Packed acquired INFER requires its staged Native adopter');

const capturing = mode === 'capture' || mode === 'capture-change';
const captureReplay = mode === 'replay' || mode === 'replay-changed';
const cold = captureReplay || mode === 'cancel-replay';
const group = mode === 'replay' ? 'capture' : mode === 'replay-changed' ? 'capture-change'
  : mode === 'cancel-replay' ? 'cancel' : mode;
const directory = resolve(transport, group);
const database = resolve(`${transport}-${group}.duckdb`);
const adoptedDatabase = join(directory, basename(database));
const withheldDatabase = adoptedDatabase + '.withheld';
const withhold = cold && mode !== 'replay-changed';
const certificate = resolve('remote.crt');
const tls = {cert: readFileSync(certificate), key: readFileSync('remote.key')};
const read = <T,>(name: string): T => JSON.parse(readFileSync(join(directory, name), 'utf8'));
const save = (name: string, value: unknown) => writeFileSync(join(directory, name), JSON.stringify(value),
  {flag: 'wx', mode: 0o600});

type SubmissionRef = ReturnType<Client['newSubmission']>;
type Run = Awaited<ReturnType<Client['start']>>;
type Terminal = Awaited<ReturnType<Run['status']>>;
type Captured = {boundary: string; runId: string; pid: number; calls: number};
type Finished = {ref: RunReference; state: Terminal; pid: number};

const providerEntered = Promise.withResolvers<void>();
const releaseProvider = Promise.withResolvers<void>();
const queuedCancel = mode === 'cancel' && transport === 'remote' ? {
  received: Promise.withResolvers<void>(), release: Promise.withResolvers<void>(),
} : undefined;
let calls = 0;
const peer = packedInferHttpPeer(tls, async text => {
  assert.equal(++calls, 1, 'The acquired input authorizes one original Model attempt');
  assert.equal(cold, false, 'Cold replay cannot resubmit to the Model provider');
  assert.equal(text, 'urgent');
  appendFileSync('provider-calls.jsonl', JSON.stringify({mode, transport}) + '\n');
  if (mode === 'cancel') {
    providerEntered.resolve();
    await releaseProvider.promise;
  }
  return {id: 'packed-acquired-request', risk: 'high', completionTokens: 2};
}, {model: 'packed-acquired-risk-model', instructions});

async function holdCancellation(request: IncomingMessage) {
  if (queuedCancel === undefined || request.method !== 'POST' || request.url !== '/actql/client/0.1/cancel') return;
  // Queue the ordinary HTTPS cancel with its complete body before releasing the provider.
  const length = Number(request.headers['content-length']);
  assert(Number.isSafeInteger(length) && length > 0 && length < request.readableHighWaterMark);
  while (!request.complete) {
    assert.equal(request.destroyed, false);
    await nextIoTurn();
  }
  assert.equal(request.readableLength, length);
  queuedCancel.received.resolve();
  await queuedCancel.release.promise;
}

async function setSourceRows(path: string, changed: boolean) {
  const instance = await duckdb.DuckDBInstance.create(path);
  try {
    const connection = await instance.connect();
    try {
      if (changed) {
        await connection.run("UPDATE records SET amount = 'changed'");
        const rows = await connection.runAndReadAll('SELECT amount FROM records');
        assert.deepEqual(rows.getRows(), [['changed']]);
      } else {
        await connection.run('CREATE TABLE records(id DOUBLE, amount VARCHAR)');
        await connection.run("INSERT INTO records VALUES (1, 'urgent')");
      }
    } finally { connection.closeSync(); }
  } finally { instance.closeSync(); }
}

const certificates = getCACertificates('default');
const provider = peer.server;
try {
  const port = cold ? read<number>('provider-port.json') : 0;
  await new Promise<void>((done, reject) => {
    provider.once('error', reject);
    provider.listen(port, '127.0.0.1', done);
  });
  if (!cold) {
    const address = provider.address();
    assert(address !== null && typeof address !== 'string');
    await setSourceRows(database, false);
    execFileSync(process.execPath, [adopter, directory, `https://localhost:${address.port}/v1/chat/completions`,
      transport, certificate, '--acquired-duckdb=' + database,
      ...(mode === 'cancel' ? ['--allow-run-cancellation', '--hold-provider'] : [])],
      {timeout: 45_000, stdio: 'inherit'});
    save('provider-port.json', address.port);
  } else if (mode === 'replay-changed') await setSourceRows(adoptedDatabase, true);

  if (withhold) renameSync(adoptedDatabase, withheldDatabase);
  const source = observeTwoSourceProvider(duckdb, {original: database, adopted: adoptedDatabase});
  function countSource(expectedReads: number) {
    const counts = source.snapshot();
    assert.equal(counts.sourceReadSessions, expectedReads);
    assert.equal(counts.sourceReads, expectedReads);
    const databases = expectedReads === 0 ? [] : [adoptedDatabase];
    assert.deepEqual(counts.sourceProviderOpens, databases);
    assert.deepEqual(counts.sourceReadCommands.map(read => read.database), databases);
    return {sourceReads: counts.sourceReads, sourceOpens: counts.sourceProviderOpens.length};
  }
  try {
    setDefaultCACertificates([...certificates, tls.cert.toString('utf8')]);
    const ingress = transport === 'local' ? {mode: transport} as const
      : {mode: transport, tls, beforeRequest: holdCancellation} as const;
    await withPackedAdoptedHost({...ingress, directory, realization: 'duckdb-acquired'}, async options => {
      const client = await connect(options);
      const signal = AbortSignal.timeout(45_000);
      try {
        const submission = cold ? read<SubmissionRef>('submission.json')
          : client.newSubmission({nonce: 'packed-acquired-infer'});
        if (!cold) save('submission.json', submission);
        if (capturing) stopAfterCommittedModelSettlement({stop(boundary, _detail, runId) {
          assert.equal(calls, 1);
          const capture = {boundary, runId, calls, pid: process.pid, ...countSource(1)};
          save('capture-boundary.json', capture);
          writeSync(1, JSON.stringify({mode, transport, ...capture}) + '\n');
          process.exit(0);
        }});
        const original = cold ? await client.lookupSubmission(submission, {signal}) : undefined;
        if (original !== undefined) {
          assert.equal(original.kind, 'ready');
          assert.deepEqual(original.submissionRef, submission);
        }
        const run = mode === 'cancel' ? await cancelSettled(client, submission, signal)
          : await client.start(program, {submissionRef: submission, signal});
        if (original?.kind === 'ready') assert.deepEqual(run.ref, original.admission.ref);
        const state = await run.wait({until: 'terminal', signal});
        assert(!capturing, `The child must exit at the committed settlement before ${state.status}`);
        if (captureReplay) {
          const capture = read<Captured>('capture-boundary.json');
          assert.equal(capture.boundary, 'infer_model_settlement_committed');
          assert.equal(capture.calls, 1);
          assert.notEqual(capture.pid, process.pid);
          assert.equal(state.run_id, capture.runId);
        } else if (cold) {
          const saved = read<Finished>('terminal-run.json');
          assert.notEqual(saved.pid, process.pid);
          assert.deepEqual(run.ref, saved.ref);
          assert.deepEqual(state, saved.state);
        }
        if (group === 'cancel') {
          assert.equal(state.status, 'cancelled');
          assert.equal(state.result_available, false);
          assert.equal(state.result_availability?.answer?.reason, 'not_published');
          await assert.rejects(run.result('answer').all({signal}));
        } else {
          assert.equal(state.status, 'succeeded');
          assert.equal(state.result_available, true);
          assert.deepEqual(await run.result('answer').all({signal}), expected);
        }
        assert.equal(calls, cold ? 0 : 1);
        if (!cold) save('terminal-run.json', {ref: run.ref, state, pid: process.pid});
        console.log(JSON.stringify({mode, transport, pid: process.pid, runId: state.run_id, status: state.status,
          resultAvailable: state.result_available, calls, ...countSource(cold ? 0 : 1)}));
      } catch (error) {
        console.error('Acquired INFER failed before client close', error);
        throw error;
      } finally { await client.close(); }
    });
    countSource(cold ? 0 : 1);
  } finally {
    source.restore();
    if (withhold) {
      assert.equal(existsSync(adoptedDatabase), false, 'Cold replay must leave its physical Source absent');
      renameSync(withheldDatabase, adoptedDatabase);
    }
  }
} finally {
  queuedCancel?.release.resolve();
  releaseProvider.resolve();
  setDefaultCACertificates(certificates);
  provider.closeAllConnections();
  if (provider.listening) {
    await new Promise<void>((done, reject) => provider.close(error => error ? reject(error) : done()));
  }
  peer.assertHealthy();
}

async function cancelSettled(client: Client, submissionRef: SubmissionRef, signal: AbortSignal) {
  const submitted = client.start(program, {submissionRef, signal});
  const returned = submitted.then(run => ({run}), error => ({error}));
  try {
    await Promise.race([providerEntered.promise, returned.then(result => {
      if ('error' in result) throw result.error;
      assert.fail('The held provider must enter while the original submission is active');
    })]);
    const original = await client.lookupSubmission(submissionRef, {signal});
    assert.equal(original.kind, 'ready');
    const run = await client.attach(original.admission.ref, {signal});
    const active = await run.status({signal});
    assert.equal(active.status, 'running');
    assert.equal(active.result_available, false);
    assert.ok(active.control);
    const expectedRevision = active.control.revision;
    const committed = Promise.withResolvers<void>();
    stopAfterCommittedModelSettlement({stop(_boundary, _detail, runId) {
      assert.equal(runId, active.run_id);
      assert.equal(calls, 1);
      committed.resolve();
      queuedCancel?.release.resolve();
    }});
    const cancel = () => run.cancel({expectedRevision, signal});
    const cancellation = queuedCancel === undefined ? committed.promise.then(cancel) : cancel();
    if (queuedCancel !== undefined) await Promise.race([queuedCancel.received.promise, cancellation.then(() =>
      assert.fail('The HTTPS cancellation must wait for the committed settlement'))]);
    releaseProvider.resolve();
    const reply = await cancellation;
    assert.equal(reply.kind, 'accepted');
    assert.deepEqual(reply.cancellation.ref, run.ref);
    const admission = await submitted;
    assert.deepEqual(admission.ref, run.ref);
    const state = await run.status({signal});
    assert.equal(state.run_id, active.run_id);
    assert.equal(state.status, 'cancelled');
    assert.equal(state.control?.cancellation_requested, true);
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.control?.revision, reply.cancellation.revision + 1);
    return admission;
  } finally {
    queuedCancel?.release.resolve();
    releaseProvider.resolve();
    await returned;
  }
}
