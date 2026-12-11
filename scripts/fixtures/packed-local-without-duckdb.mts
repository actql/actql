// A fresh external consumer process, with neither source-tree resolution nor
// a substitute Host. Expected rows and columns are independent literals.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {chmod, mkdir, readFile, readdir, rename, stat, writeFile} from 'node:fs/promises';
import {createRequire, registerHooks} from 'node:module';
import {resolve} from 'node:path';
import {canonicalJson} from '@actql/sdk/host-port';
import type {EmbeddedLocalOptions, HostCapacityPolicy, SourceProfilePaths} from '@actql/node';
import type {Client, RunReference, SubmissionReference} from '@actql/sdk';
import type {InstallationFailure} from '@actql/local-node/connector-installation';

type FixtureEnvironment = {host_policy_profile: {capacity: HostCapacityPolicy}; evidence_bundle_cid?: string};
type MissingDependencyFailure = InstallationFailure & {
  cause: Error & {code: string; cause: {code: string}};
};

const require = createRequire(import.meta.url);
const local = createRequire(require.resolve('@actql/local-node'));
for (const resolver of [require, local]) {
  for (const name of ['@duckdb/node-api', '@duckdb/node-bindings']) {
    assert.throws(() => resolver.resolve(name), {code: 'MODULE_NOT_FOUND'});
  }
}
const physicalLoads: string[] = [];
const hook = registerHooks({resolve(specifier, context, next) {
  if (specifier.includes('@duckdb/') ||
      /duckdb\/node\/(?:host|session|physical-values|physical-appender|bounded-vector)\.mjs$/u.test(specifier)) {
    physicalLoads.push(specifier);
  }
  return next(specifier, context);
}});
let networkCalls = 0;
globalThis.fetch = () => { networkCalls++; throw new Error('UnexpectedNetworkOnLocalRun'); };
const {connect, open} = await import('@actql/node');
const packageEntry = import.meta.resolve('@actql/local-node');
const {openNodeStoreOwnerLease: openStoreLock} = await import(new URL('./adapters/host-common/sqlite-transaction.mjs',
  packageEntry).href);
const assertLockHeld = (root: string) =>
  assert.throws(() => openStoreLock(root).close(), {code: 'PublicationStoreBusy'});
const mode = process.argv[2];
const ownerPath = 'state/publication';
if (mode !== 'restart') {
  await mkdir(ownerPath, {recursive: true});
  await chmod(ownerPath, 0o755);
}
const options: EmbeddedLocalOptions = {mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory: resolve('state')}};
const client = await connect(options);
let sibling: Client | undefined;
try {
  sibling = await connect(options);
  const submissionRef: SubmissionReference = mode === 'restart'
    ? JSON.parse(await readFile('submission.json', 'utf8'))
    : client.newSubmission({nonce: 'without-duckdb'});
  if (mode !== 'restart') await writeFile('submission.json', JSON.stringify(submissionRef));
  const execution = mode === 'restart'
    ? await client.attach(JSON.parse(await readFile('run.json', 'utf8')) as RunReference)
    : await client.startSource(await readFile('values.json', 'utf8'),
      {format: 'json', submissionRef});
  assert.equal((await execution.wait()).status, 'succeeded');
  const result = execution.result('answer');
  assert.deepEqual((await result.describe()).columns,
    [{name: 'id', contract: {type: 'number', nullable: false}}]);
  const reader = result.rows();
  assert.deepEqual(await Array.fromAsync(reader), [{id: 1}, {id: 2}]);
  assert.equal(reader.state(), 'complete');
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.submissionRef, submissionRef);
  assert.deepEqual(lookup.admission.ref, execution.ref);
  if (mode !== 'restart') await writeFile('run.json', JSON.stringify(execution.ref));
  assert.equal((await stat(ownerPath)).mode & 0o777, 0o755);
  assertLockHeld(ownerPath);
  const paused = result.batches({maxBatchRows: 1});
  const iterator = paused[Symbol.asyncIterator]();
  assert.deepEqual((await iterator.next()).value, [{id: 1}]);
  await client.close();
  assert.deepEqual(await iterator.next(), {done: true, value: undefined});
  assert.equal(paused.rowsYielded(), 1);
  assertLockHeld(ownerPath);
  assert.deepEqual(await (await sibling.attach(execution.ref)).result('answer').all(),
    [{id: 1}, {id: 2}]);
  await sibling.close();
  assert.equal(openStoreLock(ownerPath).close(), true);
  const reopened = await connect(options);
  try {
    assertLockHeld(ownerPath);
    const found = await reopened.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.submissionRef, submissionRef);
    assert.deepEqual(found.admission.ref, execution.ref);
    assert.deepEqual(await (await reopened.attach(found.admission.ref)).result('answer').all(),
      [{id: 1}, {id: 2}]);
    const repeated = await reopened.startSource(await readFile('values.json', 'utf8'),
      {format: 'json', submissionRef});
    assert.deepEqual(repeated.ref, execution.ref);
  } finally { await reopened.close(); }
  assert.equal(openStoreLock(ownerPath).close(), true);
} finally { await client.close(); await sibling?.close(); }

// A standalone Store uses the same installed owner and can reopen an existing
// directory without changing its permissions.
const {openLocalPublicationStore} = await import(new URL('./adapters/store-local/publication-store.mjs',
  packageEntry).href);
const {runtimeCore} = await import(new URL('./adapters/host-common/runtime-core.mjs', packageEntry).href);
const moon = await import(import.meta.resolve('@actql/local-node/runtime'));
const storeDirectory = resolve('standalone-publication');
await mkdir(storeDirectory, {recursive: true});
if (mode !== 'restart') await chmod(storeDirectory, 0o755);
const standaloneOptions = {directory: storeDirectory, storeAuthorityCid: 'sha256:' + 'a'.repeat(64),
  capacityBytes: 1024 * 1024, maxObjectBytes: 1024 * 1024, maxObjects: 10,
  maxContractNodes: 4096, maxContractDepth: 64};
const openStandaloneStore = () => openLocalPublicationStore(standaloneOptions, runtimeCore(moon).publicationControl);
const standalone = await openStandaloneStore();
try {
  await assert.rejects(openStandaloneStore(), {code: 'PublicationStoreBusy'});
  assert.equal((await stat(storeDirectory)).mode & 0o777, 0o755);
} finally {
  await standalone.close();
}
await (await openStandaloneStore()).close();
// Three independently installed Sources remain inert for a source-free Run.
// Keep their durable state separate from the original no-Source lifecycle.
const sourceNames = ['unused-first', 'unused-second', 'unused-third'];
// The map emits one profile path for each of the three authored Sources.
const sourceProfilePaths = await Promise.all(sourceNames
  .map(async name => {
    const siteProfilePath = resolve(name + '-site.json'), privateKeyPath = resolve(name + '-credential.pem'), journalRoot = resolve(name + '-journal');
    await writeFile(privateKeyPath, generateKeyPairSync('ed25519').privateKey.export({
      type: 'pkcs8', format: 'pem',
    }), {mode: 0o600});
    await writeFile(siteProfilePath, JSON.stringify({version: 'actql-installed-gcs-site/0.1',
      credentialAuthorityId: name, credentialKeyId: 'fixture-key', credentialPrivateKeyPath: privateKeyPath,
      environment: 'test', journalRoot, namespaceId: name, siteGeneration: 1,
      siteKey: name, tokenEnvironment: 'UNUSED_BOUNDARY_TOKEN'}));
    const path = resolve(name + '.json');
    await writeFile(path, JSON.stringify({
      version: 'actql-installed-gcs-source/0.1', connectorId: name,
      project: 'fixture-project', bucket: 'actql-fixture', prefix: 'unused/', mediaType: 'application/pdf',
      siteProfilePath, accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1',
        account_id: name, entries: [{entry_id: 'read', outcome: 'allow', principal: {all: true},
          connection: {all: true}, resource: {all: true}, operation: {any_of: ['read']}, exclusions: []}]}),
      limits: {maxListingItems: 3, maxExaminedItems: 9, maxPages: 4, maxAttempts: 4,
        maxListingBytes: 32768, maxDurationMs: 10000, maxPathBytes: 1024,
        maxPageBytes: 8192, maxPageItems: 9, maxRequestBytes: 4096, maxContentBytes: 4096},
    }));
    return path;
  })) as string[] & SourceProfilePaths;
let sourceSecretCalls = 0;
const installation = {sourceProfilePaths, resolveSourceSecret() {
  sourceSecretCalls++; throw new Error('UnexpectedSourceSecretOnValuesRun');
}};
const directory = resolve('inventory-state');
const inventory = await open({stateDir: directory, durability: 'durable', installation});
let inventoryRef: RunReference, inventorySubmissionRef: SubmissionReference;
try {
  assert.equal(inventory.info.stateDir, directory);
  inventorySubmissionRef = mode === 'restart'
    ? JSON.parse(await readFile('inventory-submission.json', 'utf8'))
    : inventory.newSubmission({nonce: 'unused-source-inventory'});
  if (mode !== 'restart') {
    await writeFile('inventory-submission.json', JSON.stringify(inventorySubmissionRef));
  }
  const execution = mode === 'restart'
    ? await inventory.attach(JSON.parse(await readFile('inventory-run.json', 'utf8')) as RunReference)
    : await inventory.startSource(await readFile('values.json', 'utf8'),
      {format: 'json', submissionRef: inventorySubmissionRef});
  assert.equal((await execution.wait()).status, 'succeeded');
  assert.deepEqual((await execution.result('answer').describe()).columns,
    [{name: 'id', contract: {type: 'number', nullable: false}}]);
  assert.deepEqual(await execution.result('answer').all(), [{id: 1}, {id: 2}]);
  inventoryRef = execution.ref;
  const lookup = await inventory.lookupSubmission(inventorySubmissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.submissionRef, inventorySubmissionRef);
  assert.deepEqual(lookup.admission.ref, inventoryRef);
  if (mode !== 'restart') {
    await writeFile('inventory-run.json', JSON.stringify(inventoryRef));
  }
} finally { await inventory.close(); }
const reopenedInventory = await connect({mode: 'local', owner: 'local', durability: 'durable',
  installation: {...installation, directory}});
try {
  const found = await reopenedInventory.lookupSubmission(inventorySubmissionRef);
  assert.equal(found.kind, 'ready');
  assert.deepEqual(found.submissionRef, inventorySubmissionRef);
  assert.deepEqual(found.admission.ref, inventoryRef);
  const attached = await reopenedInventory.attach(found.admission.ref);
  assert.equal((await attached.status()).status, 'succeeded');
  assert.deepEqual(await attached.result('answer').all(), [{id: 1}, {id: 2}]);
} finally { await reopenedInventory.close(); }
assert.equal(sourceSecretCalls, 0, 'unused Sources must not resolve secrets');
for (const name of sourceNames) {
  const journalRoot = resolve(name + '-journal');
  // GCS opens its credential journal when installed. A source-free Run and
  // its resumed read must leave no additional source artifacts behind.
  assert.deepEqual(await readdir(journalRoot), ['credential-journal.sqlite3']);
  assert((await stat(resolve(journalRoot, 'credential-journal.sqlite3'))).isFile());
}
assert.equal(networkCalls, 0, 'Local Values and retained Results must not use the network');
assert.deepEqual(physicalLoads, [], 'unselected DuckDB must not be resolved or loaded');
hook.deregister();

// Selecting the installed Source must fail clearly; a missing database file
// must never be opened and another execution method must not be selected.
// Reach that dependency boundary with the authored Source and the SAME
// explicitly selected Host policy, rather than an invalid Environment placeholder.
const sourceEnvironment = JSON.parse(await readFile('source-environment.json', 'utf8')) as FixtureEnvironment;
const baseEnvironment = JSON.parse(await readFile('base-environment.json', 'utf8')) as FixtureEnvironment;
sourceEnvironment.host_policy_profile = baseEnvironment.host_policy_profile;
delete sourceEnvironment.evidence_bundle_cid;
sourceEnvironment.evidence_bundle_cid = 'sha256:' + createHash('sha256')
  .update(canonicalJson(sourceEnvironment)).digest('hex');
await writeFile('source-profile.json', JSON.stringify({
  version: 'actql-installed-duckdb-source/0.1',
  acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
  database: resolve('not-opened.duckdb'), schema: 'main', table: 'records',
  sourceRef: 'connector://crm/main/r#v', checkEnvironmentWire: canonicalJson(sourceEnvironment),
  accountConfigurationWire: JSON.stringify({
    version: 'actql-execution-account-config/0.1', account_id: 'missing-duckdb',
    entries: [{entry_id: 'allow', outcome: 'allow', exclusions: [],
      principal: {all: true}, connection: {all: true},
      resource: {all: true}, operation: {all: true}}],
  }),
}));
let missingDependencyFailure: MissingDependencyFailure | undefined;
await assert.rejects(connect({mode: 'local', owner: 'local', installation: {
  directory: resolve('missing-source-state'), sourceProfilePath: resolve('source-profile.json'),
  hostCapacityPolicy: sourceEnvironment.host_policy_profile.capacity,
}}), (error: MissingDependencyFailure) => {
  assert.equal(error.code, 'InstalledHostInitializationFailed');
  assert.equal(error.primaryFailure, error.cause);
  assert.equal(error.cause.code, 'DuckDBDependencyUnavailable');
  assert.match(error.cause.message, /install @duckdb\/node-api@2\.0\.1-r\.1/u);
  assert.equal(error.cause.cause.code, 'ERR_MODULE_NOT_FOUND');
  missingDependencyFailure = error;
  return true;
});
// The failed bound initializer may still own its original partial Source.
// Retry only that public continuation; fulfillment alone is not a close ACK.
const missingDependencyCleanup = missingDependencyFailure!.cleanupHandle;
if (missingDependencyCleanup.status().pending) await missingDependencyCleanup.retry();
assert.equal(missingDependencyCleanup.status().pending, false);
const contribution = new URL('./adapters/connectors/duckdb/node/strategy-bundle.mjs',
  import.meta.resolve('@actql/local-node'));
await assert.rejects(import(contribution.href), {code: 'DuckDBDependencyUnavailable'});
await assert.rejects(stat(resolve('not-opened.duckdb')), {code: 'ENOENT'});
assert.equal(networkCalls, 0, 'missing DuckDB must not use the network');
console.log('Packed Local without DuckDB: Values, Result, close, attach, inert Source inventory and explicit refusal passed');

if (mode === 'initial') {
  const consumerRoot = process.cwd();
  const data = {small: 'id,name\n1,A\n2,B\n3,C\n', other: 'id,name\n4,D\n5,E\n'};
  const expected = {small: [{id: '1', name: 'A'}, {id: '2', name: 'B'}, {id: '3', name: 'C'}],
    other: [{id: '4', name: 'D'}, {id: '5', name: 'E'}]};
  for (const selection of [['small'], ['small', 'other']] as const) {
    const directory = resolve(consumerRoot, 'csv-project-' + selection.length);
    const originalIssueProject = selection.length === 1;
    await mkdir(resolve(directory, 'data'), {recursive: true});
    await writeFile(resolve(directory, 'actql.config.json'), JSON.stringify({
      version: 'actql-config/0.1', connectors: './connectors.json',
      ...(originalIssueProject ? {model_tasks: './model-tasks.json'} : {}),
      state_dir: './.actql',
    }) + '\n', {flag: 'wx'});
    if (originalIssueProject) {
      await writeFile(resolve(directory, 'model-tasks.json'), JSON.stringify({
        version: 'actql-model-tasks/0.1', tasks: {}, providers: {},
      }) + '\n', {flag: 'wx'});
    }
    await writeFile(resolve(directory, 'connectors.json'), JSON.stringify({
      version: 'actql-connectors/0.1', connections: {local: {connector: 'local', root: './data',
        tables: Object.fromEntries(selection.map(resource => [resource, {
          path: resource + '.csv', key: ['id'], columns: {id: 'int64', name: 'string'},
        }]))}},
    }) + '\n', {flag: 'wx'});
    for (const resource of selection) {
      await writeFile(resolve(directory, 'data', resource + '.csv'), data[resource], {flag: 'wx'});
    }
    await assert.rejects(stat(resolve(directory, '.actql')), {code: 'ENOENT'});
    process.chdir(directory);
    try {
      const project = await connect({mode: 'local', installation: {directory: '.actql'}});
      try {
        for (const resource of selection) {
          const program = 'SELECT id, name FROM local.' + resource + ' ORDER BY id';
          const outcome = await project.check(program, {format: 'sql', kind: 'text', scope: 'bound_input'});
          assert.equal(outcome.outcome, 'completed');
          assert.equal(outcome.report.verdict, 'verified');
          const result = await project.sql(program);
          assert.deepEqual(await result.all(), expected[resource]);
          assert.deepEqual((await result.describe()).columns, [
            {name: 'id', contract: {type: 'int64', nullable: false}},
            {name: 'name', contract: {type: 'string', nullable: false}},
          ]);
        }
        const listing = await project.aql('FROM LIST_FILES(local) |> SELECT path |> ORDER BY path');
        assert.deepEqual(await listing.all(), [...selection].sort().map(resource => ({path: resource + '.csv'})));
        if (originalIssueProject) {
          const csv = resolve('data', 'small.csv');
          const writeGeneration = async (contents: string) => {
            const replacement = resolve('small.csv.next');
            await writeFile(replacement, contents, {flag: 'wx'});
            await rename(replacement, csv);
          };
          for (const count of [255, 256, 257]) {
            const rows = Array.from({length: count}, (_, offset) =>
              ({id: String(offset + 1), name: 'A'}));
            const wire = 'id,name\n' + rows.map(row => row.id + ',' + row.name + '\n').join('');
            await writeGeneration(wire);
            const sql = 'SELECT id, name FROM local.small ORDER BY id';
            const result = await project.sql(sql);
            assert.deepEqual(await result.all(), rows);
            if (count === 257) {
              const replacement = wire.replace('1,A\n', '1,B\n');
              assert.equal(replacement.length, wire.length);
              await writeGeneration(replacement);
              assert.deepEqual(await (await project.sql(sql)).all(), [{id: '1', name: 'B'}, ...rows.slice(1)]);
              assert.deepEqual(await result.all(), rows);
            }
          }
          await writeGeneration(data.small);
          // The physical reader visits all regular files, including filtered
          // ones. Isolate its former cumulative file bound from execution
          // limits on the materialized result of an unfiltered listing.
          const bulk = resolve('data', 'bulk');
          await mkdir(bulk);
          for (let index = 1; index <= 1_000; index++) {
            await writeFile(resolve(bulk, String(index) + '.txt'), '', {flag: 'wx'});
            if (index >= 998) {
              const result = await project.aql("FROM LIST_FILES(local, glob => '*.csv') |> SELECT path");
              assert.deepEqual(await result.all(), [{path: 'small.csv'}]);
            }
          }
        }
      } finally { await project.close(); }
      const publication = await stat(resolve('.actql/publication')).catch(cause => {
        if ((cause as NodeJS.ErrnoException).code === 'ENOENT') return undefined;
        throw cause;
      });
      if (publication !== undefined) assert.equal(openStoreLock('.actql/publication').close(), true);
      for (const resource of selection) {
        assert.equal(await readFile(resolve('data', resource + '.csv'), 'utf8'), data[resource]);
      }
    } finally { process.chdir(consumerRoot); }
  }
  assert.equal(networkCalls, 0);
  console.log('Packed Local CSV: fresh one- and two-table Projects checked and returned exact typed rows and first close');
}

if (mode === 'initial') {
  const consumerRoot = process.cwd();
  process.chdir(resolve(consumerRoot, 'source-mock'));
  try {
    const project = await connect({mode: 'local', profile: 'mock', installation: {directory: '.actql'}});
    try {
      const data = resolve('mock', 'data.json');
      const original = JSON.parse(await readFile(data, 'utf8'));
      const publish = async () => {
        const next = data + '.next';
        await writeFile(next, JSON.stringify(original), {flag: 'wx'});
        await rename(next, data);
      };
      for (const count of [99, 100, 101]) {
        const rows = Array.from({length: count}, (_, index) =>
          ({account_id: 'account-' + index, active_users: index, trend: 'down'}));
        original.snowflake.usage_30d.rows = rows;
        await publish();
        const sql = 'SELECT account_id, trend FROM snowflake.usage_30d';
        const result = await project.sql(sql);
        const expected = rows.map(({account_id, trend}) => ({account_id, trend}));
        const byId = (a: {account_id: string}, b: {account_id: string}) => a.account_id.localeCompare(b.account_id);
        assert.deepEqual((await result.all() as typeof expected).sort(byId), expected.sort(byId));
        if (count === 101) {
          rows[0].trend = 'flat';
          await publish();
          const latest = await project.sql(sql);
          const updated = rows.map(({account_id, trend}) => ({account_id, trend}));
          assert.deepEqual((await latest.all() as typeof updated).sort(byId), updated.sort(byId));
          assert.deepEqual((await result.all() as typeof expected).sort(byId), expected);
        }
      }
    } finally { await project.close(); }
  } finally { process.chdir(consumerRoot); }
}
