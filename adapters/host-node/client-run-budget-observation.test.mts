import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {once} from 'node:events';
import {mkdtemp, realpath, rm} from 'node:fs/promises';
import {createServer} from 'node:https';
import {registerHooks} from 'node:module';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import test from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect} from '../../packages/sdk/index.mjs';
import {createHostObservationConnection} from '../host-common/observation.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';

type BindStatus = typeof import('./client-values-run-state.mjs').bindNodeValuesRunState;
type Status = ReturnType<BindStatus>;
type Operation = Parameters<Status>[0];
type Probe = {
  beforeConfirm?: () => void;
  confirmations: number[];
  projections: number[];
  ownerProjections: number;
  reads: number;
};

let probe: Probe | undefined;
const key = 'actql.test.run-budget-observation';
const hooks = {
  status(original: Status, operation: Operation) {
    const active = probe;
    if (active === undefined) return original(operation);
    let frame = -1;
    return original({...operation,
      async observe(...args) {
        const evidence = await operation.observe(...args);
        const selected = ++frame;
        active.confirmations[selected] = 0;
        active.projections[selected] = 0;
        if (selected === 0) active.beforeConfirm?.();
        return {...evidence, withCurrent<Value extends SynchronousRuntimeData>(use: () => Value) {
          active.confirmations[selected]++;
          return evidence.withCurrent(use);
        }};
      },
      commonStatus: {...operation.commonStatus, fund(...args) {
        active.projections[frame]++;
        return operation.commonStatus.fund(...args);
      }},
    });
  },
  project() { if (probe !== undefined) probe.ownerProjections++; },
};
Object.assign(globalThis, {[Symbol.for(key)]: hooks});

function instrument(path: string, name: string, body: string) {
  const url = new URL(path, import.meta.url).href;
  return [url, 'data:text/javascript,' + encodeURIComponent(`
    import { ${name} as original } from ${JSON.stringify(url)};
    export * from ${JSON.stringify(url)};
    const hooks = globalThis[Symbol.for(${JSON.stringify(key)})];
    export function ${name}(...args) { ${body} }
  `)] as const;
}

const replacements = new Map([
  instrument('./client-values-run-state.mjs', 'bindNodeValuesRunState',
    'const status = original(...args); return operation => hooks.status(status, operation);'),
  instrument('../host-common/run-state-observation.mjs', 'issueInstalledRunObservationKey',
    'hooks.project(); return original(...args);'),
]);
const loader = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  const replacement = replacements.get(resolved.url);
  return replacement !== undefined && context.parentURL !== replacement
    ? {...resolved, url: replacement, shortCircuit: true} : resolved;
}});
const {openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
loader.deregister();

test('HTTPS budget status authorizes before reading and projects only the current Run frame', async t => {
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-budget-observation-')));
  const cleanupRoot = () => rm(root, {recursive: true, force: true});
  for (const method of ['get', 'all', 'iterate'] as const) {
    const read = StatementSync.prototype[method];
    t.mock.method(StatementSync.prototype, method, function(this: StatementSync, ...args: unknown[]) {
      if (probe !== undefined && /\bFROM\s+(?:main\.)?actql_records\b/iu.test(this.sourceSQL)) probe.reads++;
      return Reflect.apply(read, this, args);
    });
  }
  const owner = userInfo().username;
  const keys = generateKeyPairSync('ed25519');
  const accountConfiguration = JSON.stringify({version: 'actql-execution-account-config/0.1',
    account_id: 'budget-observation', entries: [
      {entry_id: 'owner-run', outcome: 'allow', exclusions: [], principal: {any_of: [owner]},
        connection: {any_of: ['actql-remote-host']}, resource: {any_of: ['run']}, operation: {any_of: ['read']}},
      {entry_id: 'owner-start', outcome: 'allow', exclusions: [], principal: {any_of: [owner]},
        connection: {all: true}, resource: {all: true}, operation: {any_of: ['write']}},
    ]});
  const fault = Object.assign(new Error('Budget exhausted during Compute'), {primaryDiagnostic: {
    code: 'MoonBitHostFailure', phase: 'local_managed_advance', kind: 'resource', task: 0,
    dimension: 'retained_bytes', budget: {requested: '19', remaining: '7', policy: '512',
      requestedIsLowerBound: false},
  }});
  const directory = join(root, 'host');
  const observation = createHostObservationConnection({include: ['run'], deliver() {}});
  const host = await openInstalledRemoteHttpHost({directory, workspaceId: 'budget',
    authenticate: header => header === 'Bearer observer' ? owner : header === 'Bearer other' ? 'other-principal' : undefined,
    observation: observation as unknown as NonNullable<Parameters<typeof openInstalledRemoteHttpHost>[0]['observation']>,
    authorization: {accountConfiguration,
      hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: owner,
        publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
      async faultInjection(step: string) { if (step === 'local_compute_advanced') throw fault; },
    }}).catch(async error => {
      await cleanupRoot();
      throw error;
    });
  const certificates = await fixtureCertificates(root);
  const trust = getCACertificates('default');
  setDefaultCACertificates([...trust, certificates.ca.toString('utf8')]);
  const server = createServer({key: certificates.key, cert: certificates.cert}, host.handler);
  let foreign = false;
  const originalFetch = globalThis.fetch;
  t.mock.method(globalThis, 'fetch', (input: Parameters<typeof fetch>[0], init?: RequestInit) => {
    if (!foreign) return originalFetch(input, init);
    const headers = new Headers(init?.headers);
    headers.set('authorization', 'Bearer other');
    return originalFetch(input, {...init, headers});
  });
  let client: Awaited<ReturnType<typeof connect>> | undefined;
  t.after(async () => {
    probe = undefined;
    try {
      await client?.close();
      if (server.listening) {
        const closed = once(server, 'close');
        server.close();
        server.closeAllConnections();
        await closed;
      }
      await host.close();
    } finally {
      setDefaultCACertificates(trust);
      Reflect.deleteProperty(globalThis, Symbol.for(key));
      await cleanupRoot();
    }
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert(address && typeof address === 'object');
  client = await connect(`actql://127.0.0.1:${address.port}/budget`, {token: 'observer'});
  const program = {version: 'actql/0.1', id: 'budget-observation', stages: [{id: 'input', inputs: {},
    steps: [{as: 'rows', values: {schema: {id: {type: 'number', nullable: false}},
      rows: Array.from({length: 1024}, (_, id) => ({id}))}}],
    results: {ordered: {from: 'rows', fields: ['id'], order_by: [{id: 'desc'}]}}}],
  results: {answer: {from: {stage: 'input', result: 'ordered'}}}};
  const run = await client.startSource(JSON.stringify(program), {format: 'json',
    submissionRef: client.newSubmission({nonce: 'budget-observation'})});
  const failed = await run.wait({signal: AbortSignal.timeout(10_000)});
  assert.equal(failed.status, 'failed');
  assert.equal(failed.control?.physical_stop, 'confirmed');
  assert.match(failed.terminal_error?.message ?? '', /dimension=retained_bytes;.*remaining=7/u);

  const begin = (beforeConfirm?: () => void): Probe =>
    probe = {beforeConfirm, confirmations: [], projections: [], ownerProjections: 0, reads: 0};
  let observed = begin();
  foreign = true;
  try {
    await assert.rejects(run.status(), {code: 'ClientConnectionDenied'});
    assert.equal(observed.reads, 0);
    assert.deepEqual(observed.projections, []);
    assert.equal(observed.ownerProjections, 0);
  } finally { foreign = false; probe = undefined; }

  observed = begin();
  const stable = await run.status();
  probe = undefined;
  assert.equal(stable.terminal_error?.message, failed.terminal_error?.message);
  assert.ok(observed.reads > 0);
  assert.ok(observed.confirmations[0] >= 2);
  assert.deepEqual(observed.projections, [1]);
  assert.equal(observed.ownerProjections, 1);

  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile));
  try {
    const before = database.prepare("SELECT revision FROM actql_records WHERE namespace = 'client_runs'").get();
    assert(typeof before?.revision === 'number');
    observed = begin(() => {
      // Advance the retained Run's physical revision after its observation but
      // before the original observer re-reads it. Keep the Run data identical.
      const change = database.prepare("UPDATE actql_records SET revision = revision + 1 WHERE namespace = 'client_runs' AND revision = ?")
        .run(before.revision);
      assert.equal(change.changes, 1);
    });
    const fresh = await run.status().finally(() => { probe = undefined; });
    assert.equal(fresh.run_id, stable.run_id);
    assert.equal(fresh.status, 'failed');
    assert.ok(fresh.control!.revision > stable.control!.revision);
    assert.deepEqual(observed.projections, [0, 1], 'only the retried frame was projected');
    assert.equal(observed.ownerProjections, 1);
    assert.ok(observed.reads >= 2);
    t.diagnostic(JSON.stringify({confirmations: observed.confirmations, projections: observed.projections,
      ownerProjections: observed.ownerProjections}));
  } finally {
    database.close();
  }
});
