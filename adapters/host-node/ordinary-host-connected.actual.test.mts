import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {chmod, mkdir, mkdtemp, readdir, readFile, writeFile, rename, rm, stat, symlink} from 'node:fs/promises';
import fs from 'node:fs/promises';
import {writeFileSync} from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {createHash, createPublicKey, generateKeyPairSync, verify} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {DatabaseSync} from 'node:sqlite';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {ClientError, getSubmissionAttempt} from '../../packages/sdk/index.mjs';
import {connectEmbeddedLocal} from './embedded-local.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';
import {openNodeEvidenceKey} from './local-continuation-evidence.mjs';
import {createHostObservationConnection} from '../host-common/observation.mjs';
import {prepareOrdinaryHostJournal} from './ordinary-host-journal.mjs';
import {initializeOrdinaryMockAccount} from './ordinary-mock-account.mjs';
import {createAccountConstruction} from './account-construction.mjs';
import {openHostInitializationPreparation, closeHostInitializationPreparation}
  from '../local-node/request-preparation-adapter.mjs';
import {canonicalJson, observeInstalledAccountBinding} from './local-account-config.mjs';
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {scaffoldProject} from '../../packages/native-cli/lib/project-scaffold.mjs';
import {checkStoredResultRetentionVariants} from '../../scripts/fixtures/saved-result-retention-variants.mjs';

type MockAccountOptions = Parameters<typeof initializeOrdinaryMockAccount>[0];
type MockAccount = NonNullable<Awaited<ReturnType<typeof initializeOrdinaryMockAccount>>>;
type MockAccountDocument = {entries: {entry_id: string; outcome: string}[]};
type MockData = {salesforce: {Account: {rows: {Churn_Risk__c: unknown}[]}}};
type Failure = {
  code?: unknown;
  name?: unknown;
  message?: unknown;
  cause?: Failure;
  primary?: Failure;
  errors?: (Failure | undefined)[];
};

function describeFailure(cause: unknown, depth = 0): Failure | undefined {
  if (typeof cause !== 'object' || cause === null || depth === 6) return undefined;
  const record = cause as Record<string, unknown>;
  return {code: record.code, name: record.name, message: record.message,
    cause: describeFailure(record.cause, depth + 1),
    primary: record.primaryFailure === cause ? undefined : describeFailure(record.primaryFailure, depth + 1),
    errors: Array.isArray(record.errors) ? record.errors.slice(0, 8).map(value => describeFailure(value, depth + 1)) : undefined};
}

// Actual Common/Host/SQLite/Store/crypto/FS, in a source checkout. This is not
// a packed public-facade qualification or a permission for a live provider.
test('ordinary actual Host SELECT all close reopen and independent instances without a preload', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-host-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const cwd = process.cwd(); let a, b;
  process.chdir(directory);
  try {
    const exec = DatabaseSync.prototype.exec;
    let publishing = false, lostPayload = false, describing = false, lostManifestUse = false;
    let writeBeforeClock: DatabaseSync | undefined;
    const manifestUse = "SELECT count(*) AS total FROM actql_records WHERE namespace = 'manifest_read_grant_use'";
    const payloadReply = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      if (publishing && !lostPayload && sql === 'COMMIT' && this.prepare(
        "SELECT 1 AS present FROM actql_records WHERE namespace = 'publication_payload' LIMIT 1",
      ).get()?.present === 1) {
        exec.call(this, sql);
        lostPayload = true;
        throw new Error('Lost payload COMMIT acknowledgement');
      }
      if (describing && !lostManifestUse && sql === 'COMMIT' && this.prepare(manifestUse).get()?.total === 1) {
        exec.call(this, sql);
        lostManifestUse = true;
        throw new Error('Lost Manifest grant use COMMIT acknowledgement');
      }
      if (writeBeforeClock && sql === 'BEGIN IMMEDIATE') {
        const peer = writeBeforeClock;
        writeBeforeClock = undefined;
        peer.prepare('INSERT INTO actql_records VALUES (?, ?, 0, ?)').run(
          'test_description_observation', 'peer', Uint8Array.of(1));
      }
      return exec.call(this, sql);
    });
    a = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: join(directory, 'a')}});
    b = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: join(directory, 'b')}});
    publishing = true;
    const saved = await a.startSource('SELECT 1 AS id\n|> RESULT answer;', {format: 'aql'});
    try {
      assert.equal((await saved.wait()).status, 'succeeded');
      assert.equal(lostPayload, true);
    } finally {
      publishing = false;
    }
    assert.deepEqual(await saved.result('answer').all(), [{id: 1}]);
    await assert.rejects(saved.result('answer').describe({maxNodes: 5}), {code: 'ResultDescriptionTooLarge'});
    const peer = new DatabaseSync(join(directory, 'a', 'state', 'client.sqlite3'));
    writeBeforeClock = peer;
    try {
      await assert.rejects(saved.result('answer').describe(), {code: 'ResultDescriptionUnavailable'});
      assert.equal(writeBeforeClock, undefined);
      assert.equal(peer.prepare(manifestUse).get()?.total, 0);
    } finally {
      writeBeforeClock = undefined;
      peer.close();
    }
    let described;
    describing = true;
    try {described = await saved.result('answer').describe();}
    finally {
      describing = false;
      payloadReply.mock.restore();
    }
    assert.equal(lostManifestUse, true);
    assert.equal(described.resultName, 'answer');
    assert.deepEqual(described.columns.map(column => column.name), ['id']);
    const results = join(directory, 'a', 'results');
    const payloads = (await readdir(results)).filter(name => name.startsWith('payload-'));
    assert.equal(payloads.length, 1);
    const payload = join(results, payloads[0]);
    const withheld = join(directory, 'withheld-result');
    await rename(payload, withheld);
    try {
      const result = saved.result('answer');
      const reader = result.rows();
      await assert.rejects(reader[Symbol.asyncIterator]().next(), {attemptId: reader.attemptId});
      const failed = await result.deliveryAttempt(reader.attemptId);
      assert.equal(failed.kind, 'found');
      assert.equal(failed.record?.state, 'failed');
      assert.equal(failed.record?.confirmed_byte_count, 0);
    } finally {
      await rename(withheld, payload);
    }
    assert.deepEqual(await a.sql('SELECT 2 AS id').all(), [{id: 2}]);
    await a.close(); a = undefined;
    const combined = new DatabaseSync(join(directory, 'a', 'state', 'client.sqlite3'), {readOnly: true});
    const countTerminals = "SELECT count(*) AS total FROM actql_records WHERE namespace = 'delivery_record_head' AND revision = 1";
    let priorTerminals: number;
    try {
      assert.equal(combined.prepare('PRAGMA application_id').get()?.application_id, localSqliteCombinedFormat.applicationId);
      const rows = combined.prepare('SELECT count(*) AS total FROM actql_records WHERE namespace = ?');
      assert.equal(rows.get('client_local_adoption')?.total, 1);
      assert.equal(rows.get('client_captured_result_retention')?.total, 0);
      assert.equal(combined.prepare(
        "SELECT 1 AS present FROM actql_records WHERE namespace = 'public_index' LIMIT 1",
      ).get()?.present, 1);
      assert.equal(combined.prepare(
        "SELECT 1 AS present FROM actql_records WHERE namespace = 'committed_result' LIMIT 1",
      ).get()?.present, 1);
      assert.equal(combined.prepare(manifestUse).get()?.total, 1);
      priorTerminals = Number(combined.prepare(countTerminals).get()?.total);
    } finally {combined.close();}
    await assert.rejects(stat(join(directory, 'a', 'results', '.actql-publication.sqlite3')), {code: 'ENOENT'});
    assert.deepEqual(await b.sql('SELECT 3 AS id').all(), [{id: 3}]);
    let reading = false, lostTerminal = false;
    t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      if (reading && sql === 'COMMIT' && !lostTerminal &&
          Number(this.prepare(countTerminals).get()?.total) > priorTerminals) {
        exec.call(this, sql);
        lostTerminal = true;
        throw new Error('Lost terminal COMMIT acknowledgement');
      }
      return exec.call(this, sql);
    });
    a = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: join(directory, 'a')}});
    const attached = await a.attach(saved.ref);
    assert.equal((await attached.status()).status, 'succeeded');
    const result = attached.result('answer');
    assert.deepEqual(await result.describe(), described);
    const reader = result.rows();
    const restored = [];
    reading = true;
    try {
      for await (const row of reader) restored.push(row);
    } finally {
      reading = false;
    }
    assert.equal(lostTerminal, true);
    assert.deepEqual(restored, [{id: 1}]);
    const attempt = await result.deliveryAttempt(reader.attemptId);
    assert.equal(attempt.kind, 'found');
    assert.equal(attempt.record?.state, 'succeeded');
    assert.deepEqual(await result.deliveryAttempt('never-issued-result'), {kind: 'not_found'});
    await assert.rejects(attached.result('absent').deliveryAttempt(reader.attemptId), {code: 'ClientHostFailure'});
    assert.deepEqual(await a.sql('SELECT 4 AS id').all(), [{id: 4}]);
  } finally {try {await a?.close();} finally {try {await b?.close();} finally {process.chdir(cwd);}}}
});

test('ordinary actual Host delivers the same attempt once across concurrent readers', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-delivery-attempt-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const cwd = process.cwd(), root = join(directory, 'host');
  let client;
  process.chdir(directory);
  try {
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
    const run = await client.startSource('SELECT 1 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    const result = run.result('answer');
    const attemptId = globalThis.crypto.randomUUID();
    const uuid = t.mock.method(globalThis.crypto, 'randomUUID', () => attemptId);
    let readers;
    try {readers = [result.rows(), result.rows()];}
    finally {uuid.mock.restore();}

    const rows: unknown[][] = [[], []];
    const deliveries = await Promise.allSettled(readers.map(async (reader, index) => {
      assert.equal(reader.attemptId, attemptId);
      for await (const row of reader) rows[index].push(row);
    }));
    const winner = deliveries.findIndex(delivery => delivery.status === 'fulfilled');
    assert.notEqual(winner, -1);
    assert.deepEqual(rows[winner], [{id: 1}]);
    assert.deepEqual(rows[1 - winner], []);
    const refused = deliveries[1 - winner];
    assert.equal(refused.status, 'rejected');
    assert.equal(refused.reason.code, 'ClientHostFailure');
    const retained = await result.deliveryAttempt(attemptId);
    assert.equal(retained.kind, 'found');
    assert.equal(retained.record?.state, 'succeeded');

    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const original = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const heads = original.prepare("SELECT revision FROM actql_records WHERE namespace = 'delivery_record_head'").all();
      assert.deepEqual(heads.map(head => head.revision), [1]);
      const receipts = original.prepare(
        "SELECT count(*) AS total FROM actql_records WHERE namespace = 'publication_contract' AND " +
        "json_extract(CAST(body AS TEXT), '$.version') = 'actql-result-delivery-receipt/0.1'",
      ).get();
      assert.equal(receipts?.total, 1);
    } finally {original.close();}
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary actual Host rejects a changed committed Result after admitting the same Store', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-original-result-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const root = join(directory, 'host');
  const cwd = process.cwd();
  let client;
  process.chdir(directory);
  try {
    let measuring = false;
    let markReads = 0;
    const readResultKeys = new Set<string>();
    const prepare = DatabaseSync.prototype.prepare;
    t.mock.method(DatabaseSync.prototype, 'prepare', function (this: DatabaseSync, sql: string) {
      const statement = prepare.call(this, sql);
      const mark = /^PRAGMA main\.data_version$/i.test(sql);
      if (mark || sql === localSqliteCombinedFormat.observeRecord || sql === localSqliteCombinedFormat.copyExactRecord) {
        statement.get = new Proxy(statement.get, {
          apply(get, receiver, parameters: unknown[]) {
            if (measuring && mark) markReads++;
            const bindings = parameters[0] as Record<string, unknown> | undefined;
            const key = bindings?.['?2'];
            if (measuring && bindings?.['?1'] === 'committed_result' && typeof key === 'string') {
              readResultKeys.add(key);
            }
            return Reflect.apply(get, receiver, parameters);
          },
        });
      }
      return statement;
    });
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
    const run = await client.startSource(
      'WITH n AS (SELECT 1 AS id) FROM n |> RESULT answer |> WHERE id > 0 |> RESULT sibling', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    const result = run.result('answer');
    const attempt = globalThis.crypto.randomUUID();
    const lookup = async () => {
      measuring = true;
      try { return await result.deliveryAttempt(attempt); }
      finally { measuring = false; }
    };
    assert.equal((await lookup()).kind, 'not_found');
    assert.equal((await lookup()).kind, 'not_found');

    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const peer = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile));
    try {
      const select = peer.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'committed_result' " +
        "AND json_extract(CAST(body AS TEXT), '$[2]') = ?");
      const sibling = select.get('sibling');
      assert.ok(typeof sibling?.record_key === 'string' && sibling.body instanceof Uint8Array);
      const siblingKey = sibling.record_key;
      const row = select.get('answer');
      assert.ok(typeof row?.record_key === 'string' && row.body instanceof Uint8Array);
      const {record_key: key, body} = row;
      const update = peer.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'committed_result' AND record_key = ?");
      const wrongCid = 'sha256:' + 'b'.repeat(64);
      const changedSibling = JSON.parse(Buffer.from(sibling.body).toString('utf8')) as unknown[];
      changedSibling[4] = wrongCid;
      assert.equal(update.run(Buffer.from(JSON.stringify(changedSibling)), siblingKey).changes, 1);
      assert.equal((await lookup()).kind, 'not_found');
      assert.equal(update.run(sibling.body, siblingKey).changes, 1);
      // Private tuple positions: program, artifact, material generation, and field order.
      for (const [index, replacement] of [[4, wrongCid], [5, wrongCid], [12, wrongCid], [21, ['other']]] as const) {
        const changed = JSON.parse(Buffer.from(body).toString('utf8')) as unknown[];
        changed[index] = replacement;
        assert.equal(update.run(Buffer.from(JSON.stringify(changed)), key).changes, 1);
        await assert.rejects(lookup(), {code: 'ClientHostFailure'});
        assert.equal(update.run(body, key).changes, 1);
        assert.equal((await lookup()).kind, 'not_found');
      }
      await checkStoredResultRetentionVariants(peer, async field => {
        await assert.rejects(lookup(), {code: 'ClientHostFailure'}, field);
      });
      assert.equal((await lookup()).kind, 'not_found');
      assert.deepEqual([...readResultKeys], [key]);
    } finally { peer.close(); }
    assert.equal(markReads, 0);
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary combined Journal retries a pending Publisher return before retiring SQLite', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-combined-return-'));
  const journal = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
  const accountMoon = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
  t.after(async () => { await journal.close(); await rm(root, {recursive: true, force: true}); });
  const {publisher} = await journal.openCanonicalValuesInstallation({
    directory: join(root, 'publication'), capacityBytes: 1024 * 1024, maxObjects: 16,
    maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64,
  }, {profile: 'standard', moon: accountMoon, principal: 'ordinary-test', observedAt: '2026-10-13T00:00:04.000Z',
    subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
  const release = Promise.withResolvers<void>(), entered = Promise.withResolvers<void>();
  const name = 'fixture-content', bytes = Buffer.from('test result');
  const file = join(root, 'results', name);
  await writeFile(file, bytes);
  const {dev: device, ino: inode, size} = await stat(file, {bigint: true});
  const reader = publisher.preparePayloadReader(() => undefined);
  const read = reader.start({name, device, inode, bytes: size, sha256: createHash('sha256').update(bytes).digest('hex')},
    {maxFileBytes: 4096, maxReadBytes: 4096, windowBytes: 4096}, async chunk => {
      assert.deepEqual(chunk, bytes);
      entered.resolve();
      await release.promise;
    });
  const returned = Promise.allSettled([read]);
  try {
    await Promise.race([entered.promise, read.then(() => assert.fail('the reader must offer a chunk'))]);
    await assert.rejects(journal.close(), {code: 'PublicationStoreCleanupPending'});
    assert.deepEqual(reader.status(), {pending: true});
  } finally {
    release.resolve();
    await returned;
    assert.equal((await journal.close()).pending, false);
  }
  assert.deepEqual(reader.status(), {pending: false});
});

test('ordinary configured Account adoption reopens its combined Journal and rejects foreign or changed originals', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-configured-account-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const newJournal = () => prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
  const accountMoon = moon as unknown as Parameters<ReturnType<typeof newJournal>['openCanonicalValuesInstallation']>[1]['moon'] & {
    clientAuthorizeNodeLocalSubmission(policy: object, account: object, realization: string): boolean;
  };
  const principal = 'configured-owner', connection = 'configured-site';
  const wire = (accountId: string, allowRead = false) => canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: accountId,
    entries: allowRead ? [{
      entry_id: 'read-result', outcome: 'allow', principal: {any_of: [principal]},
      connection: {any_of: [connection]}, resource: {any_of: ['result/answer']},
      operation: {any_of: ['read']}, exclusions: [],
    }, {
      entry_id: 'submit', outcome: 'allow', principal: {any_of: [principal]},
      connection: {any_of: [connection]}, resource: {any_of: ['source-free-values']},
      operation: {any_of: ['write']}, exclusions: [],
    }] : [],
  });
  const initial = wire('installed-account') + ' '.repeat(65536);
  const options = {directory: join(root, 'publication'), capacityBytes: 1024 * 1024,
    maxObjects: 16, maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64};
  async function open(owner: ReturnType<typeof newJournal>,
    configuration: {accountConfiguration?: string; accountConfig?: string}, siteKey = connection, observedPrincipal = principal) {
    const authorization = {...configuration, siteKey};
    return owner.openCanonicalValuesInstallation(options, {profile: 'configured', moon: accountMoon,
      principal: observedPrincipal, observedAt: '2026-10-13T00:00:04.000Z', authorization});
  }
  const allowsSubmit = (opened: Awaited<ReturnType<typeof open>>) => {
    const policy = opened.journal.publisherInstallation(moon).policy;
    const account = observeInstalledAccountBinding(accountMoon, opened.authorization);
    assert(policy && account);
    return accountMoon.clientAuthorizeNodeLocalSubmission(policy.original, account.account, 'source-free-values');
  };
  const originalRefused = (code: string) => (cause: unknown) => {
    const failure = describeFailure(cause);
    assert.equal(failure?.code, 'InstalledHostJournalCleanupPending');
    assert.equal(failure?.cause?.code, code);
    return true;
  };
  const first = newJournal();
  let scope: string;
  try {
    assert.equal(await first.prepareCanonicalRoot(), 'fresh');
    const opened = await open(first, {accountConfiguration: initial});
    scope = opened.authorityScopeCid;
    assert.equal(opened.connection, connection);
    assert.equal(allowsSubmit(opened), false);
    assert.equal(await readFile(join(root, 'source', 'account.json'), 'utf8'), initial);
    assert((await stat(join(root, 'state', 'client.sqlite3'))).isFile());
    await assert.rejects(first.openRequestJournal(join(root, 'requests'), {}), /ForeignInstalledHostJournal/);
    await assert.rejects(stat(join(root, 'requests')), {code: 'ENOENT'});
    await assert.rejects(stat(join(root, 'publication', 'delivery-attempts.sqlite3')), {code: 'ENOENT'});
    await assert.rejects(stat(join(root, 'account', 'account.json')), {code: 'ENOENT'});
  } finally {assert.equal((await first.close()).pending, false);}

  const legacy = newJournal();
  try {
    await assert.rejects(legacy.admitRootFormat(root), {code: 'LegacyHostRootFormat'});
  } finally {assert.equal((await legacy.close()).pending, false);}

  const retained = newJournal();
  try {
    assert.equal(await retained.prepareCanonicalRoot(), 'retained');
    const live = wire('installed-account', true);
    const reopened = await open(retained, {accountConfiguration: live});
    assert.equal(reopened.authorityScopeCid, scope);
    assert.equal(reopened.authorization.accountConfiguration, live);
    assert.equal(allowsSubmit(reopened), true);
    assert.equal(await readFile(join(root, 'source', 'account.json'), 'utf8'), initial);
  } finally {assert.equal((await retained.close()).pending, false);}

  for (const [account, site, caller] of [[wire('different-account', true), connection, principal],
    [initial, 'different-site', principal], [initial, connection, 'different-principal']] as const) {
    const foreign = newJournal();
    try {
      await assert.rejects(open(foreign, {accountConfiguration: account}, site, caller), originalRefused('MoonBitHostFailure'));
    } finally {assert.equal((await foreign.close()).pending, false);}
  }
  for (const [configuration, code] of [[{}, 'LocalAccountJournalOriginalUnavailable'],
    [{accountConfig: join(root, 'missing-account.json')}, 'LocalAccountJournalOriginalUnavailable'],
    [{accountConfiguration: '{'}, 'MoonBitHostFailure'],
    [{accountConfiguration: initial.padEnd(1_000_001)}, 'LocalAccountJournalOriginalUnavailable']] as const) {
    const invalid = newJournal();
    try {
      await assert.rejects(open(invalid, configuration), {code});
    } finally {assert.equal((await invalid.close()).pending, false);}
  }
  for (const [name, code] of [['sdk-read.json', 'MoonBitHostFailure'],
    ['account.json', 'LocalAccountJournalOriginalChanged']] as const) {
    const path = join(root, 'source', name);
    const original = await readFile(path, 'utf8');
    const changed = newJournal();
    try {
      await writeFile(path, original + ' ');
      await assert.rejects(open(changed, {accountConfiguration: initial}), originalRefused(code));
    } finally {
      assert.equal((await changed.close()).pending, false);
      await writeFile(path, original);
    }
  }
});

async function configuredLocal(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-configured-local-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const accountConfig = join(root, 'account.json');
  const directory = join(root, 'state');
  const siteKey = 'configured-local-site';
  const subject = {principal: {any_of: [userInfo().username]}, connection: {any_of: [siteKey]}, exclusions: []};
  const writeAccount = (read: 'allow' | 'deny', execute: 'allow' | 'deny' = 'allow') => writeFile(accountConfig, canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: 'configured-local', entries: [
      {...subject, entry_id: 'execute', outcome: execute, resource: {any_of: ['source-free-values']}, operation: {any_of: ['write']}},
      {...subject, entry_id: 'read-output', outcome: read, resource: {any_of: ['result/answer']}, operation: {any_of: ['read']}},
      {...subject, entry_id: 'run', outcome: 'allow', resource: {any_of: ['run']}, operation: {any_of: ['read']}},
    ],
  }), {mode: 0o600});
  await writeAccount('allow');
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {
    directory, authorization: {accountConfig, siteKey},
  }});
  return {accountConfig, directory, open, siteKey, writeAccount};
}

test('ordinary configured Local can save and reopen a Run after first startup refuses its Account', async t => {
  const {accountConfig, directory, open, writeAccount} = await configuredLocal(t);
  await mkdir(directory);
  await writeFile(accountConfig, '{}');
  await assert.rejects(open(), {code: 'MoonBitHostFailure'});
  const entriesAfterRefusal = await readdir(directory);

  await writeAccount('allow');
  const client = await open();
  let ref;
  try {
    const execution = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    await execution.wait();
    ref = structuredClone(execution.ref);
  } finally {await client.close();}

  const reopened = await open();
  try {
    const saved = await reopened.attach(ref);
    assert.deepEqual(await saved.result('answer').all(), [{id: 19}]);
  } finally {await reopened.close();}
  assert(!entriesAfterRefusal.includes('state'));
});

test('ordinary configured Local resumes initial setup after the empty State directory was created', async t => {
  const {directory, open} = await configuredLocal(t);
  const state = join(directory, localSqliteCombinedFormat.storeLocation.stateDirectory);
  const interrupted = prepareOrdinaryHostJournal({host: {}, installation: {root: directory}, generation: {}});
  try {
    assert.equal(await interrupted.prepareCanonicalRoot(), 'fresh');
    await mkdir(state, {mode: 0o700});
  } finally {assert.equal((await interrupted.close()).pending, false);}
  const original = await stat(state, {bigint: true});
  const client = await open();
  let ref;
  try {
    const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    ref = structuredClone(run.ref);
  } finally {await client.close();}
  const resumed = await stat(state, {bigint: true});
  assert.deepEqual([resumed.dev, resumed.ino], [original.dev, original.ino]);
  const reopened = await open();
  try {
    assert.deepEqual(await (await reopened.attach(ref)).result('answer').all(), [{id: 19}]);
  } finally {await reopened.close();}
});

test('ordinary configured Local refuses a standard root with a matching Account id and connection', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-standard-root-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const options = {mode: 'local', owner: 'local'} as const;
  const standard = await connectEmbeddedLocal({...options, installation: {directory: root}});
  await standard.close();
  const {bootstrap, ...account} = JSON.parse(await readFile(join(root, 'source', 'account.json'), 'utf8'));
  assert.ok(bootstrap);
  const {connection: siteKey} = JSON.parse(await readFile(join(root, 'source', 'sdk-read.json'), 'utf8'));
  await assert.rejects(connectEmbeddedLocal({...options, installation: {directory: root,
    authorization: {accountConfiguration: canonicalJson(account), siteKey}}}), error => {
    const failure = describeFailure(error);
    assert.equal(failure?.code, 'InstalledHostJournalCleanupPending');
    assert.equal(failure?.cause?.code, 'MoonBitHostFailure');
    return true;
  });
  const reopened = await connectEmbeddedLocal({...options, installation: {directory: root}});
  await reopened.close();
});

test('ordinary configured Local refuses changed Account bytes while the Host is open', async t => {
  const {open, writeAccount} = await configuredLocal(t);
  const first = await open();
  try {
    await writeAccount('deny');
    await assert.rejects(open(), {name: 'TypeError', message: 'InstalledHostConfigurationMismatch'});
  } finally {await first.close();}
});

test('ordinary configured Local admits its supplied host signer and reviewer together', async t => {
  const {accountConfig, directory, siteKey} = await configuredLocal(t);
  const signer = generateKeyPairSync('ed25519');
  const reviewer = generateKeyPairSync('ed25519');
  const hostKey = {keyId: 'configured-host', privateKey: signer.privateKey.export({type: 'pkcs8', format: 'pem'})};
  const reviewers = [{keyId: 'configured-reviewer', reviewerId: 'reviewer', principalId: userInfo().username,
    publicKey: reviewer.publicKey.export({type: 'spki', format: 'pem'})}];
  const open = (signing: {hostKey?: typeof hostKey; reviewers?: typeof reviewers}) =>
    connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {
      directory, authorization: {accountConfig, siteKey, ...signing},
    }});
  await assert.rejects(open({hostKey}), {code: 'InvalidCheckpointReviewers'});
  await assert.rejects(open({reviewers}), {code: 'InvalidRemoteHostKey'});
  const client = await open({hostKey, reviewers});
  try {assert.deepEqual((await client.checkpoints()).items, []);}
  finally {await client.close();}
});

test('ordinary configured Local uses changed permissions to read an already saved Result', async t => {
  const {directory, open, writeAccount} = await configuredLocal(t);
  const database = join(directory, 'state', 'client.sqlite3');
  const first = await open();
  const submissionRef = first.newSubmission({nonce: 'configured-account-result'});
  let ref;
  try {
    const execution = await first.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql', submissionRef});
    await execution.wait();
    ref = structuredClone(execution.ref);
    assert.deepEqual(await execution.result('answer').all(), [{id: 19}]);
  } finally {await first.close();}
  const original = await stat(database, {bigint: true});

  await writeAccount('deny');
  const reopened = await open();
  try {
    const retained = await stat(database, {bigint: true});
    assert.deepEqual([retained.dev, retained.ino], [original.dev, original.ino]);
    const lookup = await reopened.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, ref);
    const saved = await reopened.attach(ref);
    await assert.rejects(saved.result('answer').describe(), {code: 'ResultAccessDenied'});
    await assert.rejects(saved.result('answer').all(), {code: 'ResultAccessDenied'});
  } finally {await reopened.close();}

  await writeAccount('allow');
  const restored = await open();
  try {
    const saved = await restored.attach(ref);
    assert.deepEqual(await saved.result('answer').all(), [{id: 19}]);
  } finally {await restored.close();}
});

test('ordinary configured Local refuses a submission without the installed write permission', async t => {
  const {open, writeAccount} = await configuredLocal(t);
  await writeAccount('allow', 'deny');
  const client = await open();
  try {
    await assert.rejects(client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'}), error => {
      assert(error instanceof ClientError);
      assert.equal(error.code, 'SubmissionRefused');
      const attempt = getSubmissionAttempt(error);
      assert.equal(attempt?.kind, 'refused');
      assert.equal(attempt.reason, 'authorization');
      assert.equal(attempt.guarantee, 'attempt_uncommitted_unconsumed');
      return true;
    });
  } finally {await client.close();}
});

test('ordinary configured Local refuses publication when its submitted write grant is withdrawn', async t => {
  const {accountConfig, directory, open} = await configuredLocal(t);
  const originalAccount = await readFile(accountConfig, 'utf8');
  const account = JSON.parse(originalAccount);
  const withoutWrite = canonicalJson({...account, entries: account.entries.filter(
    (entry: {entry_id: string}) => entry.entry_id !== 'execute')});
  const exec = DatabaseSync.prototype.exec;
  let phase: 'opening' | 'publishing' | 'revoked' = 'opening';
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = exec.call(this, sql);
    if (phase === 'publishing' && sql === 'COMMIT' && this.prepare(
      "SELECT 1 FROM actql_records WHERE namespace = 'publication_payload' AND " +
      "json_extract(CAST(body AS TEXT), '$.state') = 'sealed' LIMIT 1",
    ).get() !== undefined) {
      writeFileSync(accountConfig, withoutWrite);
      phase = 'revoked';
    }
    return result;
  });
  const client = await open();
  phase = 'publishing';
  try {
    const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    const state = await run.wait();
    assert.equal(phase, 'revoked');
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.result_available, false);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      assert.equal(database.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()?.count, 0);
    } finally {database.close();}
  } finally {
    await writeFile(accountConfig, originalAccount);
    await client.close();
  }
});

async function accountFixture(retainedRoot?: string) {
  const root = retainedRoot ?? await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-account-'));
  const originals = {host: {}, installation: {root}, generation: {}, supplier() {}, moduleLifetime: import.meta};
  const journal = prepareOrdinaryHostJournal(originals);
  await journal.prepareCanonicalRoot('mock');
  const state = {};
  const current = () => journal.assertInitializationCurrent();
  let accountConstruction: ReturnType<typeof createAccountConstruction> | undefined;
  const parent = openHostInitializationPreparation(state, moon, originals.installation,
    current, () => accountConstruction?.pending() ?? false);
  const construction = accountConstruction = createAccountConstruction({moon, current,
    prepareRead: () => moon.clientProgramPrepareHostAccountRead(parent)});
  // The installed adapter supplies the compiler's field-indexed tuple values.
  // The declaration of the generated module models those values as arrays.
  const accountMoon = moon as unknown as MockAccountOptions['moon'];
  const journalMoon = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
  const options = {moon: accountMoon, root, principal: 'local-test', accountConstruction: construction,
    subject: {projectDirectory: root, backend: 'original-mock-test'},
    sources: [['salesforce', 'Account'], ['snowflake', 'usage_30d']], modelTasks: [],
    requestTarget: ['local-mock', 'installed-multi-acquired'], updateTarget: ['salesforce', 'Account'],
    explicitSelection: true, assertExclusiveCurrent: current} satisfies MockAccountOptions;
  return {root, options, async adopt(binding: MockAccount) {
    const local = await journal.openCanonicalValuesInstallation({directory: join(root, 'publication'),
      capacityBytes: 536870912,
      maxObjectBytes: 10000000, maxObjects: 10000, maxContractNodes: 10000, maxContractDepth: 64,
    }, {moon: journalMoon, principal: options.principal, observedAt: new Date().toISOString(),
      profile: 'configured', authorization: binding.authorization}, undefined, construction);
    const store = local.publisher.view;
    await binding.adoptStore(store);
    return store;
  }, async close() {
    assert.equal(await construction.close(), true);
    closeHostInitializationPreparation(state);
    assert.equal((await journal.close()).pending, false);
  }};
}

for (const noteLength of [0, 18000]) test(
  'ordinary actual Host serializes bounded CSV on its original Run and closes' +
    (noteLength === 0 ? '' : ' after multiple chunks'),
  async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-content-'));
  const cwd = process.cwd(); let client, primary;
  process.chdir(directory);
  try {
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: join(directory, 'host')}});
    const note = noteLength === 0 ? '' : `, REPEAT('é', ${noteLength}) AS note`;
    const source = `SELECT 2 AS id, CAST(NULL AS FLOAT64) AS p${note}\n` +
      "|> SERIALIZE FORMAT CSV PRESERVE ORDER OPTIONS (\n" +
      "     name = 'selected.csv', header = TRUE, null_marker = r'\\N',\n" +
      `     encoding = 'UTF-8', line_ending = 'CRLF', max_rows = 3, max_bytes = ${noteLength === 0 ? 128 : 65536}\n` +
      "   )\n|> RESULT file;";
    const execution = await client.startSource(source, {format: 'aql'});
    const state = await execution.wait();
    if (state.status !== 'succeeded') t.diagnostic(JSON.stringify({state}));
    assert.equal(state.status, 'succeeded');
    const rows = await execution.result('file').all();
    assert.equal(rows.length, 1);
    const row = rows[0];
    assert.deepEqual(Object.keys(row).sort(), ['content', 'media_type', 'name', 'row_count', 'size_bytes']);
    assert.equal(row.name, 'selected.csv');
    assert.equal(row.media_type, 'text/csv');
    assert.equal(row.row_count, 1);
    const expected = Buffer.from(noteLength === 0 ? 'id,p\r\n2,\\N\r\n'
      : 'id,p,note\r\n2,\\N,"' + 'é'.repeat(noteLength) + '"\r\n');
    assert.equal(row.size_bytes, expected.length);
    const contentHash = createHash('sha256').update(expected).digest('hex');
    assert.partialDeepStrictEqual(row.content, {$actql_ref: 'content', media_type: 'text/csv',
      metadata: {truncated: false, content_cid: 'sha256:' + contentHash,
        issuer_evidence: {issuer_kind: 'content_derivation', content_cid: 'sha256:' + contentHash}}});
    const root = join(directory, 'host');
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const stored = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const capture = stored.prepare(
        "SELECT record_key, revision, body FROM actql_records WHERE namespace = 'captured_content'",
      ).get();
      assert.ok(typeof capture?.record_key === 'string' && capture.body instanceof Uint8Array);
      assert.equal(capture.revision, 1);
      const [version, holding, wire, phase, device, inode, size] = JSON.parse(Buffer.from(capture.body).toString('utf8'));
      assert.equal(version, 'actql-native-captured-content-custody/0.1');
      assert.equal(holding, capture.record_key);
      assert.equal(phase, 'sealed');
      assert.deepEqual(JSON.parse(wire), row.content);
      const path = join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory,
        'captured-content-' + capture.record_key.slice(7));
      const original = await stat(path, {bigint: true});
      assert.deepEqual([device, inode, size], [original.dev, original.ino, original.size].map(String));
      assert.equal(original.mode & 0o777n, 0o600n);
      assert.deepEqual(await readFile(path), expected);
      assert.ok(!(await readdir(join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory)))
        .some(name => name.startsWith('captured-pending-')));
      const reservation = stored.prepare(
        "SELECT reserved_bytes, reserved_objects FROM actql_capacity WHERE namespace = 'publication_payload' AND reservation_key = ?",
      ).get('captured-content:' + capture.record_key);
      assert.equal(reservation?.reserved_bytes, expected.length);
      assert.equal(reservation?.reserved_objects, 1);
    } finally {stored.close();}
  } catch (error) {primary = error;}
  finally {
    try {await client?.close();}
    catch (error) {primary = primary === undefined ? error
      : new AggregateError([primary, error], 'Original Content execution and cleanup failed');}
    finally {process.chdir(cwd);}
  }
  if (primary !== undefined) throw primary;
});

test('ordinary actual Content reopens its saved Run and bound key without generating again', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-content-reopen-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const cwd = process.cwd(), root = join(directory, 'host');
  const checkpoints = join(root, 'checkpoints');
  const keyPath = join(checkpoints, 'private-evidence.key');
  const bindingPath = join(checkpoints, 'private-evidence-binding');
  let client, primary, savedKey;
  process.chdir(directory);
  try {
    const options = {mode: 'local', owner: 'local', installation: {directory: root}};
    client = await connectEmbeddedLocal(options);
    savedKey = await readFile(keyPath);
    assert.equal(savedKey.length, 32, 'ordinary initialization selects the real key before any query');
    assert.equal((await stat(keyPath)).mode & 0o777, 0o600);
    const binding = await readFile(bindingPath, 'utf8');
    assert.match(binding, /^(?:sha256:[a-f0-9]{64}){2}Asha256:[a-f0-9]{64}$/u);
    assert.equal((await stat(bindingPath)).mode & 0o777, 0o600);
    assert.deepEqual((await readdir(checkpoints)).sort(), ['private-evidence-binding', 'private-evidence.key']);
    await client.close(); client = undefined;
    client = await connectEmbeddedLocal(options);
    assert.deepEqual(await readFile(keyPath), savedKey, 'an unused Host reopen retains the same initial generation');
    const execution = await client.startSource("SELECT 2 AS id\n" +
      "|> SERIALIZE FORMAT CSV PRESERVE ORDER OPTIONS (name = 'saved.csv', " +
      "header = TRUE, null_marker = r'\\N', max_rows = 3, max_bytes = 128)\n|> RESULT file;", {format: 'aql'});
    const before = await execution.wait(); assert.equal(before.status, 'succeeded');
    const rows = await execution.result('file').all(), ref = structuredClone(execution.ref);
    assert.deepEqual(await readFile(keyPath), savedKey);
    await client.close(); client = undefined;
    client = await connectEmbeddedLocal(options);
    const same = await client.attach(ref), after = await same.status();
    assert.equal(after.status, 'succeeded'); assert.equal(after.run_id, before.run_id);
    assert.deepEqual(await same.result('file').all(), rows);
    assert.deepEqual(await readFile(keyPath), savedKey);
    assert.equal(await readFile(bindingPath, 'utf8'), binding);
    await client.close(); client = undefined;

    const temporaryKey = join(checkpoints, '.private-evidence-interrupted');
    await rename(keyPath, temporaryKey);
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyUnavailable'});
    await assert.rejects(stat(keyPath), {code: 'ENOENT'});
    assert.equal(await readFile(bindingPath, 'utf8'), binding);
    await rename(temporaryKey, keyPath);

    await chmod(keyPath, 0o644);
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyExposed'});
    await chmod(keyPath, 0o600);
    await rename(keyPath, temporaryKey);
    await symlink(temporaryKey, keyPath);
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyExposed'});
    await rm(keyPath);
    await rename(temporaryKey, keyPath);
    assert.deepEqual(await readFile(keyPath), savedKey);

    await rename(keyPath, temporaryKey);
    await writeFile(keyPath, Buffer.alloc(32, 7), {mode: 0o600});
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyGenerationMismatch'});
    assert.deepEqual(await readFile(keyPath), Buffer.alloc(32, 7));
    await rm(keyPath);
    await rename(temporaryKey, keyPath);

    const storeBindingCid = binding.slice(0, 71);
    const keyId = 'sha256:' + createHash('sha256').update(savedKey).digest('hex');
    const intent = JSON.stringify({purpose: 'local-private-evidence', storeBindingCid, keyId});
    const intentCid = 'sha256:' + createHash('sha256').update(intent).digest('hex');
    await writeFile(join(checkpoints, 'private-evidence-initialization.json'), intent);
    await writeFile(join(checkpoints, 'private-evidence-adopted.json'),
      JSON.stringify({intentCid, storeBindingCid, keyId}));
    await rm(bindingPath);
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyUnavailable'});
    await assert.rejects(stat(bindingPath), {code: 'ENOENT'});
    assert.deepEqual(await readFile(keyPath), savedKey);
  } catch (error) {primary = error;}
  finally {
    savedKey?.fill(0);
    try {await client?.close();}
    catch (error) {primary = primary === undefined ? error
      : new AggregateError([primary, error], 'Saved Content read and cleanup failed');}
    finally {process.chdir(cwd);}
  }
  if (primary !== undefined) throw primary;
});

test('ordinary actual Content reopens the configured key without crossing Store installations', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-evidence-cross-root-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const cwd = process.cwd();
  const program = await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8');
  function connect(root: string, configured: boolean) {
    const observation = configured ? {observation: createHostObservationConnection({deliver() {}})} : {};
    return connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root, ...observation}});
  }
  process.chdir(directory);
  try {
    for (const configured of [true, false]) {
      const root = join(directory, configured ? 'configured' : 'canonical');
      const files = join(root, 'checkpoints');
      const first = await connect(root, configured);
      try {
        if (configured) {
          const run = await first.startSource(program, {format: 'json'});
          assert.equal((await run.wait()).status, 'succeeded');
        }
      } finally {await first.close();}
      const bindingPath = join(files, 'private-evidence-binding');
      const keyPath = join(files, 'private-evidence.key');
      const binding = await readFile(bindingPath);
      const key = await readFile(keyPath);
      try {
        assert.match(binding.toString('ascii'), /^(?:sha256:[a-f0-9]{64}){2}Asha256:[a-f0-9]{64}$/u);
        await assert.rejects(async () => {
          const foreign = await connect(root, !configured);
          await foreign.close();
        }, {code: configured ? 'LocalAccountJournalOriginalUnavailable' : 'LegacyHostRootFormat'});
        const authority = 'sha256:' + createHash('sha256').update(JSON.stringify({
          version: 'actql-local-store-owner/0.1', root, principalId: userInfo().username,
        })).digest('hex');
        const reopenCheckpoint = () => openNodeEvidenceKey(files, authority,
          {mode: 'checkpoint', publicationBound: true});
        if (configured) {
          const reopened = await reopenCheckpoint();
          try {assert.deepEqual(reopened, key);} finally {reopened.fill(0);}
        } else {
          await assert.rejects(reopenCheckpoint, {code: 'PrivateEvidenceKeyUnavailable'});
        }
        assert.deepEqual(await readFile(bindingPath), binding);
        assert.deepEqual(await readFile(keyPath), key);
      } finally {key.fill(0);}
    }
  } finally {process.chdir(cwd);}
});

test('ordinary actual Content reopens and reclaims interrupted writes', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-content-cut-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const source = (name: string, noteLength: number) =>
    `SELECT 2 AS id, CAST(NULL AS FLOAT64) AS p, REPEAT('é', ${noteLength}) AS note\n` +
    `|> SERIALIZE FORMAT CSV PRESERVE ORDER OPTIONS (name = '${name}.csv', ` +
    "header = TRUE, null_marker = r'\\N', encoding = 'UTF-8', line_ending = 'CRLF', " +
    'max_rows = 3, max_bytes = 65536)\n|> RESULT file;';
  const clientModule = new URL('./embedded-local.mjs', import.meta.url).href;
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const inspect = (root: string) => {
    const db = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      return {
        holdings: db.prepare("SELECT record_key, revision, CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'captured_content'").all(),
        quotas: db.prepare("SELECT reservation_key, reserved_bytes FROM actql_capacity WHERE namespace = 'publication_payload' " +
          "AND reservation_key LIKE 'captured-content:%' ORDER BY reservation_key").all(),
      };
    } finally {db.close();}
  };
  const cwd = process.cwd();
  process.chdir(directory);
  try {
    for (const cut of ['write', 'link']) {
      const root = join(directory, cut);
      const options = {mode: 'local', owner: 'local', installation: {directory: root}};
      const seed = await connectEmbeddedLocal(options);
      const saved = await (async () => {
        try {
          const run = await seed.startSource(source('saved', 3), {format: 'aql'});
          assert.equal((await run.wait()).status, 'succeeded');
          return {ref: structuredClone(run.ref), rows: await run.result('file').all()};
        } finally {await seed.close();}
      })();
      const before = inspect(root);
      const child = spawnSync(process.execPath, ['--input-type=module', '-e', `
        import fs from 'node:fs';
        import {syncBuiltinESMExports} from 'node:module';
        const stage = path => typeof path === 'string' && path.includes('/captured-pending-');
        const pending = new Set();
        const {openSync, writeSync, linkSync} = fs;
        fs.openSync = (path, ...args) => {
          const fd = openSync(path, ...args);
          if (stage(path)) pending.add(fd);
          return fd;
        };
        fs.writeSync = (fd, ...args) => {
          const n = writeSync(fd, ...args);
          if (${JSON.stringify(cut)} === 'write' && pending.has(fd)) process.kill(process.pid, 'SIGKILL');
          return n;
        };
        fs.linkSync = (source, target) => {
          linkSync(source, target);
          if (${JSON.stringify(cut)} === 'link' && stage(source)) process.kill(process.pid, 'SIGKILL');
        };
        syncBuiltinESMExports();
        const {connectEmbeddedLocal} = await import(${JSON.stringify(clientModule)});
        const client = await connectEmbeddedLocal(${JSON.stringify(options)});
        const run = await client.startSource(${JSON.stringify(source('interrupted', 18000))}, {format: 'aql'});
        await run.wait();
      `], {encoding: 'utf8', timeout: 35_000});
      if (child.error) throw child.error;
      assert.equal(child.signal, 'SIGKILL', child.stderr);
      const interrupted = inspect(root);
      const record = interrupted.holdings.find(row => row.revision === 0);
      assert.ok(record && typeof record.record_key === 'string' && typeof record.wire === 'string');
      const pending = record.record_key;
      assert.deepEqual(JSON.parse(record.wire), ['actql-native-captured-content-custody/0.1',
        pending, '', 'pending']);
      assert.equal(interrupted.quotas.length, before.quotas.length + 1);
      const results = join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory);
      const stage = join(results, 'captured-pending-' + pending.slice(7));
      const final = join(results, 'captured-content-' + pending.slice(7));
      await stat(stage);
      if (cut === 'link') await stat(final);
      const reopened = await connectEmbeddedLocal(options);
      try {
        const after = inspect(root);
        assert.deepEqual(after.quotas, before.quotas);
        const retired = after.holdings.find(row => row.record_key === pending);
        assert.equal(retired?.revision, 1);
        assert.equal(JSON.parse(String(retired?.wire))[3], 'retired');
        await assert.rejects(stat(stage), {code: 'ENOENT'});
        await assert.rejects(stat(final), {code: 'ENOENT'});
        assert.deepEqual(await (await reopened.attach(saved.ref)).result('file').all(), saved.rows);
      } finally {await reopened.close();}
    }
  } finally {process.chdir(cwd);}
});

test('actual Common Mock profile creates real distinct purpose keys and respects current Deny on reopen', async () => {
  const f = await accountFixture();
  try {
    const first = await initializeOrdinaryMockAccount(f.options);
    assert.ok(first?.reviewer && 'reviewers' in first.authorization && 'hostKey' in first.authorization);
    await f.adopt(first);
    assert.equal(first.authorization.reviewers.length, 1);
    assert.notStrictEqual(first.reviewer.privateKey, first.authorization.hostKey.privateKey);
    assert.equal(first.evidenceKey.key.length, 32);
    const document: MockAccountDocument = JSON.parse(await readFile(first.configurationPath, 'utf8'));
    assert.equal(document.entries.find(entry => entry.entry_id === 'mock-update')?.outcome, 'delegate');
    for (const entry of document.entries) entry.outcome = 'deny';
    await writeFile(first.configurationPath, canonicalJson(document));
    const reopened = await initializeOrdinaryMockAccount({...f.options, explicitSelection: false});
    assert.ok(reopened?.reviewer);
    assert.equal(reopened.reviewer.resource, first.reviewer.resource);
    assert.equal(reopened.configurationPath, first.configurationPath);
    assert.equal(JSON.parse(await readFile(first.configurationPath, 'utf8')).entries[0].outcome, 'deny');
    assert.equal((await stat(join(f.root, 'mock-account', 'reviewer.pem'))).mode & 0o777, 0o600);
    first.evidenceKey.key.fill(0); reopened.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('actual Mock setup requires consent and refuses a missing adopted evidence key', async () => {
  const f = await accountFixture();
  try {
    await assert.rejects(initializeOrdinaryMockAccount({...f.options, explicitSelection: false}),
      {code: 'LocalMockInitializationConsentRequired'});
    const first = await initializeOrdinaryMockAccount(f.options);
    assert.ok(first);
    await f.adopt(first);
    const path = join(f.root, 'mock-account', 'continuation.key');
    await rename(path, path + '.test-held');
    await assert.rejects(initializeOrdinaryMockAccount(f.options), {code: 'LocalMockAdoptedStateMissing'});
    await assert.rejects(stat(path), {code: 'ENOENT'});
    first.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('actual Mock setup reopens its Account before the combined Store is first adopted', async t => {
  const first = await accountFixture();
  t.after(() => rm(first.root, {recursive: true, force: true}));
  let keyId: string;
  try {
    const prepared = await initializeOrdinaryMockAccount(first.options);
    assert.ok(prepared);
    keyId = prepared.evidenceKey.keyId;
    prepared.evidenceKey.key.fill(0);
    await assert.rejects(stat(join(first.root, 'state')), {code: 'ENOENT'});
  } finally {await first.close();}
  const reopened = await accountFixture(first.root);
  try {
    const prepared = await initializeOrdinaryMockAccount({...reopened.options, explicitSelection: false});
    assert.ok(prepared);
    assert.equal(prepared.evidenceKey.keyId, keyId);
    await reopened.adopt(prepared);
    prepared.evidenceKey.key.fill(0);
    assert.ok((await stat(join(first.root, 'state', 'client.sqlite3'))).isFile());
  } finally {await reopened.close();}
});

test('actual Mock Reviewer absence preserves Account originals but cannot issue a signed approval', async () => {
  const f = await accountFixture();
  try {
    const first = await initializeOrdinaryMockAccount(f.options);
    assert.ok(first);
    const store = await f.adopt(first);
    const directory = join(f.root, 'mock-account');
    const names = ['initialization.json', 'adopted.json', 'account.json', 'host.pem', 'continuation.key'];
    const before = await Promise.all(names.map(name => readFile(join(directory, name))));
    const reviewerPath = join(directory, 'reviewer.pem');
    const reviewerBytes = await readFile(reviewerPath);
    await rename(reviewerPath, reviewerPath + '.test-held');
    const accountOnly = await initializeOrdinaryMockAccount({...f.options, explicitSelection: false});
    assert.ok(accountOnly);
    assert.equal(accountOnly.reviewer, undefined);
    assert.equal(accountOnly.configurationPath, first.configurationPath);
    assert.deepEqual(accountOnly.authorization, first.authorization);
    assert.deepEqual(accountOnly.evidenceKey.key, first.evidenceKey.key);
    await accountOnly.adoptStore(store);
    await assert.rejects(accountOnly.assertSigningCurrent(store), {code: 'CheckpointSignerUnavailable'});
    assert.throws(() => accountOnly.signingOriginal(store, 1n, 100n), {code: 'CheckpointSignerUnavailable'});
    assert.deepEqual(await Promise.all(names.map(name => readFile(join(directory, name)))), before);
    await assert.rejects(stat(reviewerPath), {code: 'ENOENT'});
    assert.deepEqual(await readFile(reviewerPath + '.test-held'), reviewerBytes);
    first.evidenceKey.key.fill(0); accountOnly.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('actual Mock adopted Store cannot be recreated from surviving config or keys', async () => {
  const f = await accountFixture();
  try {
    const binding = await initializeOrdinaryMockAccount(f.options);
    assert.ok(binding);
    await f.adopt(binding);
    const path = join(f.root, 'source', 'store.json');
    await rename(path, path + '.test-held');
    await assert.rejects(initializeOrdinaryMockAccount(f.options), {code: 'LocalMockAdoptedStateMissing'});
    await assert.rejects(stat(path), {code: 'ENOENT'});
    binding.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('ordinary actual Mock Host consumes the original Quickstart two-Source JOIN', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-join-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd(); let client;
  const publicationTime = Date.now();
  t.mock.timers.enable({apis: ['Date'], now: publicationTime});
  const referenceNamespace = 'client_captured_result_retention';
  const reads = {observe: 0, copy: 0, match: 0};
  const {observeRecord, copyExactRecord, matchExactRecord, insertRecordIfAbsent, storeLocation} = localSqliteCombinedFormat;
  const headWrites = new WeakSet<DatabaseSync>();
  let referenceWrite: DatabaseSync | undefined;
  let lostReplies = 0;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const committingHead = sql === 'COMMIT' && headWrites.has(this);
    exec.call(this, sql);
    if (sql === 'COMMIT' || sql === 'ROLLBACK') headWrites.delete(this);
    if (this === referenceWrite && sql === 'COMMIT' && lostReplies === 0) {
      assert.equal(committingHead, true);
      lostReplies++;
      throw new Error('Captured publication COMMIT reply lost');
    }
  });
  const prepare = DatabaseSync.prototype.prepare;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    const phase = sql === observeRecord ? 'observe' : sql === copyExactRecord ? 'copy'
      : sql === matchExactRecord ? 'match' : undefined;
    if (phase !== undefined) {
      statement.get = new Proxy(statement.get, {
        apply(get, receiver, parameters: unknown[]) {
          const bindings = parameters[0] as Record<string, unknown> | undefined;
          if (bindings?.['?1'] === referenceNamespace) reads[phase]++;
          return Reflect.apply(get, receiver, parameters);
        },
      });
    }
    if (sql === insertRecordIfAbsent) {
      const connection = this;
      statement.run = new Proxy(statement.run, {
        apply(run, receiver, parameters: unknown[]) {
          const bindings = parameters[0] as Record<string, unknown> | undefined;
          const result = Reflect.apply(run, receiver, parameters);
          if (bindings?.['?1'] === 'public_index') headWrites.add(connection);
          if (bindings?.['?1'] === referenceNamespace && lostReplies === 0) {
            assert.equal(connection.isTransaction, true);
            referenceWrite = connection;
          }
          return result;
        },
      });
    }
    return statement;
  });
  async function checkSingleReference<T>(operation: () => Promise<T>): Promise<T> {
    const before = {...reads};
    const value = await operation();
    assert.deepEqual(reads, {observe: before.observe + 1, copy: before.copy + 1, match: before.match});
    return value;
  }
  process.chdir(project.directory);
  try {
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: '.actql'}, profile: 'mock'});
    const source = await readFile('churn-risk.aql', 'utf8');
    const query = source.slice(0, source.indexOf('|> INFER')).trimEnd() + ';';
    assert.deepEqual(await client.checkpoints(), {items: []});
    assert.deepEqual(await client.checkpoints({checkpointId: 'unknown-original'}), {items: []});
    // The original catalogue declares int64, whose schema-directed JSON wire
    // is canonical decimal String, not Number (language signed64-values).
    const result = await client.sql(query);
    assert.equal(lostReplies, 1);
    await assert.rejects(stat(join('.actql', 'state', 'effects')), {code: 'ENOENT'});
    const accountAdoption = await readFile(join('.actql', 'mock-account', 'adopted.json'));
    const availableUntil = publicationTime + 3600000;
    t.mock.timers.setTime(availableUntil - 1);
    assert.deepEqual(await checkSingleReference(() => result.all()), [
      {id: '001Acme', notes: 'Evaluating a competitor; usage down since June.', active_users: '4', trend: 'down'},
      {id: '001Globex', notes: 'Several support tickets about the new pricing.', active_users: '12', trend: 'flat'},
    ]);
    await checkSingleReference(() => result.execution.status());
    await checkSingleReference(() => result.describe());
    const original = new DatabaseSync(join('.actql', storeLocation.stateDirectory, storeLocation.journalDatabaseFile));
    try {
      const reference = original.prepare('SELECT record_key, body FROM actql_records WHERE namespace = ?');
      const submitted = reference.all('client_submitted_intents');
      assert.equal(submitted.length, 1);
      const requestId = submitted[0].record_key;
      assert(typeof requestId === 'string');
      const cancellation = await client.cancelRequest(requestId);
      assert.equal(cancellation.kind, 'already_terminal');
      assert.deepEqual(cancellation.ref, result.execution.ref);
      const point = reference.get(referenceNamespace);
      assert(typeof point?.record_key === 'string' && point.body instanceof Uint8Array);
      const {record_key: key, body} = point;
      const retention = original.prepare("SELECT body FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?")
        .get(Buffer.from(body).toString());
      assert(retention?.body instanceof Uint8Array);
      const retained: {available_until: string} = JSON.parse(Buffer.from(retention.body).toString());
      assert.equal(Date.parse(retained.available_until), availableUntil);
      const set = original.prepare('UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ?');
      for (const changed of ['malformed', 'sha256:' + 'e'.repeat(64)]) {
        assert.equal(set.run(Buffer.from(changed), referenceNamespace, key).changes, 1);
        await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
      }
      assert.equal(original.prepare('DELETE FROM actql_records WHERE namespace = ? AND record_key = ?')
        .run(referenceNamespace, key).changes, 1);
      await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
      await assert.rejects(result.all(), {code: 'ClientHostFailure'});
      await assert.rejects(result.execution.status(), {code: 'ClientHostFailure'});
      assert.equal(original.prepare(localSqliteCombinedFormat.insertRecordIfAbsent)
        .run(referenceNamespace, key, body).changes, 1);
    } finally {original.close();}
    await client.close();
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: '.actql'}, profile: 'mock'});
    assert.deepEqual(await readFile(join('.actql', 'mock-account', 'adopted.json')), accountAdoption);
    const reopened = (await client.attach(result.ref.run)).result(result.ref.resultName);
    await checkSingleReference(() => reopened.describe());
    t.mock.timers.setTime(availableUntil + 1);
    await assert.rejects(reopened.all(), {code: 'ResultUnavailable'});
  } catch (cause) {
    t.diagnostic(JSON.stringify(describeFailure(cause)));
    throw cause;
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary actual Mock Host runs original Quickstart INFER after a lost settlement reply', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-infer-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd(); let client, primaryFailure;
  process.chdir(project.directory);
  try {
    const exec = DatabaseSync.prototype.exec;
    let running = false, lostSettlement = false;
    const settlementReply = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      if (running && !lostSettlement && sql === 'COMMIT' && this.prepare(
        "SELECT 1 FROM actql_records WHERE namespace = 'client_model_call_settlements' LIMIT 1",
      ).get() !== undefined) {
        exec.call(this, sql);
        lostSettlement = true;
        throw new Error('Lost Model settlement COMMIT acknowledgement');
      }
      return exec.call(this, sql);
    });
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: '.actql'}, profile: 'mock'});
    const source = await readFile('churn-risk.aql', 'utf8');
    const query = source.slice(0, source.indexOf('|> EFFECT')).trimEnd() + ';';
    running = true;
    assert.deepEqual(await client.sql(query).all(), [
      {id: '001Acme', notes: 'Evaluating a competitor; usage down since June.', active_users: '4', trend: 'down',
        risk: {input_key: {id: '001Acme'}, outcome: 'ok',
          value: {level: 'high', reason: 'falling usage and a competitor evaluation'}}},
      {id: '001Globex', notes: 'Several support tickets about the new pricing.', active_users: '12', trend: 'flat',
        risk: {input_key: {id: '001Globex'}, outcome: 'ok',
          value: {level: 'high', reason: 'support tickets about pricing'}}},
    ]);
    settlementReply.mock.restore();
    assert.equal(lostSettlement, true);
    const original: MockData = JSON.parse(await readFile('mock/data.json', 'utf8'));
    assert.deepEqual(original.salesforce.Account.rows.map(row => row.Churn_Risk__c), ['low', 'medium']);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join('.actql', stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const count = database.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?');
      assert.equal(count.get('client_model_call_scopes')?.n, 1);
      assert.equal(count.get('client_model_call_originals')?.n, 2);
      assert.equal(count.get('client_model_call_settlements')?.n, 2);
    } finally {
      database.close();
    }
    await assert.rejects(stat(join('.actql', 'checkpoints', 'journal')), {code: 'ENOENT'});
  } catch (error) {
    primaryFailure = error;
    throw error;
  } finally {
    try {await client?.close();}
    catch (cleanupFailure) {
      if (primaryFailure !== undefined) {
        // Both failures remain failures. Do not hide the first public
        // operation behind its independently pending physical cleanup.
        t.diagnostic(JSON.stringify({primary: describeFailure(primaryFailure), cleanup: describeFailure(cleanupFailure)}));
        throw new AggregateError([primaryFailure, cleanupFailure],
          'Original INFER failed and Host cleanup remains pending', {cause: primaryFailure});
      }
      throw cleanupFailure;
    } finally {process.chdir(cwd);}
  }
});

test('ordinary actual Mock Host approves and publishes the original Quickstart Effect after reopening', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-effect-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd(); let client, primaryFailure;
  t.diagnostic(JSON.stringify({project: project.directory}));
  process.chdir(project.directory);
  try {
    const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: '.actql', authorization: {observe(name: string, facts: unknown) {
        if (name === 'dispatch_failed') t.diagnostic(JSON.stringify({name, facts}));
      }}}, profile: 'mock'});
    client = await open();
    const before = await readFile('mock/data.json', 'utf8');
    const source = await readFile('churn-risk.aql', 'utf8');
    const execution = await client.startSource(source, {format: 'aql', stopBefore: 'commit'});
    const state = await execution.wait();
    t.diagnostic(JSON.stringify({ref: execution.ref, state}));
    assert.equal(state.status, 'waiting_checkpoint');
    const checkpoint = state.checkpoint;
    assert.ok(checkpoint && typeof checkpoint.id === 'string');
    assert.equal(await readFile('mock/data.json', 'utf8'), before);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const journalPath = join('.actql', stateDirectory, journalDatabaseFile);
    const effectLedger = (database: DatabaseSync) => database.prepare(
      'SELECT record_key, revision, body FROM actql_records WHERE namespace = ? ORDER BY record_key',
    ).all('client_effect_ledger_entries');
    const waitingStore = new DatabaseSync(journalPath, {readOnly: true});
    const prepared = (() => {
      try {
        const rows = effectLedger(waitingStore);
        const entries = rows.map(row => ({
          key: row.record_key as string,
          revision: row.revision,
          entry: JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')) as Readonly<{
            state: string; attempt_sequence: number; self_cid: string; canonical_request_cid: string;
          }>,
        }));
        assert.equal(entries.length, 2);
        assert.equal(new Set(entries.map(({entry}) => entry.canonical_request_cid)).size, 2);
        for (const {key, revision, entry} of entries) {
          assert.equal(key.split('/')[1], checkpoint.checkpoint_cid);
          assert.equal(key.split('/')[2], entry.self_cid);
          assert.equal(revision, 0);
          assert.equal(entry.state, 'prepared');
          assert.equal(entry.attempt_sequence, 0);
        }
        return rows;
      } finally {waitingStore.close();}
    })();
    const page = await client.checkpoints({checkpointId: checkpoint.id});
    assert.equal(page.items.length, 1);
    assert.equal(page.items[0].checkpointCid, checkpoint.checkpoint_cid);
    assert.deepEqual((await client.checkpoints()).items, page.items);
    const review = await client.reviewCheckpoint(page.items[0]);
    const body: {version: unknown; displayed_rows: {target_row_identity: string}[]; encryption_required: unknown} =
      JSON.parse(Buffer.from(review.bytes).toString('utf8'));
    assert.equal(body.version, 'actql-review-projection/0.1');
    assert.equal(body.displayed_rows.length, 2);
    assert.equal(body.encryption_required, true);
    assert.deepEqual(body.displayed_rows.map(row => row.target_row_identity).sort(), ['001Acme', '001Globex']);
    await client.close();
    client = await open();
    const reopened = await (await client.attach(execution.ref)).status();
    assert.equal(reopened.status, 'waiting_checkpoint');
    assert.equal(reopened.checkpoint?.checkpoint_cid, checkpoint.checkpoint_cid);
    const retained = await client.checkpoints({checkpointId: checkpoint.id});
    assert.equal(retained.items.length, 1);
    assert.equal(retained.items[0].checkpointCid, checkpoint.checkpoint_cid);
    assert.deepEqual((await client.reviewCheckpoint(retained.items[0])).bytes, review.bytes);
    const approved = await client.approve(checkpoint.id);
    assert.equal(approved.results.length, 1);
    assert.equal(approved.results[0].checkpointCid, checkpoint.checkpoint_cid);
    assert.equal(approved.results[0].status, 'committed');
    assert.equal(approved.results[0].decision, 'approved');
    const resumed = await client.attach(execution.ref);
    assert.equal((await resumed.wait()).status, 'succeeded');
    const rows = await resumed.result('updates').all();
    assert.deepEqual(rows.map(row => row['id']).sort(), ['001Acme', '001Globex']);
    const db = new DatabaseSync(journalPath, {readOnly: true});
    try {
      const states = effectLedger(db).map(row => ({row,
        state: JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')).state}));
      assert.deepEqual(states.filter(entry => entry.state === 'prepared').map(entry => entry.row), prepared);
      assert.deepEqual(states.map(entry => entry.state).sort(),
        ['applied', 'applied', 'dispatching', 'dispatching', 'prepared', 'prepared']);
      assert.equal(db.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'public_index'").get()?.n, 1);
      const run = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
      const saved = JSON.parse(Buffer.from(run!.body as Uint8Array).toString('utf8'));
      const {verified_wire} = JSON.parse(saved.checkpoint);
      const {host_attestation, verified_reviewer_id} = JSON.parse(verified_wire);
      const runtime = await loadCheckpointRuntime();
      const attestation = JSON.parse(runtime.verifiedAttestationPreimage(verified_wire));
      const hostPublicKey = createPublicKey(await readFile(join('.actql', 'mock-account', 'host.pem')));
      assert.equal(verified_reviewer_id, 'local-mock');
      assert.equal(host_attestation.host_key_id, 'local-mock-host');
      assert.equal(attestation.ok, true);
      assert.equal(verify(null, Buffer.from(attestation.preimage),
        hostPublicKey, Buffer.from(host_attestation.signature, 'base64')), true);
      const readSigningRevision = db.prepare("SELECT revision FROM actql_records WHERE namespace = 'client_local_signing' AND record_key = ?");
      const signing = readSigningRevision.get(checkpoint.checkpoint_cid);
      assert.ok(signing);
      const sent = await readFile('mock/data.json', 'utf8');
      const accounts = JSON.parse(sent).salesforce.Account.rows as readonly {id: string; Churn_Risk__c: string}[];
      assert.deepEqual(accounts.map(row => [row.id, row.Churn_Risk__c]).sort(),
        [['001Acme', 'high'], ['001Globex', 'high']]);
      assert.equal((await client.resolveCheckpoints(approved.signed)).results[0].status, 'duplicate');
      assert.deepEqual(readSigningRevision.get(checkpoint.checkpoint_cid), signing);
      assert.equal(await readFile('mock/data.json', 'utf8'), sent);
    } finally {db.close();}
    assert.deepEqual((await client.checkpoints({checkpointId: checkpoint.id})).items, []);
    await client.close();
    client = await open();
    assert.deepEqual(await (await client.attach(execution.ref)).result('updates').all(), rows);
  } catch (error) {
    t.diagnostic(JSON.stringify({originalFailure: describeFailure(error)}));
    primaryFailure = error; throw error;
  }
  finally {
    try {await client?.close();}
    catch (cleanupFailure) {
      if (primaryFailure !== undefined) {
        t.diagnostic(JSON.stringify({primary: describeFailure(primaryFailure), cleanup: describeFailure(cleanupFailure)}));
        throw new AggregateError([primaryFailure, cleanupFailure],
          'Original Effect failed and Host cleanup remains pending', {cause: primaryFailure});
      }
      throw cleanupFailure;
    } finally {process.chdir(cwd);}
  }
});

test('ordinary actual Mock Host preserves an uncertain Effect after reopening', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-effect-uncertain-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd();
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory: '.actql'}, profile: 'mock'});
  const replace = fs.rename;
  let replacements = 0;
  let client;
  process.chdir(project.directory);
  try {
    client = await open();
    const source = await readFile('churn-risk.aql', 'utf8');
    const execution = await client.startSource(source, {format: 'aql', stopBefore: 'commit'});
    const {checkpoint} = await execution.wait();
    assert.ok(checkpoint && typeof checkpoint.id === 'string');
    await client.close();
    const pathname = join(project.directory, 'mock', 'data.json');
    fs.rename = async (from, to) => {
      await replace(from, to);
      if (to === pathname && ++replacements === 1) throw new Error('Mock Effect write acknowledgment lost');
    };
    syncBuiltinESMExports();
    client = await open();
    const approved = await client.approve(checkpoint.id);
    assert.equal(approved.results[0].status, 'committed');
    const resumed = await client.attach(execution.ref);
    assert.equal((await resumed.wait({signal: AbortSignal.timeout(15000)})).status, 'needs_reconciliation');
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join('.actql', stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const stored = database.prepare('SELECT body FROM actql_records WHERE namespace = ?');
      const states = stored.all('client_effect_ledger_entries').map(({body}) =>
        JSON.parse(Buffer.from(body as Uint8Array).toString('utf8')).state).sort();
      assert.deepEqual(states, ['dispatching', 'prepared', 'prepared', 'unknown']);
      assert.equal(stored.all('public_index').length, 0);
    } finally {database.close();}
    assert.equal(replacements, 1);
    const delivered = await readFile(pathname);
    await client.close();
    client = await open();
    assert.equal((await (await client.attach(execution.ref)).status()).status, 'needs_reconciliation');
    assert.equal((await client.resolveCheckpoints(approved.signed)).results[0].status, 'duplicate');
    assert.deepEqual(await readFile(pathname), delivered);
    assert.equal(replacements, 1);
  } catch (cause) {
    t.diagnostic(JSON.stringify(describeFailure(cause)));
    throw cause;
  } finally {
    fs.rename = replace;
    syncBuiltinESMExports();
    try {await client?.close();} finally {process.chdir(cwd);}
  }
});

test('ordinary actual Mock Host closes a refused Effect before dispatch', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-effect-refusal-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd();
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory: '.actql'}, profile: 'mock'});
  let client;
  process.chdir(project.directory);
  try {
    client = await open();
    const source = await readFile('churn-risk.aql', 'utf8');
    const execution = await client.startSource(source, {format: 'aql', stopBefore: 'commit'});
    const {checkpoint} = await execution.wait();
    assert.ok(checkpoint && typeof checkpoint.id === 'string');
    await client.close();
    const data = JSON.parse(await readFile('mock/data.json', 'utf8')) as MockData;
    data.salesforce.Account.rows[0].Churn_Risk__c = 'changed-after-review';
    const changed = canonicalJson(data);
    await writeFile('mock/data.json', changed);
    client = await open();
    assert.equal((await client.approve(checkpoint.id)).results[0].status, 'committed');
    const resumed = await client.attach(execution.ref);
    assert.equal((await resumed.wait({signal: AbortSignal.timeout(15000)})).status, 'failed');
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join('.actql', stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const stored = database.prepare('SELECT body FROM actql_records WHERE namespace = ?');
      assert.deepEqual(stored.all('client_effect_ledger_entries').map(({body}) =>
        JSON.parse(Buffer.from(body as Uint8Array).toString('utf8')).state), ['prepared', 'prepared']);
      assert.equal(stored.all('public_index').length, 0);
    } finally {database.close();}
    assert.equal(await readFile('mock/data.json', 'utf8'), changed);
  } catch (cause) {
    t.diagnostic(JSON.stringify(describeFailure(cause)));
    throw cause;
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});
