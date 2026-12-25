// Runs in the installed application's directory in a fresh Node process.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFile, rename, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import {join, resolve} from 'node:path';
import {DuckDBInstance} from '@duckdb/node-api';
import {ClientError, connect, type NodeConnectionOptions} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import type {RunReference, RunState, SubmissionReference} from '@actql/sdk';
import {expected, instructions, program} from './installed-acquired-infer-fixture.mjs';
import {packedInferHttpPeer} from './packed-infer-http-peer.mjs';

const [transport, phase, adopter] = process.argv.slice(2);
assert(transport === 'local' || transport === 'remote');
assert(phase === 'submit' || phase === 'reread' || phase === 'usage' || phase === 'usage-reread' ||
  phase === 'egress-denied' || phase === 'egress-denied-reread');
const usage = phase === 'usage' || phase === 'usage-reread';
const denied = phase === 'egress-denied' || phase === 'egress-denied-reread';
const reread = phase === 'reread' || phase === 'usage-reread' || phase === 'egress-denied-reread';
const suffix = usage ? '-usage' : denied ? '-egress-denied' : '';
const directory = resolve('adopted-acquired-' + transport + suffix);
const [source] = program.stages;
const deniedProgram = {...program, stages: [{...source, steps: [...source.steps.slice(0, -1),
  {infer: {contract: 'model-task:packed-acquired-risk.v1', key: 'id',
    input: {text: {field: 'amount'}}}, as: 'captured'}]}]};
const certificate = resolve('remote.crt');
const tls = {cert: await readFile(certificate), key: await readFile('remote.key')};
const model = 'packed-acquired-risk-model';
const proof = join(directory, 'terminal-run.json');
type Proof = {ref: RunReference; pid: number; port: number; runId: string; revision: number;
  refusal?: {submissionRef: SubmissionReference; terminalError: NonNullable<RunState['terminal_error']>}};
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
const peer = packedInferHttpPeer(tls, text => {
  calls++;
  assert.equal(calls, 1, 'the adopted Model has exactly one attempt');
  assert.equal(reread, false, 'a fresh reader must not send a Model request');
  assert.equal(denied, false, 'the adopted Provider must never receive a restricted row');
  assert.equal(text, 'urgent');
  return {id: 'packed-acquired-request', risk: 'high', completionTokens: usage ? 1000 : 2};
}, {model, instructions});
const provider = peer.server;

async function exercise(options: NodeConnectionOptions, port: number) {
  const client = await connect(options);
  try {
    const signal = AbortSignal.timeout(45_000);
    let run;
    let submissionRef: SubmissionReference | undefined;
    if (saved === undefined) {
      submissionRef = client.newSubmission({nonce: denied ? 'packed-acquired-infer-egress-denied' : 'packed-acquired-infer'});
      if (denied) {
        await writeFile(join(directory, 'original-egress-submission.json'), JSON.stringify(submissionRef),
          {mode: 0o600, flag: 'wx'});
      }
      try {
        run = await client.start(denied ? deniedProgram : program, {submissionRef, signal});
      } catch (error) {
        if ((!usage && !denied) || !(error instanceof ClientError) || error.code !== 'SubmissionUnknown') throw error;
        const lookup = await client.lookupSubmission(submissionRef, {signal});
        assert.equal(lookup.kind, 'ready', 'observe the original accepted Run after submission uncertainty');
        run = await client.attach(lookup.admission.ref, {signal});
      }
    } else {
      if (denied) {
        assert(saved.refusal);
        const found = await client.lookupSubmission(saved.refusal.submissionRef, {signal});
        assert.equal(found.kind, 'ready');
        assert.deepEqual(found.submissionRef, saved.refusal.submissionRef);
        assert.deepEqual(found.admission.ref, saved.ref);
      }
      run = await client.attach(saved.ref, {signal});
      assert.deepEqual(run.ref, saved.ref);
    }
    const terminal = saved === undefined ? await run.wait({until: 'terminal', signal}) : await run.status({signal});
    assert.equal(terminal.status, usage || denied ? 'failed' : 'succeeded', JSON.stringify(terminal));
    if (saved !== undefined) {
      assert.equal(terminal.run_id, saved.runId);
      assert.equal(terminal.revision, saved.revision);
    }
    const result = run.result('answer');
    const rows: Awaited<ReturnType<typeof result.all>>[number][] = [];
    if (denied) {
      assert(terminal.terminal_error);
      assert.equal(terminal.terminal_error.code, 'ACTQL_E_EGRESS_POLICY_DENIED');
      assert.match(terminal.terminal_error.message, /\bINFER in stage 1, step 4\b/u);
      assert.ok(!terminal.terminal_error.message.includes('urgent'), 'omit the classified input');
      assert.equal(terminal.control?.physical_stop, 'confirmed');
      assert.equal(terminal.result_available, false);
      assert.equal(terminal.result_availability?.answer?.reason, 'not_published');
      await assert.rejects(result.all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
      if (saved !== undefined) assert.deepEqual(terminal.terminal_error, saved.refusal?.terminalError);
    } else if (usage) {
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
    assert.equal(calls, saved === undefined && !denied ? 1 : 0);
    if (saved === undefined) {
      const original: Proof = {ref: run.ref, pid: process.pid, port,
        runId: terminal.run_id, revision: terminal.revision};
      if (denied) {
        assert(submissionRef && terminal.terminal_error);
        original.refusal = {submissionRef, terminalError: terminal.terminal_error};
      }
      await writeFile(proof, JSON.stringify(original), {flag: 'wx'});
    }
    console.log(JSON.stringify({transport, phase, pid: process.pid, status: terminal.status, calls,
      ...(denied ? {terminalCode: terminal.terminal_error?.code, physicalStop: terminal.control?.physical_stop} : {}),
      ref: run.ref, rows}));
  } finally { await client.close(); }
}

const databaseName = 'acquired-records-' + transport + suffix + '.duckdb';
const adoptedDatabase = join(directory, databaseName);
const withheldDatabase = adoptedDatabase + '.withheld';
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
      transport, certificate, '--acquired-duckdb=' + database, ...(denied ? ['--restricted-acquired-source'] : [])],
      {timeout: 45_000, stdio: 'inherit'});
  } else {
    // The retained public Result must be readable with the adopted DuckDB absent.
    await rename(adoptedDatabase, withheldDatabase);
  }
  try {
    if (transport === 'local') {
      await exercise({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}}, providerPort);
    } else {
      const account = await readFile(join(directory, 'source', 'account.json'));
      const host = await openInstalledRemoteHttpHost({directory, authorization: {
        principal: 'operator', connection: 'cli', realization: 'duckdb-acquired',
        currentAccount: subject => subject === 'operator' ? account : undefined,
      }, authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined});
      const server = createServer(tls, host.handler);
      try {
        const port = await listen(server);
        await exercise({mode: 'remote', durability: 'durable', token: 'fixture-token',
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
  if (denied) assert.equal(calls, 0, 'no request for the restricted input, even on refusal or cleanup');
}
