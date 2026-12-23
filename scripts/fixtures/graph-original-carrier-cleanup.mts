import assert from 'node:assert/strict';
import fs from 'node:fs';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {syncBuiltinESMExports} from 'node:module';
import type {AddressInfo} from 'node:net';
import {dirname, join, relative} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import type {TestContext} from 'node:test';
import {fileURLToPath} from 'node:url';
import {connect, type Client} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';

// Inject the failure at the selected task's actual fixed-Store file.
// Keep that same allocation pending until the public owner retries return.
export function holdOriginalSnapshot(t: Pick<TestContext, 'mock'>, directory: string, task: number,
  failure: 'append' | 'seal') {
  const store = fs.realpathSync(join(directory, 'results'));
  const {openSync, closeSync, fsyncSync, linkSync, unlinkSync, writeSync} = fs;
  const directories = new Map<number, string>();
  const writers = new Map<number, string>();
  let body: string | undefined;
  let generation: string | undefined;
  let linked = 0, failures = 0, refused = 0, allowReturn = false;
  const fault = (message: string) => Object.assign(new Error(message), {code: 'EIO'});
  const retained = (key: string) => {
    const db = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
    try {
      const record = db.prepare(`SELECT
        (SELECT CAST(body AS TEXT) FROM actql_records
          WHERE namespace = 'publication_result_staging' AND record_key = ?) AS original,
        (SELECT reserved_bytes FROM actql_capacity
          WHERE namespace = 'publication_payload' AND reservation_key = ?) AS reservedBytes`)
        .get(key, 'stage-' + key.slice('sha256:'.length));
      return {original: typeof record?.original === 'string' ? record.original.split('|') : undefined,
        reservedBytes: Number(record?.reservedBytes ?? 0)};
    } finally {
      db.close();
    }
  };
  const selected = (path: string) => {
    const key = /^alloc-([0-9a-f]{64})-1[/\\](?:stage|output)-graph$/u.exec(relative(store, path))?.[1];
    if (key === undefined) return undefined;
    const cid = 'sha256:' + key;
    const {original} = retained(cid);
    return original?.[0] === 'carrier' && original[2] === String(task) ? cid : undefined;
  };
  t.mock.method(fs, 'openSync', (...args: Parameters<typeof openSync>) => {
    const fd = openSync(...args);
    const [path, flags] = args;
    if (typeof path === 'string' && typeof flags === 'number') {
      if (flags & fs.constants.O_DIRECTORY) directories.set(fd, path);
      if (failure === 'append' && path.endsWith('/stage-graph')) writers.set(fd, path);
    }
    return fd;
  });
  t.mock.method(fs, 'closeSync', (fd: number) => {
    closeSync(fd);
    directories.delete(fd);
    writers.delete(fd);
  });
  t.mock.method(fs, 'writeSync', (...args: Parameters<typeof writeSync>) => {
    const path = writers.get(args[0]);
    const cid = path === undefined ? undefined : selected(path);
    if (cid !== undefined && path !== undefined) {
      assert.equal(failures, 0);
      body = path;
      generation = cid;
      failures++;
      throw fault('Original Graph Relation snapshot append failed');
    }
    return writeSync(...args);
  });
  t.mock.method(fs, 'linkSync', (from: fs.PathLike, to: fs.PathLike) => {
    linkSync(from, to);
    if (typeof to !== 'string' || !to.endsWith('/output-graph')) return;
    linked++;
    const cid = failure === 'seal' ? selected(to) : undefined;
    if (cid !== undefined) {
      assert.equal(body, undefined);
      body = to;
      generation = cid;
    }
  });
  t.mock.method(fs, 'fsyncSync', (fd: number) => {
    fsyncSync(fd);
    if (failure === 'seal' && body && failures === 0 && directories.get(fd) === dirname(body) &&
        !fs.existsSync(join(dirname(body), 'stage-graph'))) {
      assert.ok(fs.statSync(body).size > 0);
      failures++;
      throw fault('Graph seal acknowledgement lost after syncing the original allocation');
    }
  });
  t.mock.method(fs, 'unlinkSync', (path: fs.PathLike) => {
    if (!allowReturn && failures > 0 && body &&
        typeof path === 'string' && dirname(path) === dirname(body)) {
      refused++;
      throw fault('Original Graph allocation return is pending');
    }
    unlinkSync(path);
  });
  syncBuiltinESMExports();
  return {
    allowReturn() { allowReturn = true; },
    stop() { t.mock.restoreAll(); syncBuiltinESMExports(); },
    status() {
      return {linked, failures, refused, body, present: body !== undefined && fs.existsSync(body),
        ...(generation === undefined ? {original: undefined, reservedBytes: 0} : retained(generation))};
    },
  };
}

export async function checkOriginalSnapshotCleanup(t: TestContext, mode: 'local' | 'remote',
  directory: string, sample: {text: string; results: object}, task: number, failure: 'append' | 'seal',
  tls: (() => Promise<{ca: Buffer; siteKey: Buffer; siteCertificate: Buffer}>) | undefined,
) {
  const fault = holdOriginalSnapshot(t, directory, task, failure);
  const starts: string[] = [];
  const observe: NonNullable<Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['observe']> =
    (operation, detail) => {
      if (operation === 'physical_start_reserved') starts.push(detail.ref.runDefinitionCid);
    };
  let client: Client | undefined, host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  const previousCAs = getCACertificates('default');
  const closeOwner = () => host === undefined ? client?.close() : host.close();
  t.after(async () => {
    fault.allowReturn();
    try {
      await closeOwner();
      if (host !== undefined) await client?.close();
    } finally {
      fault.stop();
      if (server?.listening) {
        server.closeAllConnections();
        await new Promise<void>(resolve => server!.close(() => resolve()));
      }
      setDefaultCACertificates(previousCAs);
    }
  });
  if (mode === 'local') {
    client = await connect({mode, owner: 'local', installation: {directory, authorization: {observe}}});
  } else {
    const material = await tls!();
    setDefaultCACertificates([...previousCAs, material.ca.toString('utf8')]);
    const account = await readFile(join(directory, 'source/account.json'));
    host = await openInstalledRemoteHttpHost({directory, authorization: {
      principal: 'operator', connection: 'cli', realization: 'source-free-values',
      currentAccount: subject => subject === 'operator' ? account : undefined, observe,
    }, authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined});
    server = createServer({key: material.siteKey, cert: material.siteCertificate}, host.handler);
    await new Promise<void>((resolve, reject) => {
      server!.once('error', reject);
      server!.listen(0, '127.0.0.1', resolve);
    });
    client = await connect({mode, endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
      token: 'fixture-token'});
  }
  const document = JSON.parse(sample.text);
  document.id += `-${failure}-${mode}`;
  const options = {format: 'json' as const, submissionRef: client.newSubmission({
    nonce: `graph-snapshot-${failure}-${mode}`,
  })};
  const source = JSON.stringify(document);
  const run = await client.startSource(source, options);
  const state = await run.wait({signal: AbortSignal.timeout(15_000)});
  assert.equal(state.status, 'needs_reconciliation');
  assert.deepEqual(state.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
  assert.equal(state.control!.physical_stop, 'unknown');
  const original = fault.status();
  assert.equal(original.failures, 1);
  assert.ok(original.refused > 0);
  assert.ok(original.present);
  assert.deepEqual(original.original?.slice(0, 3), ['carrier', run.ref.runDefinitionCid, String(task)]);
  assert.ok(original.reservedBytes > 0, 'the same original holds its Store reservation');
  for (const name of Object.keys(sample.results)) {
    assert.equal(state.result_availability[name].state, 'unavailable');
    await assert.rejects(run.result(name).all());
  }
  assert.deepEqual((await client.startSource(source, options)).ref, run.ref);
  assert.equal((await run.status()).status, 'needs_reconciliation');
  const observed = await run.reconcile();
  assert.equal(observed.status, 'needs_reconciliation');
  assert.deepEqual(observed.next_action, state.next_action);
  assert.deepEqual(fault.status(), original, 'observations keep the same physical owner without retrying the task');
  await assert.rejects(async () => closeOwner());
  assert.equal(fault.status().present, true);
  assert.deepEqual(fault.status().original, original.original);
  assert.equal(fault.status().reservedBytes, original.reservedBytes);
  fault.allowReturn();
  await closeOwner();
  assert.deepEqual(starts, [run.ref.runDefinitionCid]);
  assert.equal(fault.status().linked, original.linked);
  assert.equal(fault.status().failures, 1);
  assert.equal(fault.status().present, false);
  assert.equal(fault.status().original, undefined);
  assert.equal(fault.status().reservedBytes, 0);
  assert.equal(fs.existsSync(dirname(original.body!)), false);
}
