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

// Inject a lost acknowledgement after the actual directory sync of the
// selected task's sealed Graph. Keep only that allocation's return pending.
function holdOriginalCarrier(t: TestContext, directory: string, task: number) {
  const store = fs.realpathSync(join(directory, 'results'));
  const {openSync, closeSync, fsyncSync, linkSync, unlinkSync} = fs;
  const directories = new Map<number, string>();
  let sealed: string | undefined;
  let generation: string | undefined;
  let linked = 0, acknowledged = 0, refused = 0, allowReturn = false;
  const fault = (message: string) => Object.assign(new Error(message), {code: 'EIO'});
  const retained = (key: string) => {
    const db = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
    try {
      const record = db.prepare(`SELECT CAST(body AS TEXT) AS original FROM actql_records
        WHERE namespace = 'publication_result_staging' AND record_key = ?`).get(key);
      return typeof record?.original === 'string' ? record.original.split('|') : undefined;
    } finally {
      db.close();
    }
  };
  t.mock.method(fs, 'openSync', (...args: Parameters<typeof openSync>) => {
    const fd = openSync(...args);
    const [path, flags] = args;
    if (typeof path === 'string' && typeof flags === 'number' && (flags & fs.constants.O_DIRECTORY)) {
      directories.set(fd, path);
    }
    return fd;
  });
  t.mock.method(fs, 'closeSync', (fd: number) => { closeSync(fd); directories.delete(fd); });
  t.mock.method(fs, 'linkSync', (from: fs.PathLike, to: fs.PathLike) => {
    linkSync(from, to);
    if (typeof to !== 'string') return;
    const key = /^alloc-([0-9a-f]{64})-1[/\\]output-graph$/u.exec(relative(store, to))?.[1];
    if (key === undefined) return;
    linked++;
    const original = retained('sha256:' + key);
    if (original?.[0] === 'carrier' && original[2] === String(task)) {
      assert.equal(sealed, undefined);
      sealed = to;
      generation = 'sha256:' + key;
    }
  });
  t.mock.method(fs, 'fsyncSync', (fd: number) => {
    fsyncSync(fd);
    if (sealed && acknowledged === 0 && directories.get(fd) === dirname(sealed) &&
        !fs.existsSync(join(dirname(sealed), 'stage-graph'))) {
      assert.ok(fs.statSync(sealed).size > 0);
      acknowledged++;
      throw fault('Graph seal acknowledgement lost after syncing the original allocation');
    }
  });
  t.mock.method(fs, 'unlinkSync', (path: fs.PathLike) => {
    if (!allowReturn && acknowledged > 0 && sealed &&
        typeof path === 'string' && dirname(path) === dirname(sealed)) {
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
      return {linked, acknowledged, refused, sealed, present: sealed !== undefined && fs.existsSync(sealed),
        original: generation === undefined ? undefined : retained(generation)};
    },
  };
}

export async function checkOriginalCarrierCleanup(t: TestContext, mode: 'local' | 'remote',
  directory: string, sample: {text: string; results: object},
  tls: (() => Promise<{ca: Buffer; siteKey: Buffer; siteCertificate: Buffer}>) | undefined,
) {
  const fault = holdOriginalCarrier(t, directory, 3);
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
  document.id += `-seal-${mode}`;
  const options = {format: 'json' as const, submissionRef: client.newSubmission({
    nonce: `graph-carrier-seal-${mode}`,
  })};
  const source = JSON.stringify(document);
  const run = await client.startSource(source, options);
  const state = await run.wait({signal: AbortSignal.timeout(15_000)});
  assert.equal(state.status, 'needs_reconciliation');
  assert.deepEqual(state.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
  assert.equal(state.control!.physical_stop, 'unknown');
  const original = fault.status();
  assert.equal(original.acknowledged, 1);
  assert.ok(original.refused > 0);
  assert.ok(original.present);
  assert.deepEqual(original.original?.slice(0, 3), ['carrier', run.ref.runDefinitionCid, '3']);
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
  fault.allowReturn();
  await closeOwner();
  assert.deepEqual(starts, [run.ref.runDefinitionCid]);
  assert.equal(fault.status().linked, original.linked);
  assert.equal(fault.status().acknowledged, 1);
  assert.equal(fault.status().present, false);
  assert.equal(fault.status().original, undefined);
  assert.equal(fs.existsSync(dirname(original.sealed!)), false);
}
