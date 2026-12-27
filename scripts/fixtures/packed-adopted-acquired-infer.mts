// Runs in the installed application's directory in a fresh Node process.
import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {readFile, rename, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import {join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {DuckDBInstance} from '@duckdb/node-api';
import {ClientError, connect, type NodeConnectionOptions} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {getSubmissionOutcome, type Client, type RunReference, type SubmissionOutcome} from '@actql/sdk';
import {expected, instructions, program} from './installed-acquired-infer-fixture.mjs';
import {packedInferHttpPeer} from './packed-infer-http-peer.mjs';

const [transport, phase, adopter, egress = 'classification', ...extra] = process.argv.slice(2);
assert(transport === 'local' || transport === 'remote');
assert(phase === 'submit' || phase === 'reread' || phase === 'usage' || phase === 'usage-reread' ||
  phase === 'egress-denied' || phase === 'egress-denied-reread' ||
  phase === 'cli-egress-denied' || phase === 'cli-egress-denied-reread');
const native = phase === 'cli-egress-denied' || phase === 'cli-egress-denied-reread';
assert(!native || transport === 'local');
const usage = phase === 'usage' || phase === 'usage-reread';
const denied = native || phase === 'egress-denied' || phase === 'egress-denied-reread';
const reread = phase.endsWith('reread');
assert.equal(extra.length, 0);
assert(egress === 'classification' || denied && ['region', 'retention', 'training'].includes(egress));
const suffix = (native ? '-cli-egress-denied' : usage ? '-usage' : denied ? '-egress-denied' : '') +
  (egress === 'classification' ? '' : '-' + egress);
const directory = resolve('adopted-acquired-' + transport + suffix);
const [source] = program.stages;
const restrictedInput = denied && egress === 'classification';
const deniedProgram = restrictedInput ? {...program, stages: [{...source, steps: [...source.steps.slice(0, -1),
  {infer: {contract: 'model-task:packed-acquired-risk.v1', key: 'id',
    input: {text: {field: 'amount'}}}, as: 'captured'}]}]} : program;
const certificate = resolve('remote.crt');
const tls = {cert: await readFile(certificate), key: await readFile('remote.key')};
const model = 'packed-acquired-risk-model';
const proof = join(directory, denied ? 'preparation-refusal.json' : 'terminal-run.json');
type Refusal = Extract<SubmissionOutcome, {kind: 'preparation_failed'}>;
type Proof = {pid: number; port: number} & (
  {kind: 'run'; ref: RunReference; runId: string; revision: number} |
  {kind: 'preparation_failed'; original: Pick<Refusal, 'submissionRef' | 'intentCid' | 'problem'>}
);
const saved: Proof | undefined =
  reread ? JSON.parse(await readFile(proof, 'utf8')) : undefined;
if (saved !== undefined) assert.notEqual(process.pid, saved.pid);

async function listen(server: Server, port = 0) {
  await new Promise<void>((done, reject) => {
    server.once('error', reject);
    server.listen(port, '127.0.0.1', done);
  });
  const address = server.address();
  assert(address !== null && typeof address !== 'string');
  return address.port;
}

async function close(server: Server) {
  server.closeAllConnections();
  if (server.listening) {
    await new Promise<void>((done, reject) => server.close(error => error ? reject(error) : done()));
  }
}

let calls = 0;
let connections = 0;
const peer = packedInferHttpPeer(tls, text => {
  assert.equal(calls, 1, 'the adopted Model has exactly one attempt');
  assert.equal(reread, false, 'a fresh reader must not send a Model request');
  assert.equal(denied, false, 'the adopted Provider must never receive work that violates its egress policy');
  assert.equal(text, 'urgent');
  return {id: 'packed-acquired-request', risk: 'high', completionTokens: usage ? 1000 : 2};
}, {model, instructions});
const provider = peer.server;
provider.prependListener('request', () => { calls++; });
provider.on('connection', () => { connections++; });

async function exerciseRefusal(client: Client, port: number, signal: AbortSignal) {
  let original: Extract<Proof, {kind: 'preparation_failed'}>['original'] | undefined;
  if (saved === undefined) {
    const submissionRef = client.newSubmission({nonce: 'packed-acquired-infer-egress-denied'});
    await writeFile(join(directory, 'original-egress-submission.json'), JSON.stringify(submissionRef),
      {mode: 0o600, flag: 'wx'});
    await assert.rejects(client.start(deniedProgram, {submissionRef, signal}), error => {
      assert(error instanceof ClientError);
      assert.equal(error.code, 'SubmissionPreparationFailed');
      const outcome = getSubmissionOutcome(error);
      assert.equal(outcome?.kind, 'preparation_failed');
      assert.equal(outcome.problem.code, 'ACTQL_E_EGRESS_POLICY_DENIED');
      assert.deepEqual(outcome.submissionRef, submissionRef);
      assert.equal(Object.hasOwn(outcome, 'admission'), false);
      original = {submissionRef, intentCid: outcome.intentCid, problem: outcome.problem};
      return true;
    });
  } else {
    assert.equal(saved.kind, 'preparation_failed');
    original = saved.original;
  }
  assert(original);
  const found = await client.lookupSubmission(original.submissionRef, {signal});
  assert.equal(found.kind, 'preparation_failed');
  assert.deepEqual(found.submissionRef, original.submissionRef);
  assert.equal(found.intentCid, original.intentCid);
  assert.deepEqual(found.problem, original.problem);
  assert.equal(Object.hasOwn(found, 'admission'), false);
  assert.equal(calls, 0, 'the Provider receives no request for the refused original');
  assert.equal(connections, 0);
  if (saved === undefined) {
    const refusal: Proof = {kind: 'preparation_failed', original, pid: process.pid, port};
    await writeFile(proof, JSON.stringify(refusal), {mode: 0o600, flag: 'wx'});
  }
  return {transport, phase, pid: process.pid, kind: found.kind, code: found.problem.code, egress,
    sameSubmission: true, runAdmission: false, calls, connections};
}

function observeCliCustody() {
  const journal = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
  try {
    const count = (namespace: string) => journal.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?').get(namespace)?.n;
    return {runs: count('client_runs'), modelEntries: count('client_model_call_originals'),
      credentialGrants: count('client_local_grant_originals')};
  } finally { journal.close(); }
}

async function exerciseCliRefusal(port: number) {
  const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(binary && adopter);
  const {nativeLocalAdoptionRuntimeForTest}: typeof import('./native-local-adoption.mjs') =
    await import(new URL('./native-local-adoption.mjs', pathToFileURL(adopter)).href);
  const runtime = await nativeLocalAdoptionRuntimeForTest(resolve('node_modules/@actql/local-node/_build/local-runtime'));
  const call = (args: string[]) => promisify(execFile)(binary,
    ['--mode', 'local', '--state-dir', directory, ...args],
    {cwd: directory, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}, timeout: 45_000});
  const referenceFile = 'original-egress-submission.json';
  const reference = ['--submission-ref-file', referenceFile];
  const before = observeCliCustody();
  if (!reread) {
    const issued = await call(['new-submission', '--request-id', 'packed-cli-acquired-egress-denied']);
    await writeFile(join(directory, referenceFile), issued.stdout, {mode: 0o600, flag: 'wx'});
    await writeFile(join(directory, 'egress-refusal-program.json'), JSON.stringify(deniedProgram), {flag: 'wx'});
    await assert.rejects(call(['run', 'egress-refusal-program.json', '--format', 'json', ...reference,
      '--operation-attempt-id', 'packed-cli-acquired-first-attempt']), error => {
      const {code, stderr, killed, signal} = error as {code: unknown; stderr: string; killed: boolean; signal: unknown};
      assert.equal(code, 1);
      assert.equal(killed, false);
      assert.equal(signal, null);
      assert.match(stderr, /\bACTQL_E_EGRESS_POLICY_DENIED\b/u);
      return true;
    });
  }
  const lookup = await call(['lookup-submission', ...reference]);
  const found = JSON.parse(lookup.stdout) as {
    kind: string; history: string; phase: string; requestId: string; submissionRef: Refusal['submissionRef'];
    intentCid: string; problem: Refusal['problem'];
  };
  assert.equal(found.kind, 'local_submission_lookup');
  assert.equal(found.history, 'retained');
  assert.equal(found.phase, 'preparation_failed');
  assert.equal(found.problem.code, 'ACTQL_E_EGRESS_POLICY_DENIED');
  assert.deepEqual(found.submissionRef, JSON.parse(await readFile(join(directory, referenceFile), 'utf8')));
  assert.equal(Object.hasOwn(found, 'admission'), false);
  const {submissionRef, intentCid, problem} = found;
  const original = {submissionRef, intentCid, problem};
  if (saved === undefined) {
    const refusal: Proof = {kind: 'preparation_failed', original, pid: process.pid, port};
    await writeFile(proof, JSON.stringify(refusal), {mode: 0o600, flag: 'wx'});
  } else {
    assert.equal(saved.kind, 'preparation_failed');
    assert.deepEqual(original, saved.original);
  }
  const after = observeCliCustody();
  assert.equal(after.runs, 0);
  assert.equal(after.modelEntries, 0);
  assert.deepEqual(after, before);
  assert.equal(calls, 0);
  assert.equal(connections, 0);
  return {transport, phase, pid: process.pid, kind: found.phase, code: problem.code, egress,
    sameSubmission: true, runAdmission: false, calls, connections, extraCredentialGrants: 0};
}

async function exercise(options: NodeConnectionOptions, port: number) {
  const client = await connect(options);
  try {
    const signal = AbortSignal.timeout(45_000);
    if (denied) return await exerciseRefusal(client, port, signal);
    let run;
    if (saved === undefined) {
      const submissionRef = client.newSubmission({nonce: 'packed-acquired-infer'});
      try {
        run = await client.start(program, {submissionRef, signal});
      } catch (error) {
        if (!usage || !(error instanceof ClientError) || error.code !== 'SubmissionUnknown') throw error;
        const lookup = await client.lookupSubmission(submissionRef, {signal});
        assert.equal(lookup.kind, 'ready', 'observe the original accepted Run after submission uncertainty');
        run = await client.attach(lookup.admission.ref, {signal});
      }
    } else {
      assert.equal(saved.kind, 'run');
      run = await client.attach(saved.ref, {signal});
      assert.deepEqual(run.ref, saved.ref);
    }
    const terminal = saved === undefined ? await run.wait({until: 'terminal', signal}) : await run.status({signal});
    assert.equal(terminal.status, usage ? 'failed' : 'succeeded', JSON.stringify(terminal));
    if (saved !== undefined) {
      assert.equal(terminal.run_id, saved.runId);
      assert.equal(terminal.revision, saved.revision);
    }
    const result = run.result('answer');
    const rows: Awaited<ReturnType<typeof result.all>>[number][] = [];
    if (usage) {
      assert.equal(terminal.terminal_error?.code, 'ACTQL_E_MODEL_BUDGET_EXCEEDED');
      assert.equal(terminal.result_available, false);
      assert.equal(terminal.result_availability?.answer?.reason, 'not_published');
      await assert.rejects(result.all({signal}));
    } else {
      assert.equal(terminal.result_availability?.answer?.reason, 'confirmed_present');
      const description = await result.describe({signal});
      assert.deepEqual(description.ref, run.ref);
      assert.equal(description.resultName, 'answer');
      assert.deepEqual(await result.all({signal}), expected);
      const reader = result.rows({signal});
      for await (const row of reader) rows.push(row);
      assert.deepEqual(rows, expected);
      assert.equal(reader.state(), 'complete');
    }
    assert.equal(calls, saved === undefined ? 1 : 0);
    if (saved === undefined) {
      const original: Proof = {kind: 'run', ref: run.ref, pid: process.pid, port,
        runId: terminal.run_id, revision: terminal.revision};
      await writeFile(proof, JSON.stringify(original), {flag: 'wx'});
    }
    return {transport, phase, pid: process.pid, status: terminal.status, calls, ref: run.ref, rows};
  } finally { await client.close(); }
}

const databaseName = 'acquired-records-' + transport + suffix + '.duckdb';
const adoptedDatabase = join(directory, databaseName);
const withheldDatabase = adoptedDatabase + '.withheld';
let observed: Awaited<ReturnType<typeof exercise | typeof exerciseCliRefusal>>;
try {
  const providerPort = await listen(provider, saved?.port);
  if (!reread) {
    assert(adopter);
    const database = resolve(databaseName);
    const instance = await DuckDBInstance.create(database);
    const connection = await instance.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE, amount VARCHAR)');
      await connection.run("INSERT INTO records VALUES (1, 'urgent')");
    } finally {
      connection.closeSync();
      instance.closeSync();
    }
    execFileSync(process.execPath, [adopter, directory, `https://localhost:${providerPort}/v1/chat/completions`,
      transport, certificate, '--acquired-duckdb=' + database,
      ...(restrictedInput ? ['--restricted-acquired-source'] :
        denied ? ['--egress-refusal=' + egress] : [])],
      {timeout: 45_000, stdio: 'inherit'});
  } else {
    // The retained public Result must be readable with the adopted DuckDB absent.
    await rename(adoptedDatabase, withheldDatabase);
  }
  try {
    if (native) {
      observed = await exerciseCliRefusal(providerPort);
    } else if (transport === 'local') {
      observed = await exercise({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}}, providerPort);
    } else {
      const account = await readFile(join(directory, 'source', 'account.json'));
      const host = await openInstalledRemoteHttpHost({directory, authorization: {
        principal: 'operator', connection: 'cli', realization: 'duckdb-acquired',
        currentAccount: (subject: string) => subject === 'operator' ? account : undefined,
      }, authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined});
      const server = createServer(tls, host.handler);
      try {
        const port = await listen(server);
        observed = await exercise({mode: 'remote', durability: 'durable', token: 'fixture-token',
          endpoint: `https://127.0.0.1:${port}/`}, providerPort);
      } finally {
        try { await close(server); }
        finally { await host.close(); }
      }
    }
  } finally {
    if (reread) await rename(withheldDatabase, adoptedDatabase);
  }
} finally {
  await close(provider);
  peer.assertHealthy();
  if (denied) assert.equal(calls, 0, 'no provider request during egress refusal or cleanup');
}
console.log(JSON.stringify({...observed, closed: true}));
