import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {createHash, createPrivateKey, createPublicKey, sign} from 'node:crypto';
import {once} from 'node:events';
import {writeFileSync} from 'node:fs';
import {readFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {mock, type TestContext} from 'node:test';
import tls, {getCACertificates, setDefaultCACertificates, type ConnectionOptions} from 'node:tls';
import {fileURLToPath} from 'node:url';
import type {Client, RunReference, RunState} from '@actql/sdk';
import {stopAfterCommittedEffectReceipt} from '../../../../scripts/fixtures/committed-effect-approval.fixture.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import type {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';

export const providerHostname = 'storage.googleapis.com';
const committedDeleteResponseExit = 77;
const token = 'gcs-reviewer-token';
export type ProviderSocket = Readonly<{origin: string; ca: Buffer}>;
export type GcsHost = Readonly<{directory: string; operatorHome: string; account: string; principal: string;
  connection: string; certificates: Awaited<ReturnType<typeof fixtureCertificates>>}>;
type Transport = 'local' | 'https';
type DeleteProcess = Readonly<{host: GcsHost; provider: ProviderSocket; transport: Transport; ref: RunReference;
  held: RunState; rows: readonly {name: string}[]}> &
  ({step: 'cut'; leaseMark: string; afterReceipt?: boolean} |
    {step: 'recover' | 'cold'; now: number; expected?: 'failed' | 'succeeded'});
type ResolveSecret = () => Promise<string>;

export function redirectProviderSocket(socket: ProviderSocket, tracker: TestContext['mock']) {
  const connect = tls.connect;
  const endpoint = new URL(socket.origin);
  // Undici owns the Effect exchange. Route its socket while preserving the
  // admitted origin and verifying the original GCS TLS name.
  const redirect = tracker.method(tls, 'connect', (...args: unknown[]) => {
    const [options, ...rest] = args;
    assert(options !== null && typeof options === 'object');
    const selected = options as ConnectionOptions;
    if (selected.host === '127.0.0.1' || selected.host === 'localhost') {
      return Reflect.apply(connect, tls, args);
    }
    assert.equal(selected.host, providerHostname);
    assert.equal(selected.servername, providerHostname);
    assert.equal(Number(selected.port), 443);
    assert.notEqual(selected.rejectUnauthorized, false);
    assert.equal(selected.socket, undefined);
    return Reflect.apply(connect, tls, [{...selected, host: endpoint.hostname,
      port: Number(endpoint.port), ca: socket.ca}, ...rest]);
  });
  syncBuiltinESMExports();
  return () => { redirect.mock.restore(); syncBuiltinESMExports(); };
}

export async function openGcsLocal({directory}: GcsHost, resolveEffectSecret: ResolveSecret, resolveSourceSecret?: ResolveSecret) {
  const {connect} = await import('@actql/node');
  return connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, resolveEffectSecret, ...(resolveSourceSecret === undefined ? {} : {resolveSourceSecret})}});
}

export async function openGcsHttps({directory, account, principal, connection, certificates: {cert, key}}: GcsHost,
    resolveEffectSecret: ResolveSecret) {
  const {openAdoptedSalesforceHttps: openAdoptedHttps} =
    await import('../../salesforce/test/adopted-salesforce-source.fixture.mjs');
  const host = await openAdoptedHttps({directory, resolveEffectSecret,
    authenticate: header => header === `Bearer ${token}` ? principal : undefined,
    authorization: {principal, connection, realization: 'source-free-values',
      currentAccount: name => name === principal ? Buffer.from(account) : undefined}}, {cert, key});
  return {close: host.close, client: () => host.client(token)};
}

export async function approveDelete({directory, principal}: GcsHost, reviewer: Client, ref: RunReference, held: RunState) {
  assert.ok(held.checkpoint);
  const {items} = await reviewer.checkpoints({checkpointId: held.checkpoint.checkpoint_id});
  assert.equal(items.length, 1);
  const [checkpoint] = items;
  assert.equal(checkpoint.kind, 'effect_set');
  assert.equal(checkpoint.checkpointCid, held.checkpoint.checkpoint_cid);
  const signingKey = createPrivateKey(await readFile(join(directory, 'state', 'local-signing-key.pem')));
  const publicKey = createPublicKey(signingKey).export({format: 'der', type: 'spki'}).subarray(-32);
  const keyId = 'sha256:' + createHash('sha256').update(canonicalJson({version: 'actql-local-signing-public-key/0.1',
    algorithm: 'ed25519', public_key: publicKey.toString('base64')})).digest('hex');
  const approval = await reviewer.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer: {
    keyId, reviewerId: principal, authorityScopeCid: ref.authorityScopeCid,
    sign: bytes => sign(null, bytes, signingKey),
  }});
  assert.deepEqual(approval.results.map(item => item.status), ['committed']);
}

// Select only the physical response COMMIT before the original dispatch has
// a receipt. The new process receives the original lease expiry as its clock input.
function stopAfterDeleteResponse(directory: string, ref: RunReference, leaseMark: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    const result = execute.call(this, sql);
    if (sql !== 'COMMIT' || this.location('main') !== journal) return result;
    const row = this.prepare(`SELECT json_extract(CAST(run.body AS TEXT), '$.checkpoint') AS checkpoint
      FROM actql_records AS run
      JOIN actql_records AS entry ON entry.namespace = 'client_effect_ledger_entries'
        AND run.record_key = json_extract(CAST(entry.body AS TEXT), '$.logical_request_scope_cid')
      JOIN actql_records AS meta ON meta.namespace = 'client_effect_response_meta'
        AND meta.record_key = json_extract(CAST(entry.body AS TEXT), '$.self_cid')
      JOIN actql_records AS raw ON raw.namespace = 'client_effect_response_bytes'
        AND raw.record_key = run.record_key || '/' || substr(CAST(meta.body AS TEXT), -64)
      WHERE run.namespace = 'client_runs'
        AND json_extract(CAST(entry.body AS TEXT), '$.state') = 'dispatching'
        AND json_extract(json_extract(CAST(run.body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
        AND NOT EXISTS (SELECT 1 FROM actql_records AS receipt WHERE receipt.namespace = 'client_effect_row_receipt'
          AND json_extract(CAST(receipt.body AS TEXT), '$.dispatch_entry_cid') = meta.record_key)`)
      .get(ref.runDefinitionCid);
    if (row === undefined) return result;
    assert(typeof row.checkpoint === 'string');
    const {resume_intent: intent} = JSON.parse(row.checkpoint);
    const resume = JSON.parse(intent);
    assert.equal(resume.state, 'claimed');
    const expiry = Number(resume.lease_expires_ms);
    assert.ok(Number.isSafeInteger(expiry) && expiry > Date.now());
    writeFileSync(leaseMark, String(expiry), {flag: 'wx', mode: 0o600});
    process.exit(committedDeleteResponseExit);
  };
}

export async function deleteInNewProcess(input: DeleteProcess) {
  const child = fork(fileURLToPath(import.meta.url), ['gcs-delete-restart'], {
    env: {...process.env, HOME: input.host.operatorHome}, serialization: 'advanced',
  });
  const closed = once(child, 'close');
  const completed = once(child, 'close', {signal: AbortSignal.timeout(45_000)});
  let state: RunState | undefined;
  child.once('message', message => { state = message as RunState; });
  try {
    const pid = child.pid;
    assert.ok(pid !== undefined);
    assert.notEqual(pid, process.pid);
    child.send(input);
    assert.deepEqual(await completed, [input.step === 'cut' ? committedDeleteResponseExit : 0, null]);
    if (input.step !== 'cut') assert.equal(state?.run_id, input.held.run_id);
    return {pid, state};
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await closed;
  }
}

async function runDeleteProcess(input: DeleteProcess) {
  const {host, ref, provider, transport, held, rows} = input;
  setDefaultCACertificates([...getCACertificates('default'), host.certificates.ca.toString('utf8')]);
  const restoreSocket = redirectProviderSocket(provider, mock);
  if (input.step !== 'cut') mock.timers.enable({apis: ['Date'], now: input.now});
  let secretUses = 0;
  const resolveSecret = async () => {
    secretUses++;
    return 'test-gcs-access-token';
  };
  let https: Awaited<ReturnType<typeof openGcsHttps>> | undefined;
  let client: Client | undefined;
  try {
    if (transport === 'https') {
      https = await openGcsHttps(host, resolveSecret);
      client = await https.client();
    } else {
      client = await openGcsLocal(host, resolveSecret);
    }
    const run = await client.attach(ref);
    assert.deepEqual(run.ref, ref);
    const before = await run.status();
    assert.equal(before.run_id, held.run_id);
    if (input.step === 'cut') {
      assert.equal(before.status, 'waiting_checkpoint');
      assert.deepEqual(before.checkpoint, held.checkpoint);
      if (input.afterReceipt) {
        stopAfterCommittedEffectReceipt(host.directory, ref.runDefinitionCid, input.leaseMark);
      } else {
        stopAfterDeleteResponse(host.directory, ref, input.leaseMark);
      }
      await approveDelete(host, client, ref, held);
      await run.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
      assert.fail('GCS DELETE must stop at the selected Effect COMMIT');
    }
    const expected = input.expected ?? 'succeeded';
    if (input.step === 'recover') {
      assert.equal(before.status, 'resuming');
      await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    } else {
      assert.equal(before.status, expected);
    }
    const settled = await run.reconcile({signal: AbortSignal.timeout(15_000)});
    assert.equal(settled.run_id, held.run_id);
    assert.equal(settled.status, expected, JSON.stringify(settled));
    if (expected === 'failed') {
      assert.equal(settled.control?.physical_stop, 'confirmed');
      await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    } else {
      assert.deepEqual(await run.result('answer').all(), rows);
      assert.equal(secretUses, 0);
    }
    const observed = await run.status();
    assert.equal(observed.result_available, expected === 'succeeded');
    if (input.step === 'cold') {
      assert.equal(observed.revision, before.revision);
      assert.deepEqual(observed.control, before.control);
    }
    return observed;
  } finally {
    try { await client?.close(); } finally {
      try { await https?.close(); } finally { restoreSocket(); }
    }
  }
}

if (process.argv[2] === 'gcs-delete-restart') {
  const [input] = await once(process, 'message') as [DeleteProcess];
  const state = await runDeleteProcess(input);
  await new Promise<void>((resolve, reject) => {
    process.send!(state, error => error ? reject(error) : resolve());
  });
  process.disconnect?.();
}
