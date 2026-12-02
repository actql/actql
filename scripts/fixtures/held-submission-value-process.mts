// Current public recovery of synthetic historical-format exact typed-value originals.
// Each recovery phase uses the ordinary Client and installed Host in a fresh process;
// these independently authored bytes are not old-public-producer acceptance evidence.
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import type {RequestListener} from 'node:http';
import type {AddressInfo} from 'node:net';
import type {Client} from '@actql/sdk';
import {createPrivateKey, sign} from 'node:crypto';
import {join} from 'node:path';
import {userInfo} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {writeSyntheticHistoricalHeldTypedValues} from './synthetic-historical-held-typed-values.mjs';
import {syntheticHeldSnapshot} from './synthetic-historical-held-values.mjs';
const options = JSON.parse(await new Promise(resolve => {
  let input = ''; process.stdin.setEncoding('utf8');
  process.stdin.on('data', chunk => {input += chunk;});
  process.stdin.on('end', () => resolve(input));
}));
const {root, phase, entrance, runtime, text, parameters} = options;
const {connect} = await import(runtime.client) as typeof import('@actql/node');
const {openInstalledRemoteHttpHost} = await import(runtime.httpHost);
const owner = userInfo().username;
const keys = JSON.parse(await readFile(join(root, 'keys.json'), 'utf8'));
const recoveryDiagnostics: {name: string; code?: string}[] = [];
const authorization = {
  accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
    account_id: 'held-values', entries: [{entry_id: 'acceptance', outcome: 'delegate',
      principal: {all: true}, connection: {all: true}, resource: {all: true},
    operation: {any_of: ['write']}, exclusions: []},
  {entry_id: 'owner-run-result-read', outcome: 'allow',
    principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
    resource: {any_of: ['result/answer', 'run']},
    operation: {any_of: ['read']}, exclusions: []}]}),
  reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: owner,
    publicKey: keys.reviewerPublic}], reviewReaders: [owner],
  hostKey: {keyId: 'host', privateKey: keys.hostPrivate},
  resumeAfterAnswer: phase === 'resume' || phase === 'lookup',
  observe(name: string) {
    if (name === 'computed') computes++;
    if (name === 'physical_start_reserved') starts++;
  },
  faultInjection(name: string, detail?: {code?: unknown}) {
    if (recoveryDiagnostics.length < 32 && /^(?:recovery|resume|abandon)_/u.test(name)) {
      const code = detail?.code;
      recoveryDiagnostics.push({name,
        ...(typeof code === 'string' && /^[A-Za-z][A-Za-z0-9_]{0,79}$/u.test(code) ? {code} : {})});
    }
  },
};
let client: Client | undefined;
let host: {handler: RequestListener; close(): Promise<unknown>} | undefined;
let server: Server | undefined;
let computes = 0, starts = 0;
const until = async <T,>(inspect: () => Promise<T>) => {
  const end = Date.now() + 20000;
  for (;;) {
    const result = await inspect(); if (result) return result;
    assert.ok(Date.now() < end, 'Held values did not resume within the existing bounded wait');
    await new Promise(resolve => setTimeout(resolve, 50));
  }
};
const requestId = 'original-held-values';
let report: Record<string, unknown>;
let original: Awaited<ReturnType<typeof writeSyntheticHistoricalHeldTypedValues>>;
const close = async () => {
  await client?.close(); client = undefined;
  if (server) {server.closeAllConnections(); await new Promise<Error | undefined>(resolve => server!.close(resolve)); server = undefined;}
  await host?.close(); host = undefined;
};
const open = async () => {
  const installation = {directory: join(root, 'host'), authorization};
  if (entrance === 'https') {
    const [key, cert] = await Promise.all(['host.key', 'host.crt'].map(name => readFile(join(root, name))));
    setDefaultCACertificates([...getCACertificates('default'), cert.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({...installation, authenticate: () => owner});
    server = createServer({key, cert}, host!.handler);
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
      durability: 'durable', token: 'fixture-owner'});
  } else client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation});
  // Enter the existing Checkpoint service in every new process. A lazy
  // connection or a request-journal lookup is not service activation.
  return client!.checkpoints();
};
try {
  if (phase === 'initial') {
    // Local connect is lazy. Use the existing public Checkpoint read to
    // establish the empty owned journals before writing historical fixtures.
    assert.deepEqual((await open()).items, []);
    await close();
    original = await writeSyntheticHistoricalHeldTypedValues({directory: join(root, 'host'),
      document: text, parameters, requestId, authorization, runtimeRootUrl: runtime.root,
      expressionContractUrl: runtime.expressionContractUrl,
      mode: entrance === 'https' ? 'remote' : 'local'});
    await writeFile(join(root, 'original.json'), JSON.stringify(original));
  } else original = JSON.parse(await readFile(join(root, 'original.json'), 'utf8'));
  await open();
  if (phase === 'initial') {
    const held = await client!.lookupRequest(requestId);
    assert.equal(held.kind, 'held');
    assert.equal((held as Extract<typeof held, {kind: 'held'}>).prepareAttemptId, original.prepareAttemptId);
    assert.equal(Object.hasOwn(held, 'ref'), false);
    const [checkpoint] = (await client!.checkpoints()).items;
    assert.equal(checkpoint!.checkpointCid, original.checkpointCid);
    const review = await client!.reviewCheckpoint(checkpoint!);
    report = {lookup: await client!.lookupRequest(requestId), checkpoint,
      reviewWire: new TextDecoder().decode(review.bytes)};
  } else if (phase === 'approve') {
    const [checkpoint] = (await client!.checkpoints()).items;
    const review = await client!.reviewCheckpoint(checkpoint!);
    const answered = await client!.resolveCheckpoints([{checkpoint: checkpoint!, decision: 'approved'}],
      {signer: {keyId: 'reviewer', reviewerId: 'reviewer',
        sign: (bytes: Uint8Array) => sign(null, bytes, createPrivateKey(keys.reviewerPrivate))}});
    report = {checkpoint, reviewWire: new TextDecoder().decode(review.bytes),
      resolutions: answered.results};
  } else {
    const lookup = await until(async () => {
      const found = await client!.lookupRequest(requestId);
      return found.kind === 'found' ? found : undefined;
    });
    const run = await client!.attach(lookup.ref);
    const state = await run.wait({signal: AbortSignal.timeout(20000)});
    const rows = await run.result('answer').all();
    report = {lookup, state, rows};
  }
  report.original = original;
  report.computes = computes;
  report.starts = starts;
  const snapshot = () => syntheticHeldSnapshot(join(root, 'host'), original);
  report.snapshot = phase === 'resume' ? await until(async () => {
    const current = await snapshot();
    return Object.entries(current.holdings).every(([name, state]) =>
      state === (name === 'invocation_request' ? 'held' : 'retired')) &&
      Object.entries(current.physicalHoldings).every(([name, present]) =>
        present === (name === 'invocation_request')) && current.pendingPhysicalDeletions === 0 && current;
  }) : await snapshot();
} catch (error) {
  const failure = error as Error & {code?: string};
  report = {error: failure.code ?? failure.message, stack: failure.stack, recoveryDiagnostics};
}
finally {
  await close();
}
await writeFile(join(root, `${phase}.json`), JSON.stringify(report));
process.exit(report.error === undefined ? 0 : 1);
