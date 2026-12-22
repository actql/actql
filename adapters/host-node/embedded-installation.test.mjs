import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdtemp, readFile, readdir, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:http';
import {createRequire} from 'node:module';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
// Installed Source configuration is bounded before JSON buffering.
import './source-profile-json.test.mjs';
import './installed-source-bounds.test.mjs';
// The installed connector table runs with the installation tests.
import './installed-connectors.test.mjs';
// The neutral row source's Site boundary runs with the installation tests.
import './installed-row-source.test.mjs';
// Real installed-Host target cancellation and process restart.
// The ordinary installed retained path includes long wire keys and values.
import './public-star-replace-order.test.mjs';
// Public binding-row retention, real Store reload and post-progress stop.
import {installedEffectIdentity} from './installed-effect.mjs';
import {installedSourceIdentity, loadInstalledSource} from './installed-source.mjs';
import {prepareCapturedDuckDBSource, openCapturedDuckDBSource} from
  './captured-duckdb-source.mjs';
import {splitSourceAliasProfile} from './source-alias-publication.mjs';
import {canonicalJson} from './local-account-config.mjs';

function retainedAuthorization(accountId, resultNames, observe) {
  const keys = generateKeyPairSync('ed25519');
  return {
    accountConfiguration: canonicalJson({version: 'actql-execution-account-config/0.1',
      account_id: accountId, entries: [{entry_id: 'control-result-read', outcome: 'allow',
        principal: {any_of: [userInfo().username]},
        connection: {any_of: ['actql-remote-host']},
        // Account selectors are canonical sets, including the Run read.
        resource: {any_of: ['run', ...resultNames.map(name => `result/${name}`)].sort()},
        operation: {any_of: ['read']}, exclusions: []},
      {entry_id: 'write', outcome: 'allow',
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['write']}, exclusions: []}]}),
    reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer',
      principalId: userInfo().username,
      publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
    hostKey: {keyId: 'host', privateKey: keys.privateKey.export({
      type: 'pkcs8', format: 'pem'})},
    observe,
  };
}


test('source alias profiles own immutable metadata without widening provider input', () => {
  const entry = {name: 'records', sourceRef: 'connector://crm/r#v',
    sourceViewContractCid: `sha256:${'1'.repeat(64)}`,
    schemaContractCid: `sha256:${'2'.repeat(64)}`};
  const profile = {version: 'test', queryAliases: [entry]};
  const owned = splitSourceAliasProfile(profile);
  entry.name = 'changed';
  assert.equal(owned.queryAliases[0].name, 'records');
  assert.deepEqual(owned.providerProfile, {version: 'test'});
  assert.equal(Object.isFrozen(owned.queryAliases[0]), true);
  assert.throws(() => splitSourceAliasProfile({...profile,
    queryAliases: [{...entry, schema: {id: 'untrusted'}}]}),
  {message: 'InvalidPublicSourcePublication'});
});







test('installed Effect identity compares declarations and generation semantics',
  async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-effect-identity-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const siteProfilePath = join(directory, 'site.json');
    const publicationPath = join(directory, 'publication.json');
    const profilePath = join(directory, 'effect.json');
    await writeFile(siteProfilePath, '{"siteGeneration":1,"siteKey":"site-a"}');
    await writeFile(publicationPath, '{"generation":"a"}');
    await writeFile(profilePath, JSON.stringify({
      version: 'actql-installed-salesforce-effect/0.1', siteProfilePath,
      publicationPath, connectorId: 'crm-main',
      accountConfigurationWire: '{"account_id":"a"}',
      writes: [{resource: 'Test_Record__c', kind: 'update',
        fields: ['Name']}],
    }));
    const first = await installedEffectIdentity(profilePath);
    await writeFile(siteProfilePath,
      '{\n  "siteKey": "site-a", "siteGeneration": 1\n}');
    assert.equal(await installedEffectIdentity(profilePath), first);
    await writeFile(siteProfilePath,
      '{"siteKey":"site-a","siteGeneration":2}');
    assert.notEqual(await installedEffectIdentity(profilePath), first);
    await writeFile(siteProfilePath,
      '{"siteKey":"site-a","siteGeneration":1}');
    await writeFile(publicationPath, '{"generation":"b"}');
    assert.notEqual(await installedEffectIdentity(profilePath), first);
  });

test('installed source identity includes the published generation',
  async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-source-identity-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const siteProfilePath = join(directory, 'site.json');
    const publicationPath = join(directory, 'publication.json');
    const profilePath = join(directory, 'source.json');
    await writeFile(siteProfilePath, '{"siteGeneration":1}');
    await writeFile(publicationPath, '{"generation":"a"}');
    await writeFile(profilePath, JSON.stringify({
      version: 'actql-installed-salesforce-source/0.1', siteProfilePath,
      publicationPath, connectorId: 'crm-main',
      accountConfigurationWire: '{"account_id":"a"}',
      resources: ['Test_Record__c'],
    }));
    const first = await installedSourceIdentity(profilePath);
    const profile = JSON.parse(await readFile(profilePath, 'utf8'));
    await writeFile(profilePath, JSON.stringify({...profile, queryAliases: []}));
    assert.equal(await installedSourceIdentity(profilePath), first);
    await writeFile(profilePath, JSON.stringify({...profile, queryAliases: [{
      name: 'records', sourceRef: 'connector://crm-main/Test_Record__c#records',
      sourceViewContractCid: `sha256:${'1'.repeat(64)}`,
      schemaContractCid: `sha256:${'2'.repeat(64)}`,
    }]}));
    assert.notEqual(await installedSourceIdentity(profilePath), first);
    await writeFile(profilePath, JSON.stringify(profile));
    await writeFile(publicationPath, '{\n "generation": "a"\n}');
    assert.equal(await installedSourceIdentity(profilePath), first);
    await writeFile(publicationPath, '{"generation":"b"}');
    assert.notEqual(await installedSourceIdentity(profilePath), first);
  });

// Independent preimages: logical text is NFC; the physical-name hex is authored
// separately so the expected identity cannot inherit the implementation's loss.
const identityCanonical = value => Array.isArray(value)
  ? '[' + value.map(identityCanonical).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' +
      identityCanonical(value[key])).join(',') + '}'
    : JSON.stringify(typeof value === 'string' ? value.normalize('NFC') : value);
const identityDigest = value => 'sha256:' + createHash('sha256')
  .update(identityCanonical(value)).digest('hex');
const targetNames = [
  {text: 'caf\u00e9', hex: '636166c3a9'},
  {text: 'cafe\u0301', hex: '63616665cc81'},
];
function identityProfile(field, name) {
  return {version: 'actql-installed-duckdb-source/0.1',
    database: '/unopened.duckdb', schema: 'main', table: 'records',
    sourceRef: 'connector://crm/main/r#v',
    checkEnvironmentWire: '{"connector_catalogs":[{"connector_id":"crm"}]}',
    accountConfigurationWire: identityCanonical({version: 'actql-execution-account-config/0.1',
      account_id: 'target-identity', entries: [{entry_id: 'read', outcome: 'allow',
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['read']}, exclusions: []}]}),
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
    [field]: field === 'database' ? '/' + name.text : name.text};
}
function expectedTarget(profile, field, name) {
  return {version: 'actql-installed-duckdb-target/0.1',
    database: profile.database, schema: profile.schema, table: profile.table,
    utf8_hex: {database: '2f756e6f70656e65642e6475636b6462', schema: '6d61696e',
      table: '7265636f726473', [field]: (field === 'database' ? '2f' : '') + name.hex}};
}
function expectedInstallation(profile, target) {
  const hash = createHash('sha256');
  for (const part of [profile, target]) {
    const text = identityCanonical(part);
    hash.update(String(Buffer.byteLength(text)) + '\0' + text);
  }
  return 'sha256:' + hash.digest('hex');
}
for (const field of ['database', 'schema', 'table']) {
  test(`installed source identity preserves physical ${field} UTF-8 bytes`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-exact-target-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const path = join(directory, 'source.json');
    const controls = [];
    for (const name of targetNames) {
      await writeFile(path, JSON.stringify(identityProfile(field, name)));
      controls.push(await installedSourceIdentity(path));
    }
    assert.notEqual(controls[0], controls[1]);
    const ids = [];
    for (const name of targetNames) {
      const profile = identityProfile(field, name);
      await writeFile(path, JSON.stringify(profile));
      const identity = await installedSourceIdentity(path);
      assert.equal(identity, expectedInstallation(profile,
        expectedTarget(profile, field, name)));
      ids.push(identity);
      // A different serialization and fresh object still select the same target.
      await writeFile(path, JSON.stringify(Object.fromEntries(
        Object.entries(profile).reverse()), null, 2) + '\n');
      assert.equal(await installedSourceIdentity(path), identity);
      await writeFile(path, JSON.stringify({...profile, queryAliases: []}));
      assert.equal(await installedSourceIdentity(path), identity);
    }
    assert.notEqual(ids[0], ids[1]);
  });

  test(`installed connector identity preserves physical ${field} UTF-8 bytes`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-exact-connector-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const path = join(directory, 'source.json');
    const moon = await import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
    const ids = [];
    for (const name of targetNames) {
      const profile = identityProfile(field, name);
      await writeFile(path, JSON.stringify(profile));
      // Installation binds the connector without opening the nonexistent database.
      const adapter = await loadInstalledSource(path, {root: directory,
        principalId: 'target-identity', moon});
      try {
        const binding = adapter.connectorBindings[0];
        assert.deepEqual(binding, {connectorId: 'crm', bindingCid: identityDigest({
          version: 'actql-installed-duckdb-source-binding/0.1',
          root: directory, principalId: 'target-identity',
          physicalBinding: expectedTarget(profile, field, name),
          sourceRef: profile.sourceRef})});
        ids.push(binding.bindingCid);
      } finally { await adapter.close(); }
    }
    assert.notEqual(ids[0], ids[1]);
  });
}

test('approval and pre-acquisition checks preserve the same exact physical target', async () => {
  const runtime = await import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const ok = value => ({$tag: 1, _0: value});
  const moon = {
    duckdbNodeCapacityQuote: runtime.duckdbNodeCapacityQuote,
    clientProgramPrepareQueryAcquisition: () => ok({}),
    clientProgramPrepareLocalQueryRequirement: () => ok({}),
    clientProgramQueryRequirementSourceEvidenceFacts: () => ok([
      'connector://crm/main/r#v', 'source', 'schema', 'policy', 'classification', 'view']),
    clientProgramQueryRequirementCid: () => 'requirement',
    clientProgramQueryRequirementInputContractCid: () => 'input',
    clientProgramQueryRequirementOutputContractCid: () => 'output',
    clientProgramPrepareDuckDBSourceEvidenceContext: () => ok({}),
    clientProgramAcquisitionCount: () => 1,
  };
  let decisions = 0;
  const options = {moon, preparedProgram: {}, registry: '{}', values: '{}',
    fragment: '{}', ordered: '{}',
    sourceAccess: {sourceRef: 'connector://crm/main/r#v', authorization: {
      async authorize() { decisions++; return {action: 'deny', basis: 'account',
        reason: 'explicit'}; },
    }}, transportLimits: {maxRows: 100, maxCells: 1000, maxTransportBytes: 100000,
      maxSqlBytes: 10000, maxParameters: 10, maxColumns: 10,
      memoryBytes: 128 * 1024 * 1024, threads: 1}};
  for (const field of ['database', 'schema', 'table']) {
    const profile = identityProfile(field, targetNames[0]);
    const access = {...options.sourceAccess, authorization: {
      async authorize() { return {action: 'waiting'}; },
    }};
    const input = {...options, ...{database: profile.database, schema: profile.schema,
      table: profile.table}, sourceAccess: access};
    const preparedSource = await prepareCapturedDuckDBSource(input);
    assert.deepEqual(preparedSource.physicalBinding,
      expectedTarget(profile, field, targetNames[0]));
    assert.ok(Object.isFrozen(preparedSource.physicalBinding.utf8_hex));
    access.authorization = options.sourceAccess.authorization;
    let ended;
    await assert.rejects(openCapturedDuckDBSource({...input, preparedSource,
      [field]: (field === 'database' ? '/' : '') + targetNames[1].text,
      reportAcquisitionFailure: failure => { ended = failure; }}),
    {message: 'InstalledSourcePreparationMismatch'});
    assert.equal(ended.outcome, 'not_started');
    assert.equal(decisions, 0);
    // Exact unchanged target reaches the existing gate, which still refuses I/O.
    await assert.rejects(openCapturedDuckDBSource({...input, preparedSource}),
      {code: 'ExecutionAuthorizationDenied'});
    assert.equal(decisions, 1);
    decisions = 0;
  }
});

test('DuckDB confirms distinct physical Unicode tables and schemas before identity comparison', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-provider-target-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const {DuckDBInstance} = createRequire(new URL(
    '../connectors/duckdb/node/package.json', import.meta.url))('@duckdb/node-api');
  const database = join(directory, 'source.duckdb');
  const instance = await DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {
    for (const [field, expected] of [
      ['table', [{id: 101, amount: 11}, {id: 202, amount: 22}]],
      ['schema', [{id: 303, amount: 33}, {id: 404, amount: 44}]],
    ]) {
      const ids = [];
      for (const [index, name] of targetNames.entries()) {
        const profile = {...identityProfile(field, name), database};
        if (field === 'schema') await connection.run(`CREATE SCHEMA "${profile.schema}"`);
        const table = `"${profile.schema}"."${profile.table}"`;
        await connection.run(`CREATE TABLE ${table}(id DOUBLE, amount DOUBLE)`);
        await connection.run(`INSERT INTO ${table} VALUES (?, ?)`,
          [expected[index].id, expected[index].amount]);
        const rows = await connection.runAndReadAll(`SELECT id, amount FROM ${table}`);
        assert.deepEqual(rows.getRowObjectsJS(), [expected[index]]);
        const path = join(directory, 'source.json');
        await writeFile(path, JSON.stringify(profile));
        ids.push(await installedSourceIdentity(path));
      }
      assert.notEqual(ids[0], ids[1]);
    }
  } finally {
    connection.closeSync();
    instance.closeSync();
  }
});
