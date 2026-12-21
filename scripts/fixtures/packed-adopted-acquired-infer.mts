// Runs in the installed application's directory in a fresh Node process.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFile, rename, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import {join, resolve} from 'node:path';
import {DuckDBInstance} from '@duckdb/node-api';
import {ClientError, connect, type NodeConnectionOptions} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import type {RunReference} from '@actql/sdk';
import {expected, instructions, program} from './installed-acquired-infer-fixture.mjs';
import {packedInferHttpPeer} from './packed-infer-http-peer.mjs';

const [transport, phase, adopter] = process.argv.slice(2);
assert(transport === 'local' || transport === 'remote');
assert(phase === 'submit' || phase === 'reread' || phase === 'usage' || phase === 'usage-reread');
const usage = phase === 'usage' || phase === 'usage-reread';
const reread = phase === 'reread' || phase === 'usage-reread';
const directory = resolve('adopted-acquired-' + transport + (usage ? '-usage' : ''));
const certificate = resolve('remote.crt');
const tls = {cert: await readFile(certificate), key: await readFile('remote.key')};
const model = 'packed-acquired-risk-model';
const proof = join(directory, 'terminal-run.json');
const saved: {ref: RunReference; pid: number; port: number; runId: string; revision: number} | undefined =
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
  assert.equal(text, 'urgent');
  return {id: 'packed-acquired-request', risk: 'high', completionTokens: usage ? 1000 : 2};
}, {model, instructions});
const provider = peer.server;

async function exercise(options: NodeConnectionOptions, port: number) {
  const client = await connect(options);
  try {
    const signal = AbortSignal.timeout(45_000);
    let run;
    if (saved === undefined) {
      const submissionRef = client.newSubmission({nonce: 'packed-acquired-infer'});
      try {
        run = await client.start(program, {submissionRef, signal});
      } catch (error) {
        if (!usage || !(error instanceof ClientError) || error.code !== 'SubmissionUnknown') throw error;
        const lookup = await client.lookupSubmission(submissionRef, {signal});
        assert.equal(lookup.kind, 'ready');
        run = await client.attach(lookup.admission.ref, {signal});
      }
    } else {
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
      await writeFile(proof, JSON.stringify({ref: run.ref, pid: process.pid, port,
        runId: terminal.run_id, revision: terminal.revision}), {flag: 'wx'});
    }
    console.log(JSON.stringify({transport, phase, pid: process.pid, status: terminal.status, calls, ref: run.ref, rows}));
  } finally { await client.close(); }
}

const databaseName = 'acquired-records-' + transport + (usage ? '-usage' : '') + '.duckdb';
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
      transport, certificate, '--acquired-duckdb=' + database], {timeout: 45_000, stdio: 'inherit'});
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
}
