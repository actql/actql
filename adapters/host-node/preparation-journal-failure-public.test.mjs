import test, {before} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {createServer} from 'node:https';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import fs, {mkdir, mkdtemp, readdir, realpath, rm, stat} from 'node:fs/promises';
import {tmpdir, userInfo} from 'node:os';
import {join, sep} from 'node:path';
import {createRequire, syncBuiltinESMExports} from 'node:module';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {verifyLocalSourceRuntime,assertSourceRuntimeReceiptCurrent} from '../../scripts/verify-local-source-runtime.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {nodeTestArguments} from '../../scripts/test-execution.mjs';
import {assertPartialEffectSeedExit} from './fixtures/effect-crash-evidence.mjs';
import {localSqliteCombinedFormat, localSqliteFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
const {resultsDirectory} = localSqlitePublicationFormat.storeLocation;
const storePath = root => join(root, stateDirectory, journalDatabaseFile);
let open,connect,openInstalledRemoteHttpHost,getSubmissionInput,getSubmissionAttempt,coherence,localProjectFilesystem;
before(async()=>{
 const root = await realpath(fileURLToPath(new URL('../../', import.meta.url)));
 const parentReceipt = process.env.ACTQL_TEST_RESULT_STAGING_RECEIPT;
 if (parentReceipt === undefined) {
   coherence = await verifyLocalSourceRuntime(root);
 } else {
   coherence = JSON.parse(await fs.readFile(parentReceipt, 'utf8'));
   assert.equal(coherence.root, root);
   assertSourceRuntimeReceiptCurrent(coherence);
 }
 ({open,connect}=await import('../../packages/node/index.mjs'));
 ({openInstalledRemoteHttpHost}=await import('../../packages/local-node/http-host.mjs'));
 ({getSubmissionInput,getSubmissionAttempt}=await import('../../packages/sdk/index.mjs'));
 ({localProjectFilesystem}=await import('../../packages/local-node/adapters/host-node/local-files-native.mjs'));
});

async function openPublicationFaultHost(root, certificates) {
  if (certificates === undefined) {
    const client = await open({stateDir: root});
    return {client, close: () => client.close()};
  }
  const principal = userInfo().username;
  const host = await openInstalledRemoteHttpHost({directory: root,
    authenticate: authorization => authorization === 'Bearer publication-test-token' ? principal : undefined,
    authorization: {accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'publication-test', entries: [{entry_id: 'author', outcome: 'allow', principal: {all: true},
        connection: {all: true}, resource: {all: true}, operation: {any_of: ['read', 'write']}, exclusions: []}]})},
  });
  const server = createServer({key: certificates.key, cert: certificates.cert}, host.handler);
  let client;
  async function close() {
    try {await client?.close();}
    finally {
      try {
        server.closeAllConnections();
        if (server.listening) await new Promise(resolve => server.close(resolve));
      } finally {await host.close();}
    }
  }
  try {
    await new Promise((resolve, reject) => server.once('error', reject).listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', token: 'publication-test-token',
      endpoint: `https://127.0.0.1:${server.address().port}/`});
    return {client, close};
  } catch (cause) {
    await close();
    throw cause;
  }
}

function resultStagingSnapshot(root) {
  const database = new DatabaseSync(storePath(root), {readOnly: true});
  try {
    return {
      records: database.prepare(`SELECT namespace, record_key AS key, revision, hex(body) AS body FROM actql_records
        WHERE namespace IN ('public_index', 'publication_payload', 'publication_payload_allocation',
          'publication_result_staging', 'committed_result', 'result_schema') ORDER BY namespace, record_key`).all(),
      reservations: database.prepare(`SELECT reservation_key AS key, reserved_bytes, reserved_objects FROM actql_capacity
        WHERE namespace = 'publication_payload' ORDER BY reservation_key`).all(),
    };
  } finally {database.close();}
}

function countClaimedRuns(root) {
  const database = new DatabaseSync(storePath(root), {readOnly: true});
  try {
    return database.prepare(`SELECT count(*) AS count FROM actql_records WHERE namespace = 'client_runs'
      AND json_extract(CAST(body AS TEXT), '$.physical_start_claimed') = 1`).get().count;
  } finally {database.close();}
}

for (const boundary of ['directory-before-ownership', 'file-before-ownership', 'private-bytes-before-intent',
  'writing', 'sealed', 'published',
  'foreign', 'schema-write-refused', 'schema-before-commit', 'recovery-before-directory-sync']) {
  const title = `ordinary Local recovers only the original staged Result after stopping at ${boundary}`;
  test(title, async t => {
    const childRoot = process.env.ACTQL_TEST_RESULT_STAGING_CHILD;
    const schemaRefused = boundary === 'schema-write-refused';
    const schemaInterrupted = boundary === 'schema-before-commit';
    const schemaBoundary = schemaRefused || schemaInterrupted;
    const recoveryInterrupted = boundary === 'recovery-before-directory-sync';
    if (childRoot !== undefined) {
      const reclaimName = process.env.ACTQL_TEST_RESULT_RECLAIM_NAME;
      if (recoveryInterrupted && reclaimName !== undefined) {
        const physical = localProjectFilesystem();
        const addon = Object.values(createRequire(import.meta.url).cache).find(entry => entry?.exports === physical);
        assert.ok(addon, 'the source checkout uses the cached Local Files native module');
        addon.exports = Object.freeze({
          ...physical,
          withFileRootDirectory(original, use) {
            return physical.withFileRootDirectory(original, loan => {
              let selectedUnlink = false;
              return use({
                stat: name => loan.stat(name),
                unlink(name) {
                  const outcome = loan.unlink(name);
                  if (name === reclaimName && outcome === 0) selectedUnlink = true;
                  return outcome;
                },
                rmdir: name => loan.rmdir(name),
                sync() {
                  if (selectedUnlink) process.exit(77);
                  return loan.sync();
                },
              });
            });
          },
        });
        const unexpected = await openPublicationFaultHost(childRoot);
        await unexpected.close();
        assert.fail('The selected recovery sync did not stop the process');
      }
      const interruptedOperation = {
        'directory-before-ownership': 'createPayloadArea',
        'file-before-ownership': 'openPayloadAreaFile',
        'private-bytes-before-intent': 'withPrivatePayloadFileWriter',
      }[boundary];
      if (interruptedOperation !== undefined) {
        const physical = localProjectFilesystem();
        const addon = Object.values(createRequire(import.meta.url).cache).find(entry => entry?.exports === physical);
        assert.ok(addon, 'the source checkout uses the cached Local Files native module');
        addon.exports = Object.freeze({
          ...physical,
          [interruptedOperation](...args) {
            const result = physical[interruptedOperation](...args);
            const selected = interruptedOperation === 'createPayloadArea' ? args[1].startsWith('alloc-')
              : interruptedOperation === 'openPayloadAreaFile' ? args[1] === 'payload'
              : args[1].byteLength > 0;
            if (selected) {
              process.exit(77);
            }
            return result;
          },
        });
      }
      const baseline = resultStagingSnapshot(childRoot);
      const payloads = new Set(baseline.reservations.map(row => row.key));
      const stopAt = boundary === 'foreign' || recoveryInterrupted ? 'sealed' : boundary;
      let schemaWrites = 0;
      const schemaTransactions = new WeakSet();
      const schemaResolution = [];
      if (schemaBoundary) {
        const selectedStatements = new WeakMap();
        const prepare = DatabaseSync.prototype.prepare;
        t.mock.method(DatabaseSync.prototype, 'prepare', function (sql) {
          const statement = prepare.call(this, sql);
          if ((sql === localSqliteFormat.insertRecord || sql === localSqliteFormat.insertRecordIfAbsent) &&
              this.location('main') === storePath(childRoot)) selectedStatements.set(statement, this);
          return statement;
        });
        const run = StatementSync.prototype.run;
        t.mock.method(StatementSync.prototype, 'run', function (...args) {
          const saved = run.apply(this, args);
          const database = selectedStatements.get(this);
          if (database && (args[0]?.['?1'] ?? args[0]) === 'result_schema' && schemaWrites === 0) {
            assert.equal(Number(saved.changes), 1);
            schemaWrites++;
            if (schemaInterrupted) {
              assert.equal(database.isTransaction, true);
              process.exit(77);
            }
            schemaTransactions.add(database);
            throw Object.assign(new Error('test refused schema after SQLite insertion'), {code: 'EIO'});
          }
          return saved;
        });
      }
      const exec = DatabaseSync.prototype.exec;
      t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
        const result = exec.call(this, sql);
        if ((sql === 'COMMIT' || sql === 'ROLLBACK') && schemaTransactions.delete(this)) schemaResolution.push(sql);
        if (sql !== 'COMMIT' || this.location('main') !== storePath(childRoot)) return result;
        if (stopAt === 'published') {
          const next = this.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'public_index'").get();
          if (next.n === 2) process.exit(77);
        } else {
          const rows = this.prepare(`SELECT record_key AS key, revision, CAST(body AS TEXT) AS body FROM actql_records
            WHERE namespace = 'publication_payload' AND revision >= 3`).all();
          if (rows.some(row => !payloads.has(row.key) && JSON.parse(row.body).state === stopAt)) process.exit(77);
        }
        return result;
      });
      const {client, close} = await openPublicationFaultHost(childRoot);
      try {
        const query = schemaBoundary
          ? 'WITH n AS (SELECT 9 AS amount) FROM n |> RESULT other |> WHERE amount > 0 |> RESULT filtered'
          : 'SELECT 17 AS id |> RESULT other';
        const run = await client.startSource(query, {format: 'aql'});
        const status = await run.wait({signal: AbortSignal.timeout(15000)});
        if (schemaRefused) {
          assert.equal(schemaWrites, 1);
          assert.deepEqual(schemaResolution, ['ROLLBACK']);
          assert.equal(status.result_available, false);
          await fs.writeFile(join(childRoot, '..', 'refused-run.json'),
            JSON.stringify({ref: run.ref, runId: status.run_id}), {flag: 'wx'});
          process.exit(77);
        }
        assert.fail('The selected publication boundary did not stop the process');
      } catch (error) {
        if (schemaBoundary) await close().catch(closeError => t.diagnostic(String(closeError)));
        else await close();
        throw error;
      }
    }

    const scratch = await mkdtemp(join(await realpath(tmpdir()), 'actql-cold-result-staging-'));
    const root = join(scratch, 'host');
    const receipt = join(scratch, 'source-runtime.json');
    await fs.writeFile(receipt, JSON.stringify(coherence), {flag: 'wx', mode: 0o600});
    let verified = false;
    t.after(async () => {
      if (verified) await rm(scratch, {recursive: true, force: true});
      else t.diagnostic(`Result staging fixture retained at ${scratch}`);
    });
    const first = await openPublicationFaultHost(root);
    let sibling;
    try {
      sibling = await first.client.startSource('SELECT 17 AS id |> RESULT answer', {format: 'aql'});
      assert.equal((await sibling.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    } finally {await first.close();}
    const baseline = resultStagingSnapshot(root);
    assert.equal(baseline.reservations.length, 1);
    const [{key: siblingKey}] = baseline.reservations;
    const directory = join(root, resultsDirectory);
    const siblingFile = join(directory, 'payload-' + siblingKey.slice(7));
    const siblingInode = (await stat(siblingFile, {bigint: true})).ino;
    const beforeFiles = (await readdir(directory, {recursive: true})).sort();

    const {NODE_TEST_CONTEXT: _outerContext, ...env} = process.env;
    const file = fileURLToPath(import.meta.url);
    function stopChild(extra = {}) {
      const child = spawnSync(process.execPath, nodeTestArguments(['--test-name-pattern', '^' + title + '$', file]), {
        env: {...env, ACTQL_TEST_RESULT_STAGING_CHILD: root, ACTQL_TEST_RESULT_STAGING_RECEIPT: receipt, ...extra},
        encoding: 'utf8', timeout: 30000,
      });
      assertPartialEffectSeedExit(child, file);
    }
    stopChild();
    if (boundary === 'foreign') {
      const database = new DatabaseSync(storePath(root));
      try {
        const before = database.prepare(`SELECT record_key AS key, CAST(body AS TEXT) AS body FROM actql_records
          WHERE namespace = 'publication_result_staging'`).get();
        assert.ok(before);
        const [, ...facts] = before.body.split('|');
        const replaced = Buffer.from([sibling.ref.runDefinitionCid, ...facts].join('|'));
        assert.equal(database.prepare(`UPDATE actql_records SET body = ?
          WHERE namespace = 'publication_result_staging' AND record_key = ?`).run(replaced, before.key).changes, 1);
      } finally {database.close();}
    }
    const interrupted = resultStagingSnapshot(root);
    const claimedBeforeReopen = schemaBoundary ? countClaimedRuns(root) : undefined;
    assert.equal(interrupted.reservations.length, schemaBoundary ? 3 : 2);
    if (schemaBoundary) {
      const visible = rows => rows.filter(row => ['public_index', 'committed_result', 'result_schema'].includes(row.namespace));
      assert.deepEqual(visible(interrupted.records), visible(baseline.records));
    }
    const interruptedFiles = (await readdir(directory, {recursive: true})).sort();
    assert(interruptedFiles.some(name => !beforeFiles.includes(name)));
    const privateOnly = boundary.endsWith('-before-ownership') || boundary === 'private-bytes-before-intent';
    const unknownDirectory = boundary === 'directory-before-ownership';
    const newFiles = interruptedFiles.filter(name => !beforeFiles.includes(name));
    async function observedUnownedFiles() {
      return Promise.all(newFiles.map(async name => {
        const {dev, ino, size} = await stat(join(directory, name), {bigint: true});
        return {name, dev, ino, size};
      }));
    }
    const unowned = unknownDirectory ? await observedUnownedFiles() : [];
    if (privateOnly) {
      const allocation = interrupted.records.find(row =>
        row.namespace === 'publication_payload_allocation' && row.key !== siblingKey);
      assert.ok(allocation);
      assert.equal(allocation.revision, unknownDirectory ? 0 : 1);
      assert.equal(newFiles.length, unknownDirectory ? 1 : 2);
      assert.equal(interrupted.records.find(row => row.namespace === 'publication_payload' &&
        row.key === allocation.key), undefined);
      const funded = interrupted.reservations.find(row => row.key === 'stage-' + allocation.key.slice(7));
      assert.ok(funded);
      assert.equal(funded.reserved_objects, 1);
      if (boundary === 'private-bytes-before-intent') {
        const file = newFiles.find(name => name.endsWith('/payload'));
        assert.ok(file);
        const bytes = (await stat(join(directory, file))).size;
        assert.ok(bytes > 0 && bytes <= funded.reserved_bytes);
      } else {
        assert.equal(funded.reserved_bytes, 0);
      }
    }
    assert.equal(interrupted.records.filter(row => row.namespace === 'publication_result_staging').length,
      boundary === 'published' ? 0 : schemaBoundary ? 2 : 1);
    if (recoveryInterrupted) {
      const pending = interrupted.reservations.find(row => row.key !== siblingKey);
      assert.ok(pending);
      const name = 'payload-' + pending.key.slice(7);
      assert.ok(newFiles.includes(name));
      stopChild({ACTQL_TEST_RESULT_RECLAIM_NAME: name});
      await assert.rejects(stat(join(directory, name)), {code: 'ENOENT'});
      assert.deepEqual(resultStagingSnapshot(root), interrupted,
        'the interrupted directory sync leaves the same journal records and capacity');
    }
    const reclaimed = privateOnly && !unknownDirectory || boundary === 'writing' || boundary === 'sealed' ||
      schemaBoundary || recoveryInterrupted;
    const expected = reclaimed ? baseline : interrupted;
    const reopenCount = privateOnly ? 2 : 1;
    for (let reopen = 0; reopen < reopenCount; reopen++) {
      const second = await openPublicationFaultHost(root);
      try {
        const original = await second.client.attach(sibling.ref);
        assert.deepEqual(await original.result('answer').all(), [{id: 17}]);
        if (schemaRefused) {
          const {ref, runId} = JSON.parse(await fs.readFile(join(scratch, 'refused-run.json'), 'utf8'));
          const refused = await second.client.attach(ref);
          assert.equal((await refused.status()).run_id, runId);
          for (const result of ['other', 'filtered']) {
            await assert.rejects(refused.result(result).all(), {code: 'ResultUnavailable'});
          }
        }
      } finally {await second.close();}
      assert.deepEqual(resultStagingSnapshot(root), expected);
      assert.equal((await stat(siblingFile, {bigint: true})).ino, siblingInode);
      assert.deepEqual((await readdir(directory, {recursive: true})).sort(),
        reclaimed ? beforeFiles : interruptedFiles);
      if (schemaBoundary) assert.equal(countClaimedRuns(root), claimedBeforeReopen);
      if (unknownDirectory) assert.deepEqual(await observedUnownedFiles(), unowned);
    }
    verified = true;
  });
}

for (const entrance of ['Local', 'HTTPS']) {
for (const [point, operation, refuseClose] of [
  ['allocation directory sync', 'syncPayloadArea', false],
  ['allocation file open', 'openPayloadAreaFile', false],
  ['allocation file sync', 'syncPayloadAreaFile', false],
  ['stage', 'withPayloadFileStaging', false],
  ['stage acknowledgement', 'withPayloadFileStaging', false],
  ['append', 'withFileRootWriter', false],
  ['finalize', 'withPayloadFilePublication', false],
  ['append', 'withFileRootWriter', true],
]) {
  test(`ordinary ${entrance} reclaims its unpublished Result after ${point} fails${refuseClose ? ' and close needs a retry' : ''}`, async t => {
    const scratch = await mkdtemp(join(await realpath(tmpdir()), 'actql-result-write-refusal-'));
    const root = join(scratch, 'host');
    const trust = getCACertificates('default');
    let session, inspected = false;
    t.after(async () => {
      try {await session?.close();}
      finally {
        setDefaultCACertificates(trust);
        if (inspected) await rm(scratch, {recursive: true, force: true});
        else t.diagnostic(`Result fault fixture retained at ${scratch}`);
      }
    });
    let certificates;
    if (entrance === 'HTTPS') {
      const tls = join(scratch, 'tls');
      await mkdir(tls);
      certificates = await fixtureCertificates(tls);
      setDefaultCACertificates([...trust, certificates.ca.toString('utf8')]);
    }
    const physical = localProjectFilesystem();
    const addon = Object.values(createRequire(import.meta.url).cache).find(entry => entry?.exports === physical);
    assert.ok(addon, 'the source checkout uses the cached Local Files native module');
    let client, armed = false, failures = 0, opened = 0, selectedArea, selectedFile, closeRefusals = 0;
    function fault(name, expected, args) {
      if (armed && name === operation && expected !== undefined && args[0] === expected && failures === 0) {
        failures++;
        if (point === 'stage acknowledgement') physical[name](...args);
        throw Object.assign(new Error(`test refused Result payload ${point}`), {code: 'EIO'});
      }
      return physical[name](...args);
    }
    const beforeFile = operation === 'syncPayloadArea' || operation === 'openPayloadAreaFile';
    addon.exports = Object.freeze({
      ...physical,
      createPayloadArea(...args) {
        const area = physical.createPayloadArea(...args);
        if (armed) selectedArea = area;
        return area;
      },
      syncPayloadArea(...args) {return fault('syncPayloadArea', selectedArea, args);},
      openPayloadAreaFile(...args) {
        const file = fault('openPayloadAreaFile', selectedArea, args);
        if (armed) {
          opened++;
          selectedFile = file;
        }
        return file;
      },
      ...(beforeFile ? {} : {[operation](...args) {return fault(operation, selectedFile, args);}}),
      fileRootClose(file) {
        if (refuseClose && file === selectedFile && failures === 1 && closeRefusals === 0) {
          closeRefusals++;
          const database = new DatabaseSync(storePath(root), {readOnly: true});
          try {
            assert.equal(database.prepare(`SELECT count(*) AS n FROM actql_capacity
              WHERE namespace = 'publication_payload'`).get().n, 2);
          } finally {database.close();}
          return {outcome: 'pending', errno: 0};
        }
        return physical.fileRootClose(file);
      },
    });
    t.after(() => {addon.exports = physical;});
    async function observePublication() {
      const database = new DatabaseSync(storePath(root), {readOnly: true});
      try {
        return {
          capacity: database.prepare(`SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity
            WHERE namespace = 'publication_payload' ORDER BY reservation_key`).all(),
          indexes: database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
            WHERE namespace IN ('public_index', 'committed_result') ORDER BY namespace, record_key`).all(),
          files: (await readdir(join(root, resultsDirectory), {recursive: true})).sort(),
        };
      } finally {database.close();}
    }

    session = await openPublicationFaultHost(root, certificates);
    client = session.client;
    const sibling = await client.startSource('SELECT 5 AS id |> RESULT answer', {
      format: 'aql', submissionRef: client.newSubmission(),
    });
    assert.equal((await sibling.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    const before = await observePublication();
    assert.equal(before.capacity.length, 1);
    armed = true;
    const run = await client.startSource('SELECT 9 AS id |> RESULT answer', {
      format: 'aql', submissionRef: client.newSubmission(),
    });
    const failed = await run.wait({signal: AbortSignal.timeout(15000)});
    assert.equal(failed.status, 'failed');
    assert.equal(failed.result_available, false);
    assert.equal(failed.terminal_error.code, 'ACTQL_E_UNPUBLISHED_RUN');
    const expectedOpen = beforeFile ? 0 : 1;
    assert.deepEqual({failures, opened}, {failures: 1, opened: expectedOpen});
    const afterFailure = refuseClose ? undefined : await observePublication();
    await session.close();
    session = undefined;
    assert.equal(closeRefusals, Number(refuseClose));
    const afterClose = await observePublication();
    session = await openPublicationFaultHost(root, certificates);
    client = session.client;
    const restored = await client.attach(run.ref);
    const state = await restored.status();
    assert.equal(state.run_id, failed.run_id);
    assert.equal(state.status, 'failed');
    assert.equal(state.result_available, false);
    const afterReopen = await observePublication();
    const retained = await client.attach(sibling.ref);
    assert.deepEqual(await retained.result('answer').all(), [{id: 5}]);
    assert.deepEqual({failures, opened}, {failures: 1, opened: expectedOpen});
    for (const [phase, observed] of Object.entries({before, afterFailure, afterClose, afterReopen})) {
      if (observed !== undefined) t.diagnostic(JSON.stringify({phase,
        reservedBytes: observed.capacity.map(row => row.reserved_bytes),
        allocationDirectories: observed.files.filter(name => /^alloc-[^/]+$/u.test(name)).length,
      }));
    }
    assert.deepEqual({afterFailure, afterClose, afterReopen},
      {afterFailure: refuseClose ? undefined : before, afterClose: before, afterReopen: before});
    assertSourceRuntimeReceiptCurrent(coherence);
    inspected = true;
  });
}
}

for (const [name, source, terminal] of [
  ['ordinary Local confirms the original physical stop after a lost COMMIT reply',
    'SELECT 9 AS answer', 'succeeded'],
  ['ordinary Local retains a real scalar failure and confirms physical stop after a lost COMMIT reply',
    'SELECT TRY_TIMESTAMP(CAST(1 / 0 AS STRING)) AS value', 'failed'],
]) {
  test(name, async t => {
    const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-physical-stop-reply-'));
    const prepare = DatabaseSync.prototype.prepare;
    const exec = DatabaseSync.prototype.exec;
    const runStatement = StatementSync.prototype.run;
    const updates = new WeakMap();
    const stopped = new WeakSet();
    let stopWrites = 0, lost = 0, client;
    t.after(async () => {
      await client?.close();
      await rm(root, {recursive: true, force: true});
    });
    t.mock.method(DatabaseSync.prototype, 'prepare', function (sql) {
      const statement = Reflect.apply(prepare, this, [sql]);
      if (sql === localSqliteFormat.replaceRecord) updates.set(statement, this);
      return statement;
    });
    t.mock.method(StatementSync.prototype, 'run', function (...args) {
      const bindings = args[0];
      const database = bindings?.['?1'] === 'client_runs' ? updates.get(this) : undefined;
      const previous = database && Reflect.apply(prepare, database,
        ['SELECT body FROM actql_records WHERE namespace = ? AND record_key = ?']).get('client_runs', bindings['?2']);
      const result = Reflect.apply(runStatement, this, args);
      // Only physical stop advances the Run revision without replacing its body.
      if (previous && Number(result.changes) === 1 && Buffer.from(previous.body).equals(bindings['?4'])) {
        stopWrites++;
        stopped.add(database);
      }
      return result;
    });
    t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
      const result = Reflect.apply(exec, this, [sql]);
      if (sql === 'COMMIT' && stopped.delete(this) && lost === 0) {
        lost++;
        throw new Error('test lost the original stop COMMIT reply');
      }
      return result;
    });
    client = await open({stateDir: root});
    const original = await client.startSource(source, {
      format: 'sql', submissionRef: client.newSubmission({nonce: 'shared-status-stop'}),
    });
    const completed = await original.wait({signal: AbortSignal.timeout(15000)});
    assert.equal(completed.status, terminal);
    if (terminal === 'failed') {
      assert.equal(completed.control.physical_stop, 'confirmed');
      assert.equal(completed.terminal_error.code, 'ACTQL_E_UNPUBLISHED_RUN');
      assert.match(completed.terminal_error.message, /evaluation\.arithmetic_failure/);
      assert.equal(completed.result_available, false);
      await assert.rejects(original.result('main').all(), {code: 'ResultUnavailable'});
    }
    await client.close();
    client = await open({stateDir: root});
    const retained = await client.attach(original.ref);
    const state = await retained.status();
    assert.equal(state.run_id, completed.run_id);
    assert.equal(state.status, terminal);
    assert.equal(state.result_available, terminal === 'succeeded');
    assert.equal(state.control.physical_stop, 'confirmed');
    assert.equal((await retained.status()).revision, state.revision);
    assert.deepEqual({stopWrites, lost}, {stopWrites: 1, lost: 1});
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

test('ordinary Local rolls back its physical start when the execution-owner receipt is refused', async t => {
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-physical-start-owner-refusal-'));
  const prepare = DatabaseSync.prototype.prepare;
  const runStatement = StatementSync.prototype.run;
  const inserts = new WeakSet();
  const refusal = new Error('test refused the execution-owner receipt');
  const fault = Promise.withResolvers();
  let host, refused = 0;
  t.after(async () => {
    await host?.close();
    await rm(root, {recursive: true, force: true});
  });
  t.mock.method(DatabaseSync.prototype, 'prepare', function(sql) {
    const statement = Reflect.apply(prepare, this, [sql]);
    if (this.location('main') === storePath(root) &&
        (sql === localSqliteFormat.insertRecord || sql === localSqliteFormat.insertRecordIfAbsent)) {
      inserts.add(statement);
    }
    return statement;
  });
  t.mock.method(StatementSync.prototype, 'run', function(...args) {
    if (inserts.has(this) && (args[0]?.['?1'] ?? args[0]) === 'client_local_execution_owners') {
      if (refused === 0) {
        refused++;
        fault.resolve();
        throw refusal;
      }
    }
    return Reflect.apply(runStatement, this, args);
  });
  host = await open({stateDir: root});
  const run = await host.startSource('SELECT 9 AS answer', {format: 'sql'});
  const signal = AbortSignal.timeout(15000);
  let stopWaiting;
  try {
    await Promise.race([fault.promise, new Promise((_, reject) => {
      stopWaiting = () => reject(signal.reason);
      signal.addEventListener('abort', stopWaiting, {once: true});
    })]);
  } finally {signal.removeEventListener('abort', stopWaiting);}
  const status = await run.status();
  assert.equal(status.result_available, false);
  assert.equal(refused, 1);
  const original = new DatabaseSync(storePath(root), {readOnly: true});
  try {
    assert.equal(original.prepare(`SELECT count(*) AS n FROM actql_records
      WHERE namespace IN ('client_local_execution_owners', 'public_index')`).get().n, 0);
    const {body} = original.prepare(`SELECT body FROM actql_records WHERE namespace='client_runs'`).get();
    assert.equal(JSON.parse(Buffer.from(body).toString('utf8')).physical_start_claimed, false);
  } finally {original.close();}
  assertSourceRuntimeReceiptCurrent(coherence);
});

test('a refused Facts Write cannot leave a Run or publication in the installed Journal', async t => {
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-run-facts-refusal-'));
  const prepare = DatabaseSync.prototype.prepare;
  const runStatement = StatementSync.prototype.run;
  const inserts = new WeakSet();
  let host, refused = 0;
  t.after(async () => {
    await host?.close();
    await rm(root, {recursive: true, force: true});
  });
  t.mock.method(DatabaseSync.prototype, 'prepare', function(sql) {
    const statement = Reflect.apply(prepare, this, [sql]);
    if (this.location('main') === storePath(root) &&
        (sql === localSqliteFormat.insertRecord || sql === localSqliteFormat.insertRecordIfAbsent)) inserts.add(statement);
    return statement;
  });
  t.mock.method(StatementSync.prototype, 'run', function(...args) {
    if (inserts.has(this) && (args[0]?.['?1'] ?? args[0]) === 'client_run_explanation_originals') {
      refused++;
      throw new Error('test refused the original compiler Facts');
    }
    return Reflect.apply(runStatement, this, args);
  });
  host = await open({stateDir: root});
  const reference = host.newSubmission({nonce: 'compiler-facts-failure'});
  await assert.rejects(host.startSource('SELECT 9 AS answer', {format: 'sql', submissionRef: reference}),
    {code: 'SubmissionUnknown'});
  assert.equal(refused, 1);
  const original = new DatabaseSync(storePath(root), {readOnly: true});
  try {
    assert.equal(original.prepare(`SELECT count(*) AS n FROM actql_records
      WHERE namespace IN ('client_runs', 'client_run_explanation_originals', 'public_index')`).get().n, 0);
  } finally {original.close();}
  assertSourceRuntimeReceiptCurrent(coherence);
});

for (const applied of [false, true]) {
  test(`ordinary Local observes its publication when a COMMIT reply is lost ${applied ? 'after' : 'before'} execution`, async t => {
    const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-reply-'));
    const prepare = DatabaseSync.prototype.prepare;
    const runStatement = StatementSync.prototype.run;
    const exec = DatabaseSync.prototype.exec;
    const inserts = new WeakMap();
    const staged = new WeakSet();
    let indexWrites = 0, lostReplies = 0, client;
    const savedPublication = () => {
      const database = new DatabaseSync(storePath(stateDir), {readOnly: true});
      try {
        return {
          records: database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
            WHERE namespace IN ('public_index', 'committed_result') ORDER BY namespace, record_key`).all(),
          capacity: database.prepare(`SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity
            WHERE namespace = 'publication_payload' ORDER BY reservation_key`).all(),
          physicalClaims: database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs' " +
            "AND json_extract(CAST(body AS TEXT), '$.physical_start_claimed') = 1").get().n,
        };
      } finally {
        database.close();
      }
    };
    t.after(async () => {
      try {
        if (applied || client === undefined) await client?.close();
        else await assert.rejects(client.close(), {code: 'ClientCleanupPending'});
      } finally {
        await rm(stateDir, {recursive: true, force: true});
      }
    });
    t.mock.method(DatabaseSync.prototype, 'prepare', function (sql) {
      const statement = Reflect.apply(prepare, this, [sql]);
      if (sql === localSqliteFormat.insertRecordIfAbsent) inserts.set(statement, this);
      return statement;
    });
    t.mock.method(StatementSync.prototype, 'run', function (...args) {
      const result = Reflect.apply(runStatement, this, args);
      const database = (args[0]?.['?1'] ?? args[0]) === 'public_index' ? inserts.get(this) : undefined;
      if (database !== undefined && Number(result.changes) === 1) {
        indexWrites++;
        staged.add(database);
      }
      return result;
    });
    t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
      if (sql !== 'COMMIT' || !staged.delete(this) || lostReplies !== 0) {
        return Reflect.apply(exec, this, [sql]);
      }
      if (applied) Reflect.apply(exec, this, [sql]);
      lostReplies++;
      throw new Error('test lost the original publication COMMIT reply');
    });

    client = await open({stateDir});
    const query = 'WITH n AS (SELECT 9 AS id) FROM n |> RESULT answer |> WHERE id > 0 |> RESULT sibling';
    const submissionRef = client.newSubmission({nonce: 'publication-reply'});
    const original = await client.startSource(query, {format: 'aql', submissionRef, attemptId: 'original-write'});
    assert.equal(getSubmissionAttempt(original)?.kind, 'recorded');
    const completed = await original.wait({signal: AbortSignal.timeout(15000)});
    assert.equal(completed.status, applied ? 'succeeded' : 'needs_reconciliation');
    const saved = savedPublication();
    assert.deepEqual(saved.records.map(row => [row.namespace, row.revision]), applied ? [
      ['committed_result', 0], ['committed_result', 0], ['public_index', 0],
    ] : []);
    if (applied) {
      assert.ok(saved.capacity.some(row => row.reserved_bytes > 0 && row.reserved_objects > 0));
      assert.deepEqual(Object.keys(completed.result_availability).sort(), ['answer', 'sibling']);
      await client.close();
      client = await open({stateDir});
      const retained = await client.attach(original.ref);
      assert.equal((await retained.status()).run_id, completed.run_id);
      assert.equal(saved.physicalClaims, 1);
      const repeated = await client.startSource(query, {format: 'aql', submissionRef, attemptId: 'cold-repeat'});
      assert.equal(getSubmissionAttempt(repeated)?.kind, 'already_satisfied');
      assert.deepEqual(repeated.ref, original.ref);
      assert.equal((await repeated.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
      assert.deepEqual(savedPublication(), saved, 'the same submission reuses the publication and physical claim');
      for (const name of ['answer', 'sibling']) {
        assert.deepEqual(await retained.result(name).all(), [{id: 9}], name);
      }
      assert.deepEqual(savedPublication(), saved, 'cold observation keeps the exact acknowledged bodies and charges');
    } else {
      for (const name of ['answer', 'sibling']) {
        await assert.rejects(original.result(name).all(), {code: 'ResultUnavailable'});
      }
    }
    assert.deepEqual({indexWrites, lostReplies}, {indexWrites: 1, lostReplies: 1});
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

function observeDeliveryStartUsage(root) {
  const database = new DatabaseSync(storePath(root), {readOnly: true});
  try {
    const charges = database.prepare(`SELECT record_key, revision, body FROM actql_records
      WHERE namespace = 'result_read_grant_usage'`).all();
    const attempts = database.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'delivery_attempt'`).all();
    assert.equal(charges.length, 1);
    assert.equal(attempts.length, 1);
    const {record_key: grant, revision, body} = charges[0];
    const attempt = Buffer.from(attempts[0].body).toString('utf8');
    assert.match(attempt, /^sha256:[a-f0-9]{64}$/u);
    assert.equal(revision, 0);
    const wire = Buffer.from(body).toString('utf8');
    assert.deepEqual(JSON.parse(wire), {version: 'actql-result-read-grant-usage/0.1',
      delivery_attempt_cids: [attempt], grant_cid: grant, max_uses: 1, use_count: 1});
    return {grant, revision, wire, attempt};
  } finally { database.close(); }
}

test('ordinary Local cold delivery lookup only admits the selected attempt', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-delivery-selected-attempt-'));
  let client;
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });

  client = await open({stateDir});
  const run = await client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const result = run.result('answer');
  const selected = result.rows();
  assert.deepEqual(await Array.fromAsync(selected), [{x: 9}]);
  const original = await result.deliveryAttempt(selected.attemptId);
  assert.equal(original.kind, 'found');
  assert.equal(original.record.state, 'succeeded');
  assert.notEqual(original.hostReleaseReceipt, null);

  const sibling = result.rows();
  assert.deepEqual(await Array.fromAsync(sibling), [{x: 9}]);
  assert.notEqual(sibling.attemptId, selected.attemptId);
  const siblingOriginal = await result.deliveryAttempt(sibling.attemptId);
  assert.equal(siblingOriginal.kind, 'found');
  await client.close();

  const database = new DatabaseSync(storePath(stateDir));
  try {
    const heads = database.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'delivery_record_head'").all();
    assert.equal(heads.length, 2);
    const siblingHead = heads.find(({body}) =>
      JSON.parse(Buffer.from(body).toString('utf8')).delivery_attempt_cid ===
      siblingOriginal.record.delivery_attempt_cid);
    assert.ok(siblingHead);
    const changed = database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'delivery_record_head' AND record_key = ?")
      .run(Buffer.alloc(siblingHead.body.length, 0x78), siblingHead.record_key);
    assert.equal(changed.changes, 1);
  } finally { database.close(); }

  client = await open({stateDir});
  const retained = await client.attach(run.ref);
  const reopened = retained.result('answer');
  assert.deepEqual(await reopened.deliveryAttempt(selected.attemptId), original);
  await assert.rejects(reopened.deliveryAttempt(sibling.attemptId), {code: 'ClientHostFailure'});
  assert.deepEqual(await reopened.deliveryAttempt(selected.attemptId), original);
  assertSourceRuntimeReceiptCurrent(coherence);
});

for (const failure of ['before', 'after', 'stage', 'journal-return']) {
  const refused = failure === 'stage';
  const journalReturn = failure === 'journal-return';
  const applied = failure === 'after';
  const name = refused ? 'ordinary Local rolls back the original START if the record head is refused'
    : journalReturn ? 'ordinary Local refuses START when the admission read COMMIT reply is lost'
    : `ordinary Local preserves the original START when a COMMIT reply is lost ${failure} execution`;
  test(name, async t => {
    const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-delivery-start-reply-'));
    const prepare = DatabaseSync.prototype.prepare;
    const execute = DatabaseSync.prototype.exec;
    const runStatement = StatementSync.prototype.run;
    const inserts = new WeakMap();
    const points = new WeakMap();
    const starts = new WeakSet();
    const admission = new WeakSet();
    const stagedFiles = [];
    const directorySyncs = [];
    let client, reading = false, startWrites = 0, faults = 0;
    t.after(async () => {
      try { await client?.close(); }
      finally { await rm(stateDir, {recursive: true, force: true}); }
    });
    if (applied) {
      const openFile = fs.open;
      const publication = join(stateDir, 'publication');
      const staging = join(publication, 'staging') + sep;
      const openMock = t.mock.method(fs, 'open', async function (path, ...options) {
        const handle = await Reflect.apply(openFile, this, [path, ...options]);
        if (reading && typeof path === 'string' && path.startsWith(publication + sep)) {
          if (path.startsWith(staging)) stagedFiles.push(path);
          const sync = handle.sync;
          handle.sync = async function () {
            if ((await handle.stat()).isDirectory()) directorySyncs.push(path);
            return Reflect.apply(sync, this, []);
          };
        }
        return handle;
      });
      syncBuiltinESMExports();
      t.after(() => { openMock.mock.restore(); syncBuiltinESMExports(); });
    }
    t.mock.method(DatabaseSync.prototype, 'prepare', function (sql) {
      const statement = Reflect.apply(prepare, this, [sql]);
      if (sql === localSqliteFormat.insertRecordIfAbsent) inserts.set(statement, this);
      if (journalReturn && sql === localSqliteFormat.copyExactRecord) points.set(statement, this);
      return statement;
    });
    if (journalReturn) {
      const get = StatementSync.prototype.get;
      t.mock.method(StatementSync.prototype, 'get', function (...args) {
        const database = points.get(this);
        if (reading && database !== undefined && (args[0]?.['?1'] ?? args[0]) === 'committed_result') admission.add(database);
        return Reflect.apply(get, this, args);
      });
    }
    t.mock.method(StatementSync.prototype, 'run', function (...args) {
      const namespace = args[0]?.['?1'] ?? args[0];
      const database = inserts.get(this);
      if (refused && namespace === 'delivery_record_head' && starts.has(database)) {
        faults++;
        return {changes: 0, lastInsertRowid: 0};
      }
      const result = Reflect.apply(runStatement, this, args);
      if (database !== undefined && namespace === 'delivery_attempt' && Number(result.changes) === 1) {
        startWrites++;
        starts.add(database);
      }
      return result;
    });
    t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
      if (journalReturn && sql === 'COMMIT' && admission.delete(this) && faults === 0) {
        Reflect.apply(execute, this, [sql]);
        faults++;
        throw new Error('test lost the original admission read COMMIT reply');
      }
      if (journalReturn || sql !== 'COMMIT' || !starts.delete(this) || refused || faults !== 0) {
        return Reflect.apply(execute, this, [sql]);
      }
      if (applied) Reflect.apply(execute, this, [sql]);
      faults++;
      throw new Error('test lost the original delivery START COMMIT reply');
    });

    client = await open({stateDir});
    const run = await client.start(program(9));
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    const result = run.result('answer');
    const reader = result.rows();
    const rows = [];
    reading = true;
    await assert.rejects(async () => {
      for await (const row of reader) rows.push(row);
    }, {attemptId: reader.attemptId, rowsYielded: 0,
      ...(journalReturn ? {code: 'ClientHostFailure'} : {})});
    reading = false;
    assert.deepEqual(rows, []);
    if (applied) {
      assert.deepEqual(stagedFiles, [], 'START uses the SQLite row without another file writer');
      assert.deepEqual(directorySyncs, [], 'START never waits for a shadow publication directory sync');
    }
    assert.equal(reader.state(), 'open_unknown');
    assert.equal(reader.rowsYielded(), 0);
    await assert.rejects(Array.fromAsync(reader), {code: 'ReadAttemptAlreadyStarted'});
    assert.deepEqual({startWrites, faults}, {startWrites: journalReturn ? 0 : 1, faults: 1});

    const publication = new DatabaseSync(storePath(stateDir), {readOnly: true});
    try {
      const names = publication.prepare(`SELECT namespace, revision FROM actql_records
        WHERE namespace IN ('client_local_read_evidence', 'delivery_attempt', 'delivery_record_head',
          'result_read_grant_usage') ORDER BY namespace`).all();
      assert.deepEqual(names.map(row => [row.namespace, row.revision]), applied ? [
        ['client_local_read_evidence', 0],
        ['delivery_attempt', 0],
        ['delivery_record_head', 0],
        ['result_read_grant_usage', 0],
      ] : []);
      const evidence = publication.prepare("SELECT count(*) AS count FROM actql_capacity WHERE namespace = 'client_local_read_evidence'").get();
      assert.equal(evidence.count, applied ? 1 : 0);
    } finally {
      publication.close();
    }
    if (journalReturn) {
      assert.deepEqual(await result.deliveryAttempt(reader.attemptId), {kind: 'not_found'});
      const next = result.rows();
      assert.notEqual(next.attemptId, reader.attemptId);
      assert.deepEqual(await Array.fromAsync(next), [{x: 9}]);
      assert.equal(next.state(), 'complete');
      assert.deepEqual({startWrites, faults}, {startWrites: 1, faults: 1});
    }
    const originalCharge = applied ? observeDeliveryStartUsage(stateDir) : undefined;
    await client.close();
    client = await open({stateDir});
    const retained = await client.attach(run.ref);
    const observed = await retained.result('answer').deliveryAttempt(reader.attemptId);
    if (applied) {
      assert.equal(observed.kind, 'found');
      assert.equal(observed.attempt.attempt_id, reader.attemptId);
      assert.equal(observed.record.state, 'streaming');
      assert.equal(observed.record.sequence, 0);
      assert.equal(observed.record.confirmed_byte_count, 0);
      assert.equal(observed.hostReleaseReceipt, null);
      assert.equal(observed.attempt.result_read_grant_cid, originalCharge.grant);
      assert.deepEqual(await retained.result('answer').deliveryAttempt(reader.attemptId), observed);
      assert.deepEqual(observeDeliveryStartUsage(stateDir), originalCharge,
        'cold lookup preserves the original spent grant without issuing a second claim');
      assert.deepEqual({startWrites, faults}, {startWrites: 1, faults: 1});
    } else {
      assert.deepEqual(observed, {kind: 'not_found'});
    }
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

test('ordinary Local retries a refused failure record without writing the sink again', {timeout: 30000}, async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-delivery-failure-lock-'));
  const publicationPath = storePath(stateDir);
  const exec = DatabaseSync.prototype.exec;
  let client, blocker, refused = 0, sinkWrites = 0;
  t.after(async () => {
    try {
      blocker?.close();
      await client?.close();
    } finally {
      await rm(stateDir, {recursive: true, force: true});
    }
  });
  t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
    try { return Reflect.apply(exec, this, [sql]); }
    catch (error) {
      if (sql === 'BEGIN IMMEDIATE' && this !== blocker && this.location() === publicationPath && blocker?.isTransaction) {
        assert.equal(error.errcode & 255, 5);
        const head = blocker.prepare("SELECT body FROM actql_records WHERE namespace = 'delivery_record_head'").get();
        assert.equal(JSON.parse(Buffer.from(head.body).toString('utf8')).state, 'streaming');
        Reflect.apply(exec, blocker, ['ROLLBACK']);
        refused++;
      }
      throw error;
    }
  });
  client = await open({stateDir});
  const run = await client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const result = run.result('answer');
  const reader = result.rows();
  blocker = new DatabaseSync(publicationPath);
  const write = WritableStreamDefaultWriter.prototype.write;
  t.mock.method(WritableStreamDefaultWriter.prototype, 'write', async function (bytes) {
    sinkWrites++;
    assert.equal(Buffer.from(bytes).toString(), '{"x":9}\n');
    await Reflect.apply(write, this, [bytes.subarray(0, 3)]);
    blocker.exec('BEGIN IMMEDIATE');
    throw Object.assign(new Error('test sink stopped after three bytes'), {
      deliveryProgress: {confirmedBytes: 3, exposure: 'exact'},
    });
  });

  await assert.rejects(Array.fromAsync(reader), {attemptId: reader.attemptId, rowsYielded: 0});
  assert.deepEqual({refused, sinkWrites}, {refused: 1, sinkWrites: 1});
  blocker.close();
  blocker = undefined;
  await client.close();
  client = await open({stateDir});
  const retained = await client.attach(run.ref);
  const failed = await retained.result('answer').deliveryAttempt(reader.attemptId);
  assert.equal(failed.attempt.attempt_id, reader.attemptId);
  assert.equal(failed.record.state, 'failed');
  assert.equal(failed.record.sequence, 1);
  assert.equal(failed.record.confirmed_byte_count, 3);
  assert.equal(failed.hostReleaseReceipt, null);
  assert.deepEqual({refused, sinkWrites}, {refused: 1, sinkWrites: 1});
  assertSourceRuntimeReceiptCurrent(coherence);
});

for (const loss of ['before-publication', 'after-publication']) {
  test(`ordinary Local confirms the original terminal attempt after ${loss} COMMIT reply loss`, async t => {
    const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-delivery-terminal-reply-'));
    const prepare = DatabaseSync.prototype.prepare;
    const exec = DatabaseSync.prototype.exec;
    const runStatement = StatementSync.prototype.run;
    const replacements = new WeakMap();
    const combinedPath = storePath(stateDir);
    const scopes = [];
    let client, terminalDatabase, terminalWrites = 0, lost = 0, storeCommits = 0;
    let reading = false;
    t.after(async () => {
      try { await client?.close(); }
      finally { await rm(stateDir, {recursive: true, force: true}); }
    });
    t.mock.method(DatabaseSync.prototype, 'prepare', function (sql) {
      const statement = Reflect.apply(prepare, this, [sql]);
      if (sql === localSqliteFormat.replaceRecord) replacements.set(statement, this);
      return statement;
    });
    t.mock.method(StatementSync.prototype, 'run', function (...args) {
      const result = Reflect.apply(runStatement, this, args);
      const database = replacements.get(this);
      if (database !== undefined && (args[0]?.['?1'] ?? args[0]) === 'delivery_record_head' &&
          Number(result.changes) === 1) {
        terminalWrites++;
        terminalDatabase = database;
      }
      return result;
    });
    t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
      if (reading && this.location() === combinedPath) {
        if (sql === 'BEGIN' || sql === 'BEGIN IMMEDIATE') scopes.push(sql);
        if (sql === 'COMMIT') storeCommits++;
      }
      if (sql === 'COMMIT' && this === terminalDatabase && lost === 0) {
        if (loss !== 'before-publication') Reflect.apply(exec, this, [sql]);
        lost++;
        throw new Error(`test lost the ${loss} terminal COMMIT reply`);
      }
      return Reflect.apply(exec, this, [sql]);
    });

    client = await open({stateDir});
    const run = await client.start(program(9));
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    const result = run.result('answer');
    const reader = result.rows();
    const rows = [];
    const read = async () => { for await (const row of reader) rows.push(row); };
    reading = true;
    await read();
    assert.equal(reader.state(), 'complete');
    reading = false;
    assert.deepEqual(rows, [{x: 9}]);
    const retried = loss === 'before-publication';
    assert.deepEqual({terminalWrites, lost, storeCommits}, {
      terminalWrites: retried ? 2 : 1, lost: 1, storeCommits: retried ? 5 : 4,
    });
    assert.deepEqual(scopes, ['BEGIN', 'BEGIN IMMEDIATE', 'BEGIN IMMEDIATE', 'BEGIN',
      ...(retried ? ['BEGIN IMMEDIATE'] : [])]);
    const observed = await result.deliveryAttempt(reader.attemptId);
    assert.equal(observed.kind, 'found');
    assert.equal(observed.attempt.attempt_id, reader.attemptId);
    assert.equal(observed.record.state, 'succeeded');
    assert.equal(observed.record.sequence, 1);
    assert.equal(observed.record.confirmed_byte_count, 8);
    assert.equal(observed.hostReleaseReceipt.delivered_sha256,
      createHash('sha256').update('{"x":9}\n').digest('hex'));
    assert.equal((await result.describe()).resultName, 'answer');
    await client.close();
    client = await open({stateDir});
    const restarted = (await client.attach(run.ref)).result('answer');
    assert.equal((await restarted.describe()).resultName, 'answer');
    assert.deepEqual(await restarted.deliveryAttempt(reader.attemptId), observed);
    assert.equal(terminalWrites, retried ? 2 : 1);
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

test('ordinary Local refuses changed terminal bytes after a lost COMMIT reply', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-delivery-changed-terminal-'));
  const path = storePath(stateDir);
  let client, changed, terminalKey, injected = 0, terminalWrites = 0;
  let reading = false;
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });
  function terminal(database) {
    return database.prepare(`SELECT record_key, revision, CAST(body AS TEXT) AS wire FROM actql_records
      WHERE namespace = 'delivery_record_head' AND revision = 1`).get();
  }
  function retainedTerminal() {
    const database = new DatabaseSync(path, {readOnly: true});
    try {return {...terminal(database)};}
    finally {database.close();}
  }
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
    if (!reading || sql !== 'COMMIT' || this.location() !== path) return Reflect.apply(exec, this, [sql]);
    const head = terminal(this);
    if (head === undefined || head.wire === changed) return Reflect.apply(exec, this, [sql]);
    terminalWrites++;
    const result = Reflect.apply(exec, this, [sql]);
    if (injected !== 0) return result;
    const record = JSON.parse(head.wire);
    assert.equal(record.state, 'succeeded');
    assert.equal(record.confirmed_byte_count, 8);
    changed = JSON.stringify({...record, confirmed_byte_count: 9});
    terminalKey = head.record_key;
    assert.equal(Buffer.byteLength(changed), Buffer.byteLength(head.wire));
    assert.equal(this.prepare(`UPDATE actql_records SET body = ?
      WHERE namespace = 'delivery_record_head' AND record_key = ? AND revision = ? AND body = ?`)
      .run(Buffer.from(changed), terminalKey, head.revision, Buffer.from(head.wire)).changes, 1);
    injected++;
    throw new Error('test lost the terminal COMMIT reply after the stored body changed');
  });

  client = await open({stateDir});
  const run = await client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const reader = run.result('answer').rows();
  const rows = [];
  reading = true;
  await assert.rejects(async () => {for await (const row of reader) rows.push(row);},
    {attemptId: reader.attemptId, rowsYielded: 1});
  reading = false;
  assert.deepEqual(rows, [{x: 9}]);
  assert.equal(reader.state(), 'prefix');
  assert.deepEqual({injected, terminalWrites}, {injected: 1, terminalWrites: 1});
  assert.deepEqual(retainedTerminal(), {record_key: terminalKey, revision: 1, wire: changed});
  await client.close();
  client = await open({stateDir});
  const cold = (await client.attach(run.ref)).result('answer');
  await assert.rejects(cold.deliveryAttempt(reader.attemptId), {code: 'ClientHostFailure'});
  assert.deepEqual(retainedTerminal(), {record_key: terminalKey, revision: 1, wire: changed});
  assertSourceRuntimeReceiptCurrent(coherence);
});

function publicationClockRows(stateDir) {
  const database = new DatabaseSync(storePath(stateDir), {readOnly: true});
  try {
    return database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock'").all();
  } finally { database.close(); }
}

test('ordinary Local advances the same Result clock in order and refuses regressions', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-order-'));
  let client;
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });
  client = await open({stateDir});
  const run = await client.start(program(9));
  const completed = await run.wait({signal: AbortSignal.timeout(15000)});
  assert.equal(completed.status, 'succeeded');
  const start = Date.now();
  t.mock.timers.enable({apis: ['Date'], now: start});
  const result = run.result('answer');
  let originalKey;
  for (const {at, revision, available, requests = 1} of [
    {at: 0, revision: 0, available: true},
    {at: 20, revision: 1, available: true, requests: 2},
    {at: 10, revision: 1, available: false},
    {at: 20, revision: 1, available: true},
    {at: 30, revision: 2, available: true},
  ]) {
    t.mock.timers.setTime(start + at);
    if (available) {
      const descriptions = await Promise.all(Array.from({length: requests}, () => result.describe()));
      assert.deepEqual(descriptions.map(description => description.resultName), Array(requests).fill('answer'));
    } else {
      await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
    }
    const clocks = publicationClockRows(stateDir);
    assert.equal(clocks.length, 1);
    const [clock] = clocks;
    originalKey ??= clock.record_key;
    assert.equal(clock.record_key, originalKey);
    assert.equal(clock.revision, revision);
    assert.equal(Buffer.from(clock.body).toString('utf8'),
      new Date(start + (available ? at : 20)).toISOString());
  }
  await client.close();
  client = await open({stateDir});
  const retained = await client.attach(run.ref);
  assert.equal((await retained.status()).run_id, completed.run_id);
  t.mock.timers.setTime(start + 20);
  await assert.rejects(retained.result('answer').describe(), {code: 'ClientHostFailure'});
  assert.deepEqual(publicationClockRows(stateDir).map(row =>
    [row.record_key, row.revision, Buffer.from(row.body).toString('utf8')]),
  [[originalKey, 2, new Date(start + 30).toISOString()]]);
  t.mock.timers.setTime(start + 30);
  assert.equal((await retained.result('answer').describe()).resultName, 'answer');
  assert.deepEqual(publicationClockRows(stateDir).map(row =>
    [row.record_key, row.revision, Buffer.from(row.body).toString('utf8')]),
  [[originalKey, 2, new Date(start + 30).toISOString()]]);
  t.mock.timers.setTime(start + 31);
  assert.equal((await retained.result('answer').describe()).resultName, 'answer');
  assert.deepEqual(publicationClockRows(stateDir).map(row =>
    [row.record_key, row.revision, Buffer.from(row.body).toString('utf8')]),
  [[originalKey, 3, new Date(start + 31).toISOString()]]);
  assertSourceRuntimeReceiptCurrent(coherence);
});

for (const [condition, refusedBody] of [
  ['future floor', Buffer.from('2099-01-01T00:00:00.000Z')],
  ['damaged record', Buffer.of(0xff)],
  ['malformed timestamp', Buffer.from('not-a-timestamp')],
  ['record over its read limit', Buffer.alloc(65, 0x20)],
]) {
  test(`ordinary Local keeps an unreadable Result clock (${condition}) without opening a delivery`, async t => {
    const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-floor-'));
    let client;
    t.after(async () => {
      try { await client?.close(); }
      finally { await rm(stateDir, {recursive: true, force: true}); }
    });

    client = await open({stateDir});
    const run = await client.start(program(9));
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    assert.equal((await run.result('answer').describe()).resultName, 'answer');
    assert.equal((await run.status()).result_availability.answer.state, 'available');
    await client.close();

    const database = new DatabaseSync(storePath(stateDir));
    let clock;
    try {
      const clocks = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock'").all();
      assert.equal(clocks.length, 1);
      clock = clocks[0];
      assert.equal(clock.revision, 0);
      assert.match(Buffer.from(clock.body).toString('utf8'), /^\d{4}-\d{2}-\d{2}T/u);
      assert.equal(database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'trusted_clock' AND record_key = ?")
        .run(refusedBody, clock.record_key).changes, 1);
    } finally { database.close(); }

    client = await open({stateDir});
    const reopened = await client.attach(run.ref);
    const state = await reopened.status();
    assert.equal(state.status, 'succeeded');
    assert.equal(state.result_availability.answer.state, 'unknown');
    assert.equal(state.result_availability.answer.reason, 'clock_uncertain');
    const {observed_at: firstObservation, ...availability} = state.result_availability.answer;
    const {observed_at: secondObservation, ...repeated} = (await reopened.status()).result_availability.answer;
    assert.deepEqual(repeated, availability);
    assert.ok(Date.parse(secondObservation) >= Date.parse(firstObservation));
    if (condition === 'future floor') {
      assert.ok(Date.parse(secondObservation) < Date.parse(refusedBody.toString('utf8')));
    }
    await assert.rejects(reopened.result('answer').describe(), {code: 'ClientHostFailure'});
    await client.close();

    const persisted = new DatabaseSync(storePath(stateDir), {readOnly: true});
    try {
      const stored = persisted.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'trusted_clock' AND record_key = ?")
        .get(clock.record_key);
      assert.equal(stored.revision, clock.revision);
      assert.deepEqual(Buffer.from(stored.body), refusedBody);
      const attempts = persisted.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'delivery_attempt'").get();
      assert.equal(attempts.count, 0);
    } finally { persisted.close(); }
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

for (const entrance of ['Local', 'HTTPS']) {
for (const missing of [true, false]) {
  test(`ordinary ${entrance} refuses a second Result description with a ${missing ? 'missing' : 'rolled-back'} confirmed clock`, async t => {
    const scratch = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-lost-'));
    const stateDir = join(scratch, 'host');
    const trust = getCACertificates('default');
    let session, database, certificates;
    t.after(async () => {
      database?.close();
      try { await session?.close(); }
      finally {
        setDefaultCACertificates(trust);
        await rm(scratch, {recursive: true, force: true});
      }
    });
    if (entrance === 'HTTPS') {
      const tls = join(scratch, 'tls');
      await mkdir(tls);
      certificates = await fixtureCertificates(tls);
      setDefaultCACertificates([...trust, certificates.ca.toString('utf8')]);
    }

    session = await openPublicationFaultHost(stateDir, certificates);
    const run = await session.client.start(program(9));
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    database = new DatabaseSync(storePath(stateDir));
    const clocks = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock'");
    const usage = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'manifest_read_grant_use' ORDER BY record_key");
    assert.deepEqual(clocks.all(), []);
    const start = Date.now();
    t.mock.timers.enable({apis: ['Date'], now: start + 2});
    const result = run.result('answer');
    assert.equal((await result.describe()).resultName, 'answer');
    const [original] = clocks.all();
    assert.equal(original.revision, 0);
    assert.equal(Buffer.from(original.body).toString(), new Date(start + 2).toISOString());
    const originalUsage = usage.all();
    assert.equal(originalUsage.length, 1);

    const changed = missing
      ? database.prepare("DELETE FROM actql_records WHERE namespace = 'trusted_clock' AND record_key = ?")
        .run(original.record_key)
      : database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'trusted_clock' AND record_key = ?")
        .run(Buffer.from(new Date(start).toISOString()), original.record_key);
    assert.equal(changed.changes, 1);
    const changedClocks = clocks.all();
    assert.equal(changedClocks.length, missing ? 0 : 1);
    t.mock.timers.setTime(start + 3);
    await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
    const status = await run.status();
    assert.equal(status.status, 'succeeded');
    assert.equal(status.result_availability.answer.state, 'unknown');
    assert.equal(status.result_availability.answer.reason, 'clock_uncertain');
    assert.deepEqual(clocks.all(), changedClocks);
    assert.deepEqual(usage.all(), originalUsage);

    await session.close();
    session = await openPublicationFaultHost(stateDir, certificates);
    const retained = await session.client.attach(run.ref);
    assert.equal((await retained.result('answer').describe()).resultName, 'answer');
    const [recovered, extra] = clocks.all();
    assert.equal(extra, undefined);
    assert.equal(recovered.record_key, original.record_key);
    assert.equal(recovered.revision, missing ? 0 : original.revision + 1);
    assert.equal(Buffer.from(recovered.body).toString(), new Date(start + 3).toISOString());
    assert.equal(usage.all().length, 2);
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}
}

function loseOriginalRecordCommit(t, stateDir, namespace, applied, armed = () => true) {
  const {prepare, exec} = DatabaseSync.prototype;
  const runStatement = StatementSync.prototype.run;
  const inserts = new WeakMap();
  const staged = new WeakSet();
  let writes = 0, faults = 0;
  t.mock.method(DatabaseSync.prototype, 'prepare', function (sql) {
    const statement = Reflect.apply(prepare, this, [sql]);
    if (this.location() === storePath(stateDir) &&
        (sql === localSqliteFormat.insertRecord || sql === localSqliteFormat.insertRecordIfAbsent ||
          sql === localSqliteFormat.replaceRecord)) {
      inserts.set(statement, this);
    }
    return statement;
  });
  t.mock.method(StatementSync.prototype, 'run', function (...args) {
    const result = Reflect.apply(runStatement, this, args);
    const database = inserts.get(this);
    if (armed() && database !== undefined && (args[0]?.['?1'] ?? args[0]) === namespace &&
        Number(result.changes) === 1) {
      writes++;
      staged.add(database);
    }
    return result;
  });
  t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
    if (sql !== 'COMMIT' || !staged.delete(this) || faults !== 0) return Reflect.apply(exec, this, [sql]);
    if (applied) Reflect.apply(exec, this, [sql]);
    faults++;
    throw new Error(`test lost the original ${namespace} COMMIT reply`);
  });
  return () => ({writes, faults});
}

for (const applied of [false, true]) {
  test(`ordinary Local refuses a Result description when its clock COMMIT reply is lost ${applied ? 'after' : 'before'} execution`, async t => {
    const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-reply-'));
    let client, armed = false;
    const observe = loseOriginalRecordCommit(t, stateDir, 'trusted_clock', applied, () => armed);
    t.after(async () => {
      try { await client?.close(); }
      finally { await rm(stateDir, {recursive: true, force: true}); }
    });

    client = await open({stateDir});
    const run = await client.start(program(9));
    const completed = await run.wait({signal: AbortSignal.timeout(15000)});
    assert.equal(completed.status, 'succeeded');
    const start = Date.now();
    t.mock.timers.enable({apis: ['Date'], now: start});
    assert.equal((await run.result('answer').describe()).resultName, 'answer');
    const original = publicationClockRows(stateDir);
    assert.equal(original.length, 1);
    armed = true;
    t.mock.timers.setTime(start + 20);
    await assert.rejects(run.result('answer').describe(), {code: 'ClientHostFailure'});
    armed = false;
    assert.deepEqual(observe(), {writes: 1, faults: 1});
    await client.close();

    const publication = new DatabaseSync(storePath(stateDir), {readOnly: true});
    try {
      const clocks = publication.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock'").all();
      assert.equal(clocks.length, 1);
      assert.equal(clocks[0].record_key, original[0].record_key);
      assert.equal(clocks[0].revision, original[0].revision + (applied ? 1 : 0));
      assert.equal(Buffer.from(clocks[0].body).toString('utf8'), new Date(start + (applied ? 20 : 0)).toISOString());
      assert.equal(publication.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'manifest_read_grant_use'").get().count, 1);
      assert.equal(publication.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'delivery_attempt'").get().count, 0);
    } finally { publication.close(); }

    client = await open({stateDir});
    const retained = await client.attach(run.ref);
    assert.equal((await retained.status()).run_id, completed.run_id);
    t.mock.timers.setTime(start + 30);
    assert.equal((await retained.result('answer').describe()).resultName, 'answer');
    const recovered = new DatabaseSync(storePath(stateDir), {readOnly: true});
    try {
      const clocks = recovered.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock'").all();
      assert.equal(clocks.length, 1);
      const manifestUses = recovered.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'manifest_read_grant_use'").get();
      assert.equal(manifestUses.count, 2);
      assert.equal(clocks[0].record_key, original[0].record_key);
      assert.equal(clocks[0].revision, original[0].revision + (applied ? 2 : 1));
      assert.equal(Buffer.from(clocks[0].body).toString('utf8'), new Date(start + 30).toISOString());
    } finally { recovered.close(); }
    assert.equal(observe().faults, 1);
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

test('ordinary Local keeps an uncertain clock commit fenced until the owner reopens', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-unconfirmed-'));
  let client, armed = false;
  const observe = loseOriginalRecordCommit(t, stateDir, 'trusted_clock', false, () => armed);
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });

  function usage() {
    const database = new DatabaseSync(storePath(stateDir), {readOnly: true});
    try {
      return database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        WHERE namespace IN ('delivery_attempt', 'manifest_read_grant_use')
        ORDER BY namespace, record_key`).all();
    } finally { database.close(); }
  }

  client = await open({stateDir});
  const run = await client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const start = Date.now();
  t.mock.timers.enable({apis: ['Date'], now: start});
  const result = run.result('answer');
  assert.equal((await result.describe()).resultName, 'answer');
  const [original] = publicationClockRows(stateDir);
  const originalUses = usage();
  assert.deepEqual(originalUses.map(row => row.namespace), ['manifest_read_grant_use']);

  armed = true;
  for (const at of [20, 30]) {
    t.mock.timers.setTime(start + at);
    await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
    assert.deepEqual(observe(), {writes: 1, faults: 1});
    assert.deepEqual(publicationClockRows(stateDir), [original]);
    assert.deepEqual(usage(), originalUses);
  }

  await client.close();
  client = await open({stateDir});
  const retained = await client.attach(run.ref);
  t.mock.timers.setTime(start + 10);
  assert.equal((await retained.result('answer').describe()).resultName, 'answer');
  const [confirmed, extra] = publicationClockRows(stateDir);
  assert.equal(extra, undefined);
  assert.equal(confirmed.record_key, original.record_key);
  assert.equal(confirmed.revision, original.revision + 1);
  assert.equal(Buffer.from(confirmed.body).toString(), new Date(start + 10).toISOString());
  assert.deepEqual(observe(), {writes: 2, faults: 1});
  assert.deepEqual(usage().map(row => row.namespace), ['manifest_read_grant_use', 'manifest_read_grant_use']);
  assertSourceRuntimeReceiptCurrent(coherence);
});

for (const applied of [false, true]) {
  test(`ordinary Local observes manifest use when its COMMIT reply is lost ${applied ? 'after' : 'before'} execution`, async t => {
    const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-manifest-use-reply-'));
    const observe = loseOriginalRecordCommit(t, stateDir, 'manifest_read_grant_use', applied);
    let client;
    t.after(async () => {
      try { await client?.close(); }
      finally { await rm(stateDir, {recursive: true, force: true}); }
    });

    client = await open({stateDir});
    const run = await client.start(program(9));
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    const description = run.result('answer').describe();
    if (applied) assert.equal((await description).resultName, 'answer');
    else await assert.rejects(description, {code: 'ClientHostFailure'});
    assert.deepEqual(observe(), {writes: 1, faults: 1});

    let observed;
    const publication = new DatabaseSync(storePath(stateDir), {readOnly: true});
    try {
      const uses = publication.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'manifest_read_grant_use'").all();
      assert.equal(uses.length, applied ? 1 : 0);
      observed = uses;
      if (applied) {
        const {record_key, revision, body} = uses[0];
        const wire = Buffer.from(body).toString('utf8');
        const {manifestReadGrantCid, attemptId} = JSON.parse(wire);
        assert.equal(wire, JSON.stringify({manifestReadGrantCid, attemptId}));
        assert.equal(record_key, `${manifestReadGrantCid}/${createHash('sha256').update(attemptId).digest('hex')}`);
        assert.equal(revision, 0);
        const grant = publication.prepare("SELECT revision FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?")
          .get(manifestReadGrantCid);
        assert.equal(grant?.revision, 0);
      }
    } finally { publication.close(); }
    await client.close();
    client = undefined;
    client = await open({stateDir});
    const retained = await client.attach(run.ref);
    assert.equal((await retained.status()).status, 'succeeded');
    const reopened = new DatabaseSync(storePath(stateDir), {readOnly: true});
    try {
      const uses = reopened.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'manifest_read_grant_use'").all();
      assert.deepEqual(uses, observed, 'Cold open must neither duplicate nor undo the original use');
    } finally { reopened.close(); }
    assertSourceRuntimeReceiptCurrent(coherence);
  });
}

const program = n => ({version:'actql/0.1',id:'prepared-journal-failure',stages:[{id:'main',inputs:{},steps:[{as:'v',values:{schema:{x:{type:'number',nullable:false}},rows:[{x:n}]}}],results:{rows:{from:'v',fields:['x']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}});

// The ordinary submission owner prepares the Run before inserting its
// Journal row and reserving physical START. Fail that insert on the
// disposable Journal to exercise the original cleanup path.
test('funded adopted but undispatched preparations retire after journal write failure', {timeout:30000}, async()=>{
 const stateDir=await mkdtemp(join(tmpdir(),'actql-prepared-journal-failure-'));
 let db=await open({stateDir}), storage, successful=false;
 try {
  storage=new DatabaseSync(storePath(stateDir));
  storage.exec(`CREATE TRIGGER test_prepared_journal_failure BEFORE INSERT ON actql_records
    WHEN NEW.namespace = 'client_runs' BEGIN SELECT RAISE(ABORT, 'test_after_prepared_adoption'); END`);
  const outcomes=await Promise.allSettled([db.start(program(1)),db.start(program(2))]);
  assert.deepEqual(outcomes.map(result=>result.status),['rejected','rejected']);
  const callerSnapshots=outcomes.map(result=>getSubmissionInput(result.reason));
  assert.deepEqual(callerSnapshots.map(value=>value.input.stages[0].steps[0].values.rows[0].x),[1,2]);
  assert.ok(callerSnapshots.every(Object.isFrozen));
  assert.equal(storage.prepare("SELECT COUNT(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get().n,0);
  storage.exec('DROP TRIGGER test_prepared_journal_failure');storage.close();storage=undefined;
  // Handler finally is complete but dispatch never began. Only the fixed
  // registry close path may return these original manager/handler holders.
  await db.close();db=undefined;
  const publication=new DatabaseSync(storePath(stateDir),{readOnly:true});
  try {
   assert.equal(publication.prepare("SELECT COUNT(*) AS n FROM actql_records WHERE namespace = 'public_index'").get().n,0);
  } finally { publication.close(); }
  for(let i=0;i<outcomes.length;i++) assert.equal(getSubmissionInput(outcomes[i].reason),callerSnapshots[i]);
  db=await open({stateDir});
  const run=await db.start(program(9));
  assert.equal((await run.wait({signal:AbortSignal.timeout(10000)})).status,'succeeded');
  assert.deepEqual(await run.result('answer').all(),[{x:9}]);
  await db.close();db=undefined;successful=true;
 } finally {
  storage?.close();
  if(!successful) console.error('preserved preparation journal failure state',stateDir);
  if(db!==undefined) await db.close().catch(error=>console.error('original cleanup remains pending',error));
  assertSourceRuntimeReceiptCurrent(coherence);
  if(successful) await rm(stateDir,{recursive:true,force:true});
 }
});

test('ordinary Local cold opening defers all clock reads to the selected Result', async t => {
  const scratch = await mkdtemp(join(await realpath(tmpdir()), 'actql-clock-selection-'));
  const stateDir = join(scratch, 'host');
  let session, database, passed = false;
  t.after(async () => {
    database?.close();
    try { await session?.close(); }
    finally {
      if (passed) await rm(scratch, {recursive: true, force: true});
      else t.diagnostic(`retained root: ${scratch}`);
    }
  });

  session = await openPublicationFaultHost(stateDir);
  const run = await session.client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  assert.equal((await run.result('answer').describe()).resultName, 'answer');
  await session.close();
  session = undefined;

  const path = storePath(stateDir);
  database = new DatabaseSync(path);
  const clocks = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock' ORDER BY record_key");
  const insert = database.prepare("INSERT INTO actql_records (namespace, record_key, revision, body) VALUES ('trusted_clock', ?, 0, ?)");
  const [selected, unexpected] = clocks.all();
  assert.ok(selected);
  assert.equal(unexpected, undefined);
  const unrelatedKeys = Array.from({length: 8}, (_, index) =>
    'sha256:' + createHash('sha256').update('unrelated-clock-' + index).digest('hex'));
  for (const key of unrelatedKeys) assert.equal(insert.run(key, Buffer.from('invalid clock')).changes, 1);
  const originals = clocks.all();
  assert.equal(originals.length, 9);
  const grantUses = database.prepare(`SELECT record_key, revision, body FROM actql_records
    WHERE namespace = 'manifest_read_grant_use' ORDER BY record_key`);
  const originalUses = grantUses.all();
  assert.equal(originalUses.length, 1);
  const deliveryAttempts = database.prepare(`SELECT count(*) AS count FROM actql_records
    WHERE namespace = 'delivery_attempt'`);

  const reads = [];
  let refuseSelectedRead = false;
  const prepare = DatabaseSync.prototype.prepare;
  t.mock.method(DatabaseSync.prototype, 'prepare', function (sql) {
    const statement = Reflect.apply(prepare, this, [sql]);
    if (this.location() === path && /^SELECT\b/iu.test(sql) && /\bactql_records\b/u.test(sql)) {
      for (const method of ['get', 'all', 'iterate']) {
        statement[method] = new Proxy(statement[method], {
          apply(read, receiver, parameters) {
            const [bindings, key] = parameters;
            const namespace = typeof bindings === 'object' && bindings !== null ? bindings['?1'] : bindings;
            const recordKey = typeof bindings === 'object' && bindings !== null ? bindings['?2'] : key;
            if (namespace === 'trusted_clock' || /['"]trusted_clock['"]/u.test(sql)) {
              reads.push({method, key: recordKey ?? null});
              if (refuseSelectedRead && recordKey === selected.record_key) {
                throw Object.assign(new Error('selected clock point read failed'), {code: 'SQLITE_IOERR'});
              }
            }
            return Reflect.apply(read, receiver, parameters);
          },
        });
      }
    }
    return statement;
  });

  session = await openPublicationFaultHost(stateDir);
  const retained = await session.client.attach(run.ref);
  assert.deepEqual(reads, [], 'cold open and attach read no clock rows');
  assert.deepEqual(clocks.all(), originals);
  refuseSelectedRead = true;
  await assert.rejects(retained.result('answer').describe(), {code: 'ClientHostFailure'});
  refuseSelectedRead = false;
  assert.ok(reads.length > 0, 'the refusal comes from the selected clock lookup');
  assert.deepEqual([...new Set(reads.map(row => row.key))], [selected.record_key]);
  assert.deepEqual(clocks.all(), originals);
  assert.deepEqual(grantUses.all(), originalUses);
  assert.equal(deliveryAttempts.get().count, 0);
  reads.length = 0;
  assert.equal((await retained.result('answer').describe()).resultName, 'answer');
  assert.ok(reads.length > 0, 'the observer sees the selected clock lookup');
  assert.deepEqual([...new Set(reads.map(row => row.key))], [selected.record_key]);
  assert.deepEqual(clocks.all().filter(row => unrelatedKeys.includes(row.record_key)),
    originals.filter(row => unrelatedKeys.includes(row.record_key)));
  const recoveredUses = grantUses.all();
  assert.equal(recoveredUses.length, 2);
  assert.deepEqual(recoveredUses.filter(row => row.record_key === originalUses[0].record_key), originalUses);
  assert.equal(deliveryAttempts.get().count, 0);
  t.diagnostic(`cold reads 0, selected point reads ${reads.length}, unrelated clocks ${unrelatedKeys.length}`);
  passed = true;
});

test('ordinary Local observes a same-size valid replacement of the confirmed Result clock', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-publication-clock-replacement-'));
  let client;
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });

  client = await open({stateDir});
  const run = await client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const start = Date.now();
  t.mock.timers.enable({apis: ['Date'], now: start});
  const result = run.result('answer');
  assert.equal((await result.describe()).resultName, 'answer');
  const [original, unexpected] = publicationClockRows(stateDir);
  assert.ok(original);
  assert.equal(unexpected, undefined);

  const publication = new DatabaseSync(storePath(stateDir));
  const replacement = Buffer.from(new Date(start + 2).toISOString());
  t.after(() => publication.close());
  assert.equal(replacement.byteLength, original.body.byteLength);
  assert.equal(publication.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'trusted_clock' AND record_key = ?")
    .run(replacement, original.record_key).changes, 1);
  const replaced = publicationClockRows(stateDir);
  assert.deepEqual(replaced.map(row => [row.record_key, row.revision, Buffer.from(row.body)]),
    [[original.record_key, original.revision, replacement]]);
  const grantUsage = publication.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'manifest_read_grant_use' ORDER BY record_key");
  const before = grantUsage.all();
  assert.equal(before.length, 1);

  t.mock.timers.setTime(start + 1);
  await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
  const refused = await run.status();
  assert.equal(refused.status, 'succeeded');
  assert.equal(refused.result_availability.answer.state, 'unknown');
  assert.equal(refused.result_availability.answer.reason, 'clock_uncertain');
  assert.deepEqual(publicationClockRows(stateDir), replaced);
  assert.deepEqual(grantUsage.all(), before);

  t.mock.timers.setTime(start + 3);
  assert.equal((await result.describe()).resultName, 'answer');
  assert.deepEqual(publicationClockRows(stateDir).map(row => [row.record_key, row.revision, Buffer.from(row.body)]),
    [[original.record_key, original.revision + 1, Buffer.from(new Date(start + 3).toISOString())]]);
  assert.equal(grantUsage.all().length, 2);
  await client.close();
  client = undefined;
  assertSourceRuntimeReceiptCurrent(coherence);
});

test('Local confirms an advanced clock without reading it again after its successful COMMIT', async t => {
  const stateDir = await mkdtemp(join(await realpath(tmpdir()), 'actql-clock-commit-selection-'));
  let client;
  t.after(async () => {
    try { await client?.close(); }
    finally { await rm(stateDir, {recursive: true, force: true}); }
  });
  const path = storePath(stateDir);
  const {prepare, exec} = DatabaseSync.prototype;
  const writes = new WeakSet();
  const operations = [];
  function namespaceOf(parameters) {
    const [binding] = parameters;
    return typeof binding === 'object' && binding !== null ? binding['?1'] : binding;
  }
  t.mock.method(DatabaseSync.prototype, 'prepare', function (sql) {
    const statement = Reflect.apply(prepare, this, [sql]);
    if (this.location() !== path) return statement;
    const observe = (method, predicate, capture) => {
      statement[method] = new Proxy(statement[method], {
        apply(action, receiver, parameters) {
          const value = Reflect.apply(action, receiver, parameters);
          if (namespaceOf(parameters) === 'trusted_clock' && predicate(value)) capture();
          return value;
        },
      });
    };
    if (/^SELECT\b/iu.test(sql) && /\bactql_records\b/u.test(sql)) {
      for (const method of ['get', 'all', 'iterate']) {
        observe(method, () => true, () => operations.push('read'));
      }
    } else if (sql === localSqliteFormat.replaceRecord) {
      observe('run', value => Number(value.changes) === 1, () => {
        operations.push('write');
        writes.add(this);
      });
    }
    return statement;
  });
  t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
    const value = Reflect.apply(exec, this, [sql]);
    if (sql === 'COMMIT' && writes.delete(this)) operations.push('commit');
    return value;
  });

  client = await open({stateDir});
  const run = await client.start(program(9));
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  const start = Date.now();
  t.mock.timers.enable({apis: ['Date'], now: start});
  const result = run.result('answer');
  assert.equal((await result.describe()).resultName, 'answer');
  const original = publicationClockRows(stateDir);

  operations.length = 0;
  t.mock.timers.setTime(start + 1);
  assert.equal((await result.describe()).resultName, 'answer');
  assert.ok(operations.includes('read'), 'the observer sees the original clock read');
  assert.deepEqual(operations.filter(operation => operation !== 'read'), ['write', 'commit']);
  assert.equal(operations.at(-1), 'commit', 'the successful write is not a second wire admission');
  const persisted = publicationClockRows(stateDir);
  assert.deepEqual(persisted.map(row => [row.record_key, row.revision, Buffer.from(row.body).toString()]),
    [[original[0].record_key, original[0].revision + 1, new Date(start + 1).toISOString()]]);
  t.diagnostic(`clock journal operations: ${operations.join(', ')}`);
});
