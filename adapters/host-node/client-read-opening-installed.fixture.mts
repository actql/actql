import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {realpath, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {registerHooks} from 'node:module';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect} from '../../packages/sdk/index.mjs';
import type {WireRunRef} from '../../packages/client-wire/index.js';
import type {prepareLocalPayloadReader} from '../connectors/local/site/root-payload-reader.mjs';
import type {createLocalReadAuthorizations} from './local-result-authorization.mjs';

const {directory, entrance, phase, output, ref, attemptId} = JSON.parse(process.argv[2]) as {
  directory: string; entrance: 'local' | 'https'; phase?: 'before-commit' | 'after-commit';
  output: string; ref?: WireRunRef; attemptId?: string;
};
const hostDirectory = join(await realpath(directory), 'host');
const journalPath = join(hostDirectory, 'state/client.sqlite3');
const principalId = userInfo().username;
const idHash = (id: string) => createHash('sha256').update(id).digest('hex');
const keys = generateKeyPairSync('ed25519');
const originalExec = DatabaseSync.prototype.exec;
let armed: string | undefined;
let allow = true, physicalStarts = 0, lost = 0, readers = 0;

// The pending transaction must contain this SDK attempt's original START.
// A cold open, an unrelated read, or a later completion cannot trip the cut.
DatabaseSync.prototype.exec = function (this: DatabaseSync, sql: string) {
  if (armed !== undefined && sql === 'COMMIT' && this.location('main') === journalPath &&
      this.prepare("SELECT 1 FROM actql_records WHERE namespace='delivery_attempt' AND record_key=?")
        .get(idHash(armed)) !== undefined) {
    armed = undefined;
    lost++;
    if (phase === 'after-commit') Reflect.apply(originalExec, this, [sql]);
    throw new Error('InjectedDeliveryStartReply');
  }
  return Reflect.apply(originalExec, this, [sql]);
};

const readerModule = new URL('../connectors/local/site/root-payload-reader.mjs', import.meta.url);
const accessModule = new URL('./local-result-authorization.mjs', import.meta.url);
// Observe the real reader and refuse the same original authorization when
// asked by the test. Neither hook supplies a grant, payload, or lookup result.
const fixtureKey = Symbol.for('actql.test.combined.delivery.opening');
const fixture = globalThis as typeof globalThis & {[fixtureKey]?: object};
fixture[fixtureKey] = {
  prepareLocalPayloadReader(original: typeof prepareLocalPayloadReader): typeof prepareLocalPayloadReader {
    return (...args) => {
      const reader = original(...args);
      return Object.freeze({...reader, start(...input: Parameters<typeof reader.start>) {
        readers++;
        return reader.start(...input);
      }});
    };
  },
  createLocalReadAuthorizations(original: typeof createLocalReadAuthorizations): typeof createLocalReadAuthorizations {
    return (...args) => {
      const selected = original(...args);
      return Object.freeze({...selected, result: async (...input: Parameters<typeof selected.result>) =>
        allow ? selected.result(...input) : false});
    };
  },
};
function replacement(module: URL, name: string) {
  const original = JSON.stringify(new URL('?unwrapped', module).href);
  const wrapper = `
    export * from ${original};
    import {${name} as original} from ${original};
    export const ${name} = globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(fixtureKey))})].${name}(original);
  `;
  return 'data:text/javascript,' + encodeURIComponent(wrapper);
}
const mapped = new Map([[readerModule.href, replacement(readerModule, 'prepareLocalPayloadReader')],
  [accessModule.href, replacement(accessModule, 'createLocalReadAuthorizations')]]);
const hook = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  const url = mapped.get(resolved.url);
  return url === undefined ? resolved : {url, shortCircuit: true};
}});
const {connectEmbeddedLocal, openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
hook.deregister();
delete fixture[fixtureKey];

const authorization = {
  accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
    account_id: 'delivery-commit', entries: [{entry_id: 'author', outcome: 'allow', principal: {all: true},
      connection: {all: true}, resource: {all: true}, operation: {any_of: ['read', 'write']}, exclusions: []}]}),
  reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId,
    publicKey: keys.publicKey.export({type: 'spki' as const, format: 'pem' as const})}],
  hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8' as const, format: 'pem' as const})},
  faultInjection(stage: string) { if (stage === 'physical_start_reserved') physicalStarts++; },
};
const installation = {directory: hostDirectory, authorization};
const trust = getCACertificates('default');

function admissions() {
  const database = new DatabaseSync(journalPath, {readOnly: true, allowExtension: false});
  try {
    const rows = database.prepare(`SELECT CAST(attempt.body AS TEXT) AS attempt, CAST(grant_row.body AS TEXT) AS grant,
        CAST(usage_row.body AS TEXT) AS usage
      FROM actql_records AS member JOIN actql_records AS attempt
        ON attempt.namespace = 'publication_contract' AND attempt.record_key = CAST(member.body AS TEXT)
      JOIN actql_records AS grant_row ON grant_row.namespace = 'publication_contract'
        AND grant_row.record_key = json_extract(CAST(attempt.body AS TEXT), '$.result_read_grant_cid')
      JOIN actql_records AS usage_row ON usage_row.namespace = 'result_read_grant_usage'
        AND usage_row.record_key = grant_row.record_key
      WHERE member.namespace = 'delivery_attempt' ORDER BY member.record_key`).all();
    const count = database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'delivery_attempt'").get()?.n;
    assert.equal(rows.length, count);
    const definitions = database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get()?.n;
    return {rows: rows.map(row => ({attempt: JSON.parse(String(row.attempt)), grant: JSON.parse(String(row.grant)),
      usage: JSON.parse(String(row.usage))})), definitions};
  } finally {database.close();}
}

let client, host, server;
try {
  if (entrance === 'local') client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation});
  else {
    const [key, cert] = await Promise.all(['host.key', 'host.crt'].map(name => readFile(join(directory, name))));
    setDefaultCACertificates([...trust, cert.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({...installation, authenticate: () => principalId});
    server = createServer({key, cert}, host.handler);
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    const address = server.address();
    assert(address !== null && typeof address === 'object');
    client = await connect({mode: 'remote', token: 'fixture-token', endpoint: `https://127.0.0.1:${address.port}/`});
  }
  if (ref !== undefined) {
    assert(attemptId);
    const run = await client.attach(ref);
    const result = run.result('answer');
    const before = admissions();
    const first = await result.deliveryAttempt(attemptId);
    const second = await result.deliveryAttempt(attemptId);
    assert.deepEqual(admissions(), before);
    await writeFile(output, JSON.stringify({ref: run.ref, status: (await run.status()).status,
      first, second, admissions: before, counters: {lost, readers, physicalStarts}}));
  } else {
    assert(phase);
    const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
    const run = await client.start(program, {submissionRef: client.newSubmission({nonce: 'delivery-opening-original'})});
    assert.equal((await run.wait()).status, 'succeeded');
    const result = run.result('answer');
    const baseline = result.rows();
    assert.deepEqual(await Array.fromAsync(baseline), [{id: 1}, {id: 2}]);
    const complete = await result.deliveryAttempt(baseline.attemptId);
    assert.equal(complete.kind, 'found');
    assert.equal(complete.record?.state, 'succeeded');
    assert.notEqual(complete.hostReleaseReceipt, null);
    assert.equal(admissions().rows.length, 1, '[check-mutation:read-opening-no-retry]');
    const reader = result.rows();
    armed = reader.attemptId;
    const rows: unknown[] = [];
    let failure: unknown;
    try {for await (const row of reader) rows.push(row);}
    catch (cause) {failure = cause;}
    const original = failure as {attemptId?: string; rowsYielded?: number} | undefined;
    assert.equal(original?.attemptId, reader.attemptId);
    assert.equal(original?.rowsYielded, 0);
    assert.deepEqual(rows, []);
    assert.equal(reader.state(), 'open_unknown');
    assert.equal(reader.rowsYielded(), 0);
    await assert.rejects(Array.fromAsync(reader), {code: 'ReadAttemptAlreadyStarted'});
    const saved = admissions();
    const committed = phase === 'after-commit';
    assert.equal(saved.definitions, 1);
    const observed = await result.deliveryAttempt(reader.attemptId);
    if (committed) {
      assert.equal(observed.kind, 'found');
      assert.equal(observed.attempt.run_definition_cid, run.ref.runDefinitionCid);
      assert.equal(observed.attempt.result_name, 'answer');
      assert.equal(observed.record?.state, 'streaming');
      assert.equal(observed.record?.sequence, 0);
      assert.equal(observed.record?.delivery_attempt_cid, observed.attempt.delivery_attempt_cid);
      assert.equal(observed.hostReleaseReceipt, null);
      const record = saved.rows.find(row => row.attempt.attempt_id === reader.attemptId);
      assert(record);
      assert.deepEqual(observed.attempt, record.attempt);
      assert.equal(record.grant.max_uses, 1);
      assert.equal(record.usage.use_count, 1);
      assert.deepEqual(record.usage.delivery_attempt_cids, [observed.attempt.delivery_attempt_cid]);
    } else assert.deepEqual(observed, {kind: 'not_found'});
    assert.deepEqual(await result.deliveryAttempt('different-original-attempt'), {kind: 'not_found'});
    allow = false;
    try {await assert.rejects(result.deliveryAttempt(reader.attemptId));}
    finally {allow = true;}
    assert.deepEqual(await result.deliveryAttempt(reader.attemptId), observed);
    assert.deepEqual(admissions(), saved);
    assert.equal((await run.status()).status, 'succeeded');
    await writeFile(output, JSON.stringify({ref: run.ref, attemptId: reader.attemptId, observed, admissions: saved,
      counters: {lost, readers, physicalStarts}}));
  }
} finally {
  try {
    await client?.close();
    if (server !== undefined) {
      server.closeAllConnections();
      await new Promise<void>(resolve => server!.close(() => resolve()));
    }
    await host?.close();
  } finally {
    DatabaseSync.prototype.exec = originalExec;
    setDefaultCACertificates(trust);
  }
}
