// Runs in the installed application's directory in a fresh Node process.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFile, rename, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import {join, resolve} from 'node:path';
import {DuckDBInstance} from '@duckdb/node-api';
import {connect, type NodeConnectionOptions} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import type {RunReference} from '@actql/sdk';
import {expected, instructions, program} from './installed-acquired-infer-fixture.mjs';

const [transport, phase, adopter] = process.argv.slice(2);
assert(transport === 'local' || transport === 'remote');
assert(phase === 'submit' || phase === 'reread');
const directory = resolve('adopted-acquired-' + transport);
const certificate = resolve('remote.crt');
const tls = {cert: await readFile(certificate), key: await readFile('remote.key')};
const model = 'packed-acquired-risk-model';
const proof = join(directory, 'published-run.json');
const saved: {ref: RunReference; pid: number; port: number; runId: string; revision: number} | undefined =
  phase === 'reread' ? JSON.parse(await readFile(proof, 'utf8')) : undefined;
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
let providerFailure: unknown;
const provider = createServer(tls, async (request, response) => {
  calls++;
  try {
    assert.equal(phase, 'submit', 'a fresh reader must not send a Model request');
    assert.equal(calls, 1);
    assert.equal(request.method, 'POST');
    assert.equal(request.url, '/v1/chat/completions');
    assert.equal(request.headers.authorization, 'Bearer packed-infer-fixture-token');
    let wire = '';
    for await (const chunk of request) {
      wire += chunk;
      assert(Buffer.byteLength(wire) <= 1000);
    }
    const {model: selected, messages} = JSON.parse(wire);
    assert.equal(selected, model);
    assert.deepEqual(messages, [{role: 'system', content: instructions},
      {role: 'user', content: '{"text":"urgent"}'}]);
    response.writeHead(200, {'content-type': 'application/json'}).end(JSON.stringify({
      id: 'packed-acquired-request', model, object: 'chat.completion', created: 1,
      choices: [{index: 0, finish_reason: 'stop',
        message: {role: 'assistant', content: '{"reason":null,"risk":"high"}'}}],
      usage: {prompt_tokens: 1, completion_tokens: 2, total_tokens: 3},
    }));
  } catch (error) {
    providerFailure = error;
    response.destroy();
  }
});

async function exercise(options: NodeConnectionOptions, port: number) {
  const client = await connect(options);
  try {
    const signal = AbortSignal.timeout(45_000);
    const run = saved === undefined
      ? await client.start(program, {requestId: 'adopted-acquired-' + transport, signal})
      : await client.attach(saved.ref, {signal});
    const terminal = saved === undefined ? await run.wait({signal}) : await run.status({signal});
    assert.equal(terminal.status, 'succeeded');
    assert.equal(terminal.result_availability?.answer?.reason, 'confirmed_present');
    if (saved !== undefined) {
      assert.deepEqual(run.ref, saved.ref);
      assert.equal(terminal.run_id, saved.runId);
      assert.equal(terminal.revision, saved.revision);
    }
    const result = run.result('answer');
    const description = await result.describe({signal});
    assert.deepEqual(description.ref, run.ref);
    assert.equal(description.resultName, 'answer');
    assert.deepEqual(await result.all({signal}), expected);
    const reader = result.rows({signal});
    const rows = [];
    for await (const row of reader) rows.push(row);
    assert.deepEqual(rows, expected);
    assert.equal(reader.state(), 'complete');
    assert.equal(calls, saved === undefined ? 1 : 0);
    if (saved === undefined) {
      await writeFile(proof, JSON.stringify({ref: run.ref, pid: process.pid, port,
        runId: terminal.run_id, revision: terminal.revision}), {flag: 'wx'});
    }
    console.log(JSON.stringify({transport, phase, pid: process.pid, status: terminal.status, calls, ref: run.ref, rows}));
  } finally { await client.close(); }
}

const databaseName = 'acquired-records-' + transport + '.duckdb';
const adoptedDatabase = join(directory, databaseName);
const withheldDatabase = adoptedDatabase + '.withheld';
try {
  const providerPort = await listen(provider, saved?.port);
  if (phase === 'submit') {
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
    if (phase === 'reread') await rename(withheldDatabase, adoptedDatabase);
  }
} finally {
  await close(provider);
  if (providerFailure !== undefined) throw providerFailure;
}
