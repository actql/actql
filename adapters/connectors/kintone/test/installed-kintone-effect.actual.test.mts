// Actual standard generated loader, Common initialization Ledger, native
// Mapping producer and physical Site. Initialization sends no provider call.
import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import * as originalMoon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {createInstalledLoaderParent, installedFailureCode} from '../../../host-node/fixtures/installed-loader-parent.fixture.mjs';
import {loadInstalledEffect, installedEffectIdentity} from '../../../host-node/installed-effect.mjs';
import {installedRowEffectOwnerBinding} from '../../../host-node/installed-row-effect.mjs';
import {installedSourceConfigurationReader, retireInstalledSourceInitialization} from '../../../host-node/installed-host-services.mjs';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {form} from './kintone-update-form.fixture.mjs';

type Loader = ReturnType<typeof createInstalledLoaderParent>;
type EffectRuntime = Parameters<LoadEffect>[1]['moon'] & Parameters<typeof createInstalledLoaderParent>[0]['moon'];
type LoadEffect = typeof loadInstalledEffect;
type FixtureOptions = {field?: string; key?: string; unique?: boolean; kind?: 'update' | 'delete'};
type Mapping = Readonly<{mappingCid: string; kind: string; target: string}>;
type MappingContract = Readonly<{mapping_contract_cid: string; primary_identity: string; target_ref: string;
  minimum_approval: string; required_fields: unknown; writable_fields: unknown; permission_rules: unknown;
  target_schema: {fields: object}}>;
type Environment = Readonly<{mapping_contracts: readonly MappingContract[]}>;
const runtimeUrl = new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
const base = await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8');

async function fixture(t: TestContext, {field = 'Subject', key, unique = true, kind = 'update'}: FixtureOptions = {}) {
  const dependentCleanup: NonNullable<Parameters<TestContext['after']>[0]>[] = [];
  let openingParent: Loader | undefined;
  let secretReads = 0;
  // The Account gate admits its configuration in this same module namespace.
  const moon = originalMoon as typeof originalMoon & EffectRuntime;
  const directory = new URL('../../../../_build/kintone-effect-initialization/', import.meta.url);
  await mkdir(directory, {recursive: true});
  const root = await mkdtemp(join(directory.pathname, 'fresh-'));
  t.after(async () => {
    const failures = [];
    try {await openingParent?.close();} catch (cause) {failures.push(cause);}
    for (const close of dependentCleanup.toReversed()) try {await Reflect.apply(close, undefined, []);} catch (cause) {failures.push(cause);}
    t.diagnostic(`Retained original kintone initialization: ${root}`);
    if (failures.length) throw new AggregateError(failures, 'KintoneInitializationCleanupPending');
  });
  const tls = await openHttpsExchangeFixture({after(close) {if (close !== undefined) dependentCleanup.push(close);}});
  const keyPath = join(root, 'credential.key');
  await writeFile(keyPath, generateKeyPairSync('ed25519').privateKey.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600});
  const sitePath = join(root, 'site.json'), metadataPath = join(root, 'metadata.json'), sourcePath = join(root, 'source.json');
  const keyed = key !== undefined;
  const originalForm = keyed ? {...form, properties: {
    Subject: {...form.properties.Subject, required: true},
    Tags: {...form.properties.Tags, required: false},
    Computed: {...form.properties.Computed, required: false},
    CustomerKey: {code: 'CustomerKey', type: 'SINGLE_LINE_TEXT', expression: '', unique, required: true},
  }} : form;
  await writeFile(sitePath, JSON.stringify({version: 'actql-installed-kintone-site/0.1', apiOrigin: tls.origin,
    credentialAuthorityId: 'kintone-initialization', credentialKeyId: 'key', credentialPrivateKeyPath: keyPath,
    environment: 'test', journalRoot: join(root, 'credential-journal'), namespaceId: 'kintone-initialization',
    siteGeneration: 1, siteKey: 'kintone-initialization', tokenEnvironment: 'ACTQL_KINTONE_COMPONENT_TOKEN', caPath: tls.caPath}));
  await writeFile(metadataPath, JSON.stringify({version: 'actql-kintone-record-metadata/0.1', connectorId: 'kintone',
    appId: '12', apiOrigin: tls.origin, formBody: Buffer.from(JSON.stringify(originalForm)).toString('base64')}));
  const accountConfigurationWire = canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'kintone-component',
    entries: [{entry_id: 'records', outcome: 'allow', principal: {all: true}, connection: {any_of: ['kintone:kintone']},
      resource: {any_of: ['form', 'inquiries']}, operation: {any_of: ['read', keyed ? 'upsert' : kind === 'delete' ? 'write' : 'update']},
      exclusions: []}]}, {dataKeys: true});
  const limits = {maxResponseBytes: 16384, maxTotalResponseBytes: 98304, maxNodes: 8000, maxDepth: 32, maxFields: 16, maxNameUnits: 512,
    maxColumns: 8, maxCells: 32, maxTableRows: 16, maxValueNodes: 8000, maxValueDepth: 32,
    maxValueTextBytes: 16384, maxContractPairs: 100,
      maxCursorBytes: 4096, maxIdentityBytes: 8192, maxTargetBytes: 4096, maxRouteComponentBytes: 256,
      maxRowsWireBytes: 65536, maxRowsWireNodes: 2048, maxRowsWireDepth: 20, maxRequestBytes: 2048, maxRequests: 6,
    maxPages: 2, perPage: 2, maxSecretBytes: 128, maxRows: 4, maxDeclarationBytes: 65536, maxDeclarationNodes: 8000};
  await writeFile(sourcePath, JSON.stringify({version: 'actql-installed-kintone-source/0.1', connectorId: 'kintone',
    appId: '12', resource: 'inquiries', metadataResources: {'kintone:form:read': 'form'}, fieldCodes: ['Subject', 'Tags', 'Computed', ...(keyed ? ['CustomerKey'] : [])],
    metadataPath, siteProfilePath: sitePath, accountConfigurationWire, limits}));
  const path = join(root, 'effect.json');
  await writeFile(path, JSON.stringify({version: 'actql-installed-kintone-effect/0.1', connectorId: 'kintone',
    sourceProfilePath: sourcePath, writes: [kind === 'delete' ? {resource: 'inquiries', kind} :
      {resource: 'inquiries', ...(keyed ? {kind: 'upsert', key} : {}), fields: [field]}],
    ...(kind === 'delete' ? {queryUpdateTargets: [{name: 'kintone.inquiries', targetRef: 'connector://kintone/inquiries'}]} : {})}));
  const parent = createInstalledLoaderParent({root, moon});
  openingParent = parent;
  parent.open();
  const services = parent.services;
  assert.ok(services);
  const load = async () => {
    try {
      const original = await parent.load(loadInstalledEffect, path, {root, principalId: 'operator', moon, runtimeUrl,
        baseEnvironmentWire: base, resolveSecret: async () => {secretReads++; return 'unused-component-secret';}});
      assert.ok(original && Array.isArray(original.mappings));
      return original as typeof original & {mappings: readonly Mapping[]};
    } catch (failure) {
      // Retain only bounded own Error diagnostics. The original failure and
      // its cleanup owner still propagate unchanged; no retry is selected.
      const pending = [failure], seen = new Set(), errors = [];
      while (pending.length && seen.size < 12) {
        const value = pending.shift();
        if (!(value instanceof Error) || seen.has(value)) continue;
        seen.add(value);
        const original = value as Error & {code?: unknown; primaryFailure?: unknown};
        errors.push({name: original.name, code: original.code, message: original.message, stack: original.stack});
        pending.push(original.cause, original.primaryFailure);
      }
      await writeFile(join(root, 'original-initialization-failure.json'), JSON.stringify(errors, null, 2) + '\n', {mode: 0o600});
      throw failure;
    }
  };
  return {parent, services, root, path, load, tls,
    secretReads: () => secretReads, close: () => parent.close()};
}

test('standard kintone DELETE installs the exact guarded Mapping and closes without any provider call', async t => {
  const f = await fixture(t, {kind: 'delete'});
  const identity = await installedEffectIdentity(f.path, {
    configurationReader: installedSourceConfigurationReader(f.services)});
  assert.match(identity, /^sha256:[0-9a-f]{64}$/u);
  const effect = await f.load(), environment: Environment = JSON.parse(effect.environmentWire);
  assert.equal(effect.mappings.length, 1);
  const [original] = effect.mappings;
  const owner = installedRowEffectOwnerBinding(effect);
  assert.ok(original && owner);
  assert.equal(original.kind, 'delete');
  assert.deepEqual(effect.queryUpdateTargets, [{name: 'kintone.inquiries', targetRef: original.target,
    installationBindingCid: effect.connectorBindings?.[0]?.bindingCid,
    installationOwnerCid: owner.cid}]);
  const mapping = environment.mapping_contracts.find(value => value.mapping_contract_cid === original.mappingCid);
  assert.ok(mapping);
  assert.equal(mapping.primary_identity, '$id');
  assert.equal(mapping.target_ref, original.target);
  assert.equal(mapping.minimum_approval, 'required');
  assert.deepEqual(mapping.writable_fields, []);
  assert.deepEqual(mapping.permission_rules, [{effect_kind: 'delete', selector_class: 'id',
    write_fields: [], permissions: ['kintone:records:delete']}]);
  assert.deepEqual(Object.keys(mapping.target_schema.fields).sort(), ['$id', 'Computed', 'Subject', 'Tags']);
  assert.equal(f.secretReads(), 0); assert.deepEqual(f.tls.seen(), []);
  assert.equal(retireInstalledSourceInitialization(f.services), false);
  await f.close();
  assert.equal(retireInstalledSourceInitialization(f.services), true);
});

test('standard kintone UPDATE initialization retains the original Mapping until actual close', async t => {
  const f = await fixture(t);
  const identity = await installedEffectIdentity(f.path, {
    configurationReader: installedSourceConfigurationReader(f.services)});
  assert.match(identity, /^sha256:[0-9a-f]{64}$/u);
  const effect = await f.load(), env: Environment = JSON.parse(effect.environmentWire);
  assert.equal(effect.connectorBindings?.[0]?.connectorId, 'kintone');
  assert.equal(effect.mappings.length, 1);
  const [original] = effect.mappings;
  assert.ok(original);
  const mapping = env.mapping_contracts.find(value => value.mapping_contract_cid === original.mappingCid);
  assert.ok(mapping);
  assert.equal(mapping.primary_identity, '$id');
  assert.equal(mapping.target_ref, original.target);
  assert.equal(mapping.minimum_approval, 'required');
  assert.deepEqual(mapping.writable_fields, ['Subject']);
  assert.deepEqual(Object.keys(mapping.target_schema.fields).sort(), ['$id', 'Computed', 'Subject', 'Tags']);
  assert.equal(f.secretReads(), 0); assert.deepEqual(f.tls.seen(), []);
  assert.equal(retireInstalledSourceInitialization(f.services), false, 'live original Site is still owned');
  await f.close();
  assert.equal(retireInstalledSourceInitialization(f.services), true);
});

test('standard kintone UPDATE initialization refuses a computed write before Site or secret use', async t => {
  const f = await fixture(t, {field: 'Computed'});
  await assert.rejects(f.load(), installedFailureCode('MoonBitHostFailure'));
  assert.equal(f.secretReads(), 0); assert.deepEqual(f.tls.seen(), []);
  await f.close();
  assert.equal(retireInstalledSourceInitialization(f.services), true);
});

test('standard kintone UPSERT initialization binds the selected unique key and both guarded permissions', async t => {
  const f = await fixture(t, {key: 'CustomerKey'});
  const identity = await installedEffectIdentity(f.path, {
    configurationReader: installedSourceConfigurationReader(f.services)});
  assert.match(identity, /^sha256:[0-9a-f]{64}$/u);
  const effect = await f.load(), env: Environment = JSON.parse(effect.environmentWire);
  assert.equal(effect.mappings.length, 1);
  const [original] = effect.mappings;
  assert.ok(original);
  assert.equal(original.kind, 'upsert');
  const mapping = env.mapping_contracts.find(value => value.mapping_contract_cid === original.mappingCid);
  assert.ok(mapping);
  assert.equal(mapping.target_ref, original.target);
  assert.equal(mapping.primary_identity, 'CustomerKey');
  assert.equal(mapping.minimum_approval, 'required');
  assert.deepEqual(mapping.required_fields, ['Subject']);
  assert.deepEqual(mapping.writable_fields, ['Subject']);
  assert.deepEqual(mapping.permission_rules, [{effect_kind: 'upsert', selector_class: 'key', write_fields: ['Subject'],
    permissions: ['kintone:records:create', 'kintone:records:update']}]);
  assert.equal(f.secretReads(), 0);
  assert.deepEqual(f.tls.seen(), []);
  assert.equal(retireInstalledSourceInitialization(f.services), false);
  await f.close();
  assert.equal(retireInstalledSourceInitialization(f.services), true);
});

test('standard kintone UPSERT initialization refuses a nonunique Form key before Site or secret use', async t => {
  const f = await fixture(t, {key: 'CustomerKey', unique: false});
  await assert.rejects(f.load(), installedFailureCode('MoonBitHostFailure'));
  assert.equal(f.secretReads(), 0);
  assert.deepEqual(f.tls.seen(), []);
  await f.close();
  assert.equal(retireInstalledSourceInitialization(f.services), true);
});
