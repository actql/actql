// Installation DATA/callee correspondence only. Physical Site, original
// selection/approval owners and a matching normal cohort are separate checks.
import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {installedHubSpotSiteBinding} from '../host/installed-hubspot-effect-materials.mjs';
import {verifyInstalledConnectorBindings} from '../../../host-node/installed-check-environment.mjs';
import {checkInstalledHubSpotEffectProfile, installedHubSpotEffectIdentityParts,
  installedHubSpotTargetReadInventory, loadInstalledHubSpotEffect} from '../host/installed-hubspot-effect.mjs';
import {runtimeTupleFromFields} from '../../../host-common/compiler-binding.generated.mjs';
import {installedConnectors} from '../../../connectors-builtin/installations.generated.mjs';
const ok = <Value,>(value: Value) => ({$tag: 1, _0: value});

type BindingInput = Parameters<typeof installedHubSpotSiteBinding>[0];
type InventoryOptions = Parameters<typeof installedHubSpotTargetReadInventory>[0];
type Inventory = ReturnType<typeof installedHubSpotTargetReadInventory>;
type InstalledEffectModule = Readonly<{check: typeof checkInstalledHubSpotEffectProfile;
  identityParts: typeof installedHubSpotEffectIdentityParts; load: unknown}>;

const cid = 'sha256:' + 'a'.repeat(64);
const profile = () => ({version: 'actql-installed-hubspot-effect/0.1', connectorId: 'fixture', sourceProfilePath: '/source.json',
  writes: [{resource: 'companies', fields: ['amount'], markerProperty: 'actql_request_id'}]});

test('HubSpot Site binding keeps the complete original nonsecret preimage and refuses changed originals', () => {
  const canonical = (value: unknown): string => value !== null && typeof value === 'object'
    ? Array.isArray(value) ? '[' + value.map(canonical).join(',') + ']'
      : '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}'
    : JSON.stringify(value);
  const digest = (value: unknown) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');
  const original = {contextCid: 'sha256:' + 'b'.repeat(64), runtimeBundleCid: cid,
    metadata: {portalId: '7', objects: [{resource: 'companies', propertiesBody: 'e30='}]},
    site: {apiOrigin: 'https://hubspot.invalid', credentialAuthorityId: 'original', credentialKeyId: 'key',
      credentialPrivateKeyPath: '/unopened/key', namespaceId: 'original', siteGeneration: 1}};
  const adapter = (bindingCid: string) => ({environmentWire: '{"connector_catalogs":[{"connector_id":"hubspot"}]}',
    connectorBindings: [{connectorId: 'hubspot', bindingCid}]});
  // Expected contract preimage is authored independently of the imported
  // implementation. Actual Source/Effect installation remains its own scope.
  const expected = digest({version: 'actql-installed-hubspot-binding/0.1', contextCid: original.contextCid,
    runtimeBundleCid: original.runtimeBundleCid, metadataCid: digest(original.metadata), site: original.site});
  assert.equal(installedHubSpotSiteBinding(original as unknown as BindingInput), expected);
  verifyInstalledConnectorBindings(adapter(expected), adapter(installedHubSpotSiteBinding(original as unknown as BindingInput)));
  for (const changed of [{...original, contextCid: cid},
    {...original, runtimeBundleCid: original.contextCid},
    {...original, metadata: {...original.metadata, portalId: '8'}},
    {...original, site: {...original.site, apiOrigin: 'https://other.invalid'}},
    {...original, site: {...original.site, credentialKeyId: 'other'}},
    {...original, site: {...original.site, siteGeneration: 2}}]) {
    assert.throws(() => verifyInstalledConnectorBindings(adapter(expected), adapter(installedHubSpotSiteBinding(changed as unknown as BindingInput))),
      {message: 'InstalledCheckEnvironmentConflict'});
  }
});

test('HubSpot standard table selects its own original Effect module without loading a provider or executing a case', async () => {
  const installed = installedConnectors.find(entry => entry.name === 'hubspot')!;
  assert.equal(installed.effect!.profileVersion, 'actql-installed-hubspot-effect/0.1');
  const module = await installed.effect!.load() as InstalledEffectModule;
  assert.strictEqual(module.check, checkInstalledHubSpotEffectProfile);
  assert.strictEqual(module.identityParts, installedHubSpotEffectIdentityParts);
  assert.equal(typeof module.load, 'function');
});

test('HubSpot Effect profile captures original write and marker DATA without requesting authorization', () => {
  const input = profile(), checked = checkInstalledHubSpotEffectProfile(input);
  input.writes[0].fields[0] = 'other'; input.writes[0].markerProperty = 'foreign';
  assert.deepEqual(checked.writes[0], {resource: 'companies', fields: ['amount'], markerProperty: 'actql_request_id'});
  assert(Object.isFrozen(checked.writes[0].fields)); assert(Object.isFrozen(checked.writes));
  for (const change of [value => value.writes.push(value.writes[0]),
    value => value.writes[0].fields.push('amount'), value => value.writes[0].fields.push('actql_request_id'),
    value => value.writes[0].markerProperty = 'id', value => value.sourceProfilePath = 'relative',
    value => (value as typeof value & {extra?: boolean}).extra = true] satisfies readonly ((value: ReturnType<typeof profile>) => unknown)[]) {
    const value = profile(); change(value);
    assert.throws(() => checkInstalledHubSpotEffectProfile(value), {code: 'InvalidInstalledHubSpotEffectProfile'});
  }
  const inputWithGetter = profile();
  Object.defineProperty(inputWithGetter.writes[0], 'fields', {enumerable: true, get() {assert.fail('no getter');}});
  assert.throws(() => checkInstalledHubSpotEffectProfile(inputWithGetter), {code: 'InvalidInstalledHubSpotEffectProfile'});
});

test('HubSpot Effect target inventory binds every installed member and rejects foreign descriptors or copied selections', () => {
  const mapping = Object.freeze({resource: 'companies', mappingRef: 'hubspot.amount', mappingCid: cid,
    fields: Object.freeze(['amount'])});
  const state = {kind: 'update', mapping: cid, calls: [] as {prepared: unknown; stage: number; effect: string; work: number}[], current: 0};
  const moon = {clientProgramEffectMemberDescriptor(prepared: unknown, stage: number, effect: string, work: number) {
    state.calls.push({prepared, stage, effect, work});
    return ok(runtimeTupleFromFields([effect === 'second' ? 1 : 0, effect, state.kind, 'target',
      mapping.mappingRef, state.mapping, 'result'] as unknown as Parameters<typeof runtimeTupleFromFields>[0]));
  }};
  const prepared = Object.freeze({original: 'component'});
  const unit = Object.freeze({programId: 'program', stageId: 'commit', stageIndex: 2,
    effectIds: Object.freeze(['second', 'first'])});
  const inventory = installedHubSpotTargetReadInventory({moon, mappings: [mapping],
    connection: 'hubspot:fixture', siteBindingCid: cid, generationCid: cid, rowEffect: {}} as unknown as InventoryOptions) as
    (input: Omit<Parameters<Inventory>[0], 'compilation'>) => ReturnType<Inventory>;
  const entries = inventory({moon, prepared, unit});
  assert.deepEqual(entries.map(entry => entry.physicalBinding.effect_id), ['first', 'second']);
  assert.notStrictEqual(entries[0].physicalBinding, entries[1].physicalBinding);
  assert.deepEqual(entries.map(entry => entry.readTuple), [0, 1].map(() =>
    ({connection: 'hubspot:fixture', resource: 'companies', operation: 'read'})));
  assert.deepEqual(entries[0].physicalBinding, {version: 'actql-installed-hubspot-effect-target-read/0.1',
    site_binding_cid: cid, generation_cid: cid, program_id: 'program', stage_id: 'commit', stage_index: 2,
    effect_id: 'first', member_index: 0, mapping_cid: cid, mapping_ref: mapping.mappingRef,
    resource: 'companies', effect_kind: 'update', key: 'id', fields: ['amount']});
  assert(state.calls.every(call => call.prepared === prepared && call.stage === 2 && call.work === 10000));
  assert.throws(() => inventory({moon: {}, prepared, unit}), {code: 'ForeignHubSpotEffectRuntime'});
  state.kind = 'create'; assert.throws(() => inventory({moon, prepared, unit}), {code: 'HubSpotEffectMappingNotInstalled'});
  state.kind = 'update'; state.mapping = 'sha256:' + 'b'.repeat(64);
  assert.throws(() => inventory({moon, prepared, unit}), {code: 'HubSpotEffectMappingNotInstalled'});
  state.mapping = cid;
  assert.throws(() => inventory({moon, prepared, unit, updateTargetSelections: [],
    assertUpdateSelectionCurrent() {state.current++;}}));
  assert.equal(state.current, 0);
});

test('HubSpot Effect identity reobserves the full declared Source through existing configuration readers', async () => {
  // Invalid Source refuses before identity construction or provider access.
  const calls: string[] = [];
  await assert.rejects(installedHubSpotEffectIdentityParts(profile(), undefined, undefined,
    {configurationReader: {async readJson(path: string) {calls.push(path); return {version: 'foreign', connectorId: 'fixture'};},
      readText() {assert.fail('no text read');}}}),
  {code: 'InvalidInstalledHubSpotSourceProfile'});
  assert.deepEqual(calls, ['/source.json']);
});

function aliasedSourceFixture() {
  const source = {version: 'actql-installed-hubspot-source/0.1', connectorId: 'fixture', portalId: '7',
    resources: [{resource: 'companies', objectType: 'companies'}], metadataPath: '/metadata.json',
    siteProfilePath: '/site.json', metadataResources: {'hubspot:account:details': 'account', 'hubspot:properties:read': 'properties'},
    accountConfigurationWire: '{}', limits: {maxResponseBytes: 4096, maxTotalResponseBytes: 20480, maxNodes: 1000, maxDepth: 20,
      maxProperties: 10, maxNameUnits: 100, maxPages: 2, maxRows: 2, maxRequests: 5, perPage: 1,
      maxColumns: 3, maxCursorBytes: 192, maxIdentityBytes: 4096, maxTargetBytes: 4096, maxRouteComponentBytes: 256,
      maxValueNodes: 100, maxValueTextBytes: 4096,
      maxRowsWireBytes: 4096, maxRowsWireNodes: 100, maxRowsWireDepth: 10,
      maxObjects: 2, maxDeclarationBytes: 4096, maxDeclarationNodes: 1000, maxSecretBytes: 128},
    queryAliases: [{name: 'hubspot.companies', sourceRef: 'connector://fixture/companies',
      sourceViewContractCid: cid, schemaContractCid: cid}]};
  const site = {version: 'actql-installed-hubspot-site/0.1', apiOrigin: 'https://api.hubapi.com',
    credentialAuthorityId: 'fixture', credentialKeyId: 'key', credentialPrivateKeyPath: '/unused/key',
    environment: 'fixture', journalRoot: '/unused/journal', namespaceId: 'fixture',
    siteGeneration: 1, siteKey: 'fixture', tokenEnvironment: 'ACTQL_HUBSPOT_FIXTURE'};
  const metadata = {version: 'actql-hubspot-read-metadata/0.1', connectorId: 'fixture', portalId: '7',
    apiOrigin: site.apiOrigin, accountBody: Buffer.from('{"portalId":7}').toString('base64'),
    objects: [{resource: 'companies', objectType: 'companies', propertiesBody: Buffer.from('{"results":[]}').toString('base64')}]};
  const reads: string[] = [], reader = {async readJson(path: string) {
    reads.push(path);
    if (path === '/source.json') return source;
    if (path === '/site.json') return site;
    assert.equal(path, '/metadata.json'); return metadata;
  }, readText() {assert.fail('no replacement text read');}};
  return {source, reader, reads};
}

test('HubSpot Effect identity accepts existing Host aliases while preserving their exact immutable identity DATA', async () => {
  const f = aliasedSourceFixture();
  const original = await installedHubSpotEffectIdentityParts(profile(), undefined, undefined, {configurationReader: f.reader});
  assert.deepEqual(f.reads, ['/source.json', '/site.json', '/metadata.json']);
  assert.deepEqual((original[1] as unknown as {queryAliases: typeof f.source.queryAliases}).queryAliases, f.source.queryAliases);
  const aliases = (original[1] as unknown as {queryAliases: typeof f.source.queryAliases}).queryAliases;
  assert(Object.isFrozen(aliases)); assert(Object.isFrozen(aliases[0]));
  f.source.queryAliases[0].name = 'changed';
  assert.equal(aliases[0].name, 'hubspot.companies');
  const changed = await installedHubSpotEffectIdentityParts(profile(), undefined, undefined, {configurationReader: f.reader});
  assert.notDeepEqual(changed, original);
  f.source.queryAliases[0].schemaContractCid = 'foreign';
  await assert.rejects(installedHubSpotEffectIdentityParts(profile(), undefined, undefined, {configurationReader: f.reader}),
    {message: 'InvalidPublicSourcePublication'});
});

test('HubSpot Effect load separates Host aliases before the same original provider constructor boundary', async () => {
  const f = aliasedSourceFixture(), marker = new Error('original Account constructor boundary');
  let constructors = 0;
  const construction = {configurationReader: f.reader,
    prepareEffectDriverConstruction() {assert.fail('no driver yet');},
    prepareDeclaration() {assert.fail('no declaration yet');},
    prepareNativeInput() {constructors++; throw marker;}};
  const moon = {clientProgramHubSpotEffectConstructorCapacity() {assert.fail('no driver quote yet');},
    clientProgramInstalledSourceReaderPolicy: () => [128, 4, 1],
    clientProgramHubSpotAccountConstructionCapacity() {assert.fail('no substituted constructor owner');},
    clientProgramHubSpotObjectConstructionCapacity() {assert.fail('no Catalog yet');}};
  await assert.rejects(loadInstalledHubSpotEffect(profile(), {moon, providerMoon: {}, construction,
    ledgerRoot: '/unused/ledger', runtimeBundleCid: cid} as unknown as Parameters<typeof loadInstalledHubSpotEffect>[1]),
  error => error === marker);
  assert.equal(constructors, 1);
  assert.deepEqual(f.reads, ['/source.json', '/site.json', '/metadata.json']);
});
