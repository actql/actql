import assert from 'node:assert/strict';
import {salesforceReadProfile} from './adopted-salesforce-source-adoption.fixture.mjs';
import {readFile, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import test from 'node:test';
import * as generatedCommon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as generatedSalesforce from '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {isEffectPreparationRefusal} from '../../../host-common/effect-preparation-result.mjs';
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {runtimeField} from '../../../host-common/compiler-binding.generated.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {createInstalledLoaderParent} from '../../../host-node/fixtures/installed-loader-parent.fixture.mjs';
import {loadInstalledEffect, publishInstalledEffectProfile} from '../../../host-node/installed-effect.mjs';
import {captureInstalledEffectPlanRecipe, installedEffectRecipeForControlEntryLimit,
  borrowInstalledRegisteredCatalogReads, selectInstalledEffectCredentialOperation} from '../../../host-node/installed-effect-recipe.mjs';
import {installedRowCredentialOperationSite} from '../../../host-node/installed-row-source.mjs';
import {installedRowEffectAdoptedMappingAccess, installedRowEffectMappingAccess} from
  '../../../host-node/installed-row-effect.mjs';
import {INSTALLED_SALESFORCE_EFFECT_VERSION, checkInstalledSalesforceEffectProfile} from '../host/installed-salesforce-effect.mjs';
import {DEFAULT_SALESFORCE_CATALOG_LIMITS} from '../host/installed-salesforce-site.mjs';
import {captureSalesforceEffectPlanRecipeBuilder} from '../host/salesforce-effect-plan.mjs';
import {recoverCheckedSalesforceSingleCatalogWrite} from '../host/salesforce-effect-request-recovery.mjs';
import {salesforceWriteDriver} from '../host/salesforce-write-driver.mjs';
import {closeFailingJournal, fixtureWrites, openSalesforceEffectSiteFixture, salesforceSiteAccountConfiguration} from './salesforce-effect-site.fixture.mjs';

import {installedEffect, moon as providerMoon, recordEntry, salesforceMoon as providerSalesforceMoon,
  temporalEffect, updateProgram} from './installed-salesforce-provider.fixture.mjs';

type SiteFixture = Parameters<typeof openSalesforceEffectSiteFixture>[1];
type DriverRuntime = Parameters<typeof salesforceWriteDriver>[0]['salesforceMoon'] &
  Parameters<typeof recoverCheckedSalesforceSingleCatalogWrite>[0]['moon'];
type PreviewAuthor = Readonly<{
  clientProgramAuthorEffectPreview(wire: string, run: string, authoring: string, scope: unknown,
    bytes: number, nodes: number, depth: number, members: number, rows: number,
    keyBytes: number, keyNodes: number, keyDepth: number): unknown;
}>;
const moon = generatedCommon as typeof generatedCommon & SiteFixture['commonMoon'] &
  Parameters<typeof createInstalledLoaderParent>[0]['moon'] &
  Parameters<typeof publishInstalledEffectProfile>[1]['moon'] & PreviewAuthor;
const salesforceMoon = generatedSalesforce as typeof generatedSalesforce & SiteFixture['salesforceMoon'] & DriverRuntime;

test('a published Salesforce Update restores its original Mapping while the adopted execution loan stays unavailable',
  async t => {
    const org = await openSalesforceEffectSiteFixture(t, {commonMoon: moon, salesforceMoon,
      runInvocationCid: 'sha256:' + '1'.repeat(64), dispatchRequestCid: 'sha256:' + '2'.repeat(64)});
    const root = dirname(org.profilePath);
    const siteProfilePath = join(root, 'update-site.json');
    const effectProfilePath = join(root, 'update-effect.json');
    const publicationPath = join(root, 'update-publication.json');
    const baseEnvironmentWire = (await readFile(new URL('../../../../spec/local-check-environment.json',
      import.meta.url), 'utf8')).trimEnd();
    const runtimeUrl = new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
      import.meta.url);
    const site = JSON.parse(await readFile(org.profilePath, 'utf8'));
    await writeFile(siteProfilePath, JSON.stringify({...site, journalRoot: join(root, 'update-credential-journal')}));
    await writeFile(effectProfilePath, JSON.stringify({
      version: INSTALLED_SALESFORCE_EFFECT_VERSION, siteProfilePath, publicationPath, connectorId: 'crm-main',
      accountConfigurationWire: salesforceSiteAccountConfiguration([org.orgId]),
      writes: [{resource: 'Test_Record__c', kind: 'update', fields: ['Name']}],
    }));
    const options = {root, principalId: 'principal-a', moon, runtimeUrl, baseEnvironmentWire,
      resolveSecret: async () => 'test-only-secret'};
    const published = await publishInstalledEffectProfile(effectProfilePath, options) as
      {mappings: readonly {resource: string; mappingRef: string; mappingCid: string}[]};
    const observed = org.seen.length;
    const parent = createInstalledLoaderParent(options);
    parent.open();
    try {
      const effect = await parent.load(loadInstalledEffect, effectProfilePath, options);
      assert.ok(effect);
      assert.deepEqual(effect.mappings, published.mappings.map(({resource, mappingRef, mappingCid}) =>
        ({resource, kind: 'update', target: `connector://crm-main/${resource}`, mappingRef, mappingCid})));
      assert.deepEqual(installedRowEffectMappingAccess(effect),
        {connection: `salesforce:${org.orgId}`, resources: ['Test_Record__c']});
      assert.equal(installedRowEffectAdoptedMappingAccess(effect), undefined);
      assert.equal(org.seen.length, observed, 'installed startup performs no provider I/O');
    } finally {
      await parent.close();
    }
  });

// The installed mock returns the actual target and Catalog bytes. Request
// reconstruction never contacts it, even when the provider's generation has changed.
test('registered Update retains the constructed request against the saved dispatch key', async t => {
  const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
  const runInvocationCid = cid('1'), dispatchRequestCid = cid('2');
  const org = await openSalesforceEffectSiteFixture(t, {commonMoon: moon, salesforceMoon,
    runInvocationCid, dispatchRequestCid, statefulRecords: true,
    runAcquisitionLimits: {maxBindings: 2, maxSecretBytes: 64}});
  const installed = {...org.executionMapping(fixtureWrites.update),
    write: {...fixtureWrites.update, resource: 'Test_Record__c'}};
  const member = {kind: 'update' as const, effectId: 'Update', memberIndex: 0, resource: 'Test_Record__c',
    mapping: {mappingCid: installed.mappingCid, mappingRef: installed.mappingRef}};
  const limits = {preview: {maxWireBytes: 100_000, maxNodes: 10_000, maxDepth: 24},
    body: {maxBytes: 4096, maxNodes: 128, maxDepth: 8}, request: {maxPathBytes: 2048, maxTargetBytes: 1024, maxBodyBytes: 4096},
    write: {maxRequestBytes: 8192, maxResponseBytes: 8192, maxNodes: 1000, maxDepth: 16},
    target: {maxResponseBytes: 8192, maxNodes: 1000, maxDepth: 16, maxIdentityBytes: 4096},
    maxIdentityBytes: 4096, maxMembers: 1, maxRows: 2, maxTotalResponseBytes: 16384, maxRetainedBytes: 100_000};
  const createWrite = {kind: 'createFromResult', resource: member.resource, sources: [
    {target: 'External_Key__c', field: 'id', nullBehavior: 'reject'},
    {target: 'Name', field: 'id', nullBehavior: 'reject'},
  ]} as const;
  const installedCreate = {...org.executionMapping(createWrite), write: createWrite};
  const driver = salesforceWriteDriver({salesforceMoon, site: org.site, mappingOf: id =>
    [installed, installedCreate].find(mapping => id === mapping.mappingCid),
    nextOccurrence: label => `registered-${label}`, siteBindingCid: cid('3'), generationCid: cid('4'), limits});
  const catalog = await driver.describe({member, runInvocationCid, dispatchRequestCid, label: 'update'});
  const entries = ['a00000000000002', 'a00000000000001'].map((selector, index) =>
    driver.prepareRequest({member, current: catalog, selector, value: {Name: `updated-${index + 1}`}}));
  const observed = (await driver.observeTargets({member, entries, current: catalog,
    authorizationForRow: index => ({...org.observe, useId: `registered-target-${index}`})})).map(row => {
    assert.ok('before' in row, 'the UPDATE target must be present');
    return row;
  });
  assert.deepEqual(observed.map(row => row.before), [{Name: 'record-2'}, {Name: 'record-1'}]);
  const contextCid = 'sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a';
  const effect = runtimeCore(moon).effectApplicationControl;
  const scope = effect.logicalRequestScope(cid('5'), 'registered-update-recovery', 128);
  const draft = {
    version: 'actql-effect-preview/0.1', sensitivity: 'private', retention_class: 'authority-evidence',
    encryption_required: true, program_semantics_cid: cid('a'), program_definition_cid: cid('a'),
    invocation_cid: runInvocationCid, run_identity_cid: cid('a'), compiled_plan_cid: cid('a'), check_environment_cid: cid('a'),
    authoring_context: {version: 'actql-authoring-context/0.1', program_definition_cid: cid('a'),
      annotations: [], authoring_context_cid: contextCid},
    barrier_provenance_cids: [], model_derived: false, model_task_contract_cids: [], model_invocation_evidence_cids: [],
    model_response_artifact_cids: [], executed: false, effect_preview_cid: cid('a'),
    effects: [{effect_id: member.effectId, effect_kind: member.kind, target: `connector://crm-main/${member.resource}`,
      mapping: member.mapping.mappingRef, resolved_mapping_contract_cid: member.mapping.mappingCid,
      effect_identity_cid: cid('a'), preview_strength: 'full_diff', source_binding_cid: cid('3'),
      capability_evidence_cid: cid('a'), authority_scope_cid: cid('5'), write_footprint: driver.footprint({entries}),
      count: entries.length, max_items: entries.length, required_permissions: ['write'], approval: 'none',
      on_item_failure: 'halt', executed: false, row_order: [], effect_member_preview_cid: cid('a'),
      changes: observed.map((row, index) => {
        const value = driver.requestFacts(entries[index].request).value;
        return {target_row_identity: row.identity, target_guard: {state: 'version', version_cid: row.versionCid},
          intended_changes: {state: 'present', value}, before: {state: 'present', value: row.before},
          after: {state: 'present', value}, row_preview_cid: cid('a'), row_idempotency_key: cid('a')};
      })}],
  };
  const {maxWireBytes, maxNodes, maxDepth} = limits.preview;
  const authored = checked(moon.clientProgramAuthorEffectPreview(canonicalJson(draft), cid('a'), contextCid, scope,
    maxWireBytes, maxNodes, maxDepth, 1, entries.length, 128, 8, 3)) as {_0: string; _1: readonly (readonly unknown[])[]};
  const [sourceKeys] = authored._1;
  const tags = sourceKeys.map(key => effect.dispatchKeyCid(key));
  const preview = effect.admitPreviewIdentity(authored._0, cid('a'), contextCid, scope, authored._1,
    maxWireBytes, maxNodes, maxDepth);
  const wire = JSON.parse(authored._0).effects[0];
  const order: number[] = wire.row_order.map((id: string) => wire.changes.findIndex((row: {row_preview_cid: string}) => row.row_preview_cid === id));
  assert.deepEqual(order, [1, 0]);
  const recovery = {...driver.recoveryEntry({member, current: catalog, entries, registeredRequestTags: tags}), memberIndex: 0};
  const credential = installedRowCredentialOperationSite(org.credential);
  assert.ok('construction' in credential && credential.construction !== undefined);
  const recipes = captureSalesforceEffectPlanRecipeBuilder({moon, salesforceMoon})({
    installed: Object.freeze({mappings: [{write: {resource: member.resource, fields: fixtureWrites.update.fields}}]}),
    site: org.site, credentialConstruction: credential.construction,
    catalogLimits: DEFAULT_SALESFORCE_CATALOG_LIMITS, limits,
  });
  const recipe = recipes.update;
  assert.ok(recipe?.credentialOperations);
  const operations = {describe: driver.describeOperation, target: driver.targetRead.operation,
    write: driver.writeOperation(member)};
  assert.ok(borrowInstalledRegisteredCatalogReads(moon, recipe, operations));
  assert.equal(borrowInstalledRegisteredCatalogReads(moon, recipe, {...operations, targetSlot: 'target'}), undefined);
  assert.equal(borrowInstalledRegisteredCatalogReads(moon, recipes.create, operations), undefined);
  assert.equal(borrowInstalledRegisteredCatalogReads(moon, recipes.upsert, operations), undefined);
  const catalogCreate = {describe: driver.describeOperation, write: driver.writeOperation({...member, kind: 'create'})};
  assert.ok(borrowInstalledRegisteredCatalogReads(moon, recipes.create, catalogCreate));
  assert.equal(borrowInstalledRegisteredCatalogReads(moon, recipes.update, catalogCreate), undefined);
  const create = recipes.create;
  assert.ok(create?.credentialOperations);
  const maxOperations = (original: typeof recipe) => original.memberOperations.length + original.rowOperations.length;
  const checkMissingPhases = (original: typeof recipe, expected: Parameters<typeof borrowInstalledRegisteredCatalogReads>[2], phases: readonly string[]) => {
    for (const phase of phases) {
      const incomplete = Object.freeze({...original,
        credentialOperations: Object.freeze(original.credentialOperations!.filter(slot => slot.phase !== phase))});
      assert.equal(borrowInstalledRegisteredCatalogReads(moon, incomplete, expected), undefined);
      if (phase === 'write') {
        assert.throws(() => captureInstalledEffectPlanRecipe(moon, incomplete, maxOperations(original)),
          {code: 'InvalidInstalledEffectPlanRecipe'});
      } else {
        const admitted = captureInstalledEffectPlanRecipe(moon, incomplete, maxOperations(original));
        assert.equal(borrowInstalledRegisteredCatalogReads(moon, admitted, expected), undefined);
      }
    }
  };
  checkMissingPhases(create, catalogCreate, ['capture-describe', 'resume-describe', 'write']);
  checkMissingPhases(recipe, operations, ['capture-describe', 'capture-target', 'resume-describe', 'resume-target', 'write']);
  const codec = recipe.savedControlCodec;
  assert.ok(codec);
  const fallback = installedEffectRecipeForControlEntryLimit(recipe, codec.maxEntryBytes + 1);
  assert.ok(fallback);
  assert.notEqual(fallback, recipe);
  assert.equal(fallback.controlsPerRow, codec.fallbackCapacity);
  assert.ok(borrowInstalledRegisteredCatalogReads(moon, fallback, operations));
  assert.equal(borrowInstalledRegisteredCatalogReads(moon, {...recipe}, operations), undefined);
  const resumeTarget = selectInstalledEffectCredentialOperation(moon, recipe, 'resume-target');
  assert.ok(resumeTarget?.responseExtent);
  assert.equal(selectInstalledEffectCredentialOperation(moon, fallback, 'resume-target'), resumeTarget);
  const reinstated = captureInstalledEffectPlanRecipe(moon, fallback, maxOperations(fallback));
  assert.ok(borrowInstalledRegisteredCatalogReads(moon, reinstated, operations));
  assert.equal(reinstated.controlsPerRow, codec.fallbackCapacity);
  assert.equal(selectInstalledEffectCredentialOperation(moon, reinstated, 'resume-target')?.responseExtent,
    resumeTarget.responseExtent);
  assert.throws(() => captureInstalledEffectPlanRecipe(moon, fallback, maxOperations(fallback) - 1),
    {code: 'InvalidInstalledEffectPlanRecipe'});
  assert.equal(borrowInstalledRegisteredCatalogReads(moon, recipe, {...operations, describe: operations.write}), undefined);
  const inputExtent = recipe.recoveryConstruction?.inputExtent;
  assert.equal(typeof inputExtent, 'function');
  const quotes: (number | 'prelude')[] = [];
  const recoverRegisteredCatalog = driver.recoverRegisteredCatalog;
  assert.ok(recoverRegisteredCatalog);
  const options: Parameters<typeof recoverRegisteredCatalog>[0] = {
    member, preview, invocationCid: runInvocationCid,
    rows: order.map(sourceIndex => ({sourceIndex, dispatchKeyCid: tags[sourceIndex]})), recovery,
    reserveRecoveryInput(index, quote) {
      assert.equal(index, 0);
      assert.ok(Reflect.apply(inputExtent!, undefined, [authored._0, [recovery], index, quote]));
      if (quote === undefined) {
        quotes.push('prelude');
      } else {
        assert.ok('bodies' in quote && quote.bodies?.[0] instanceof Uint8Array);
        quotes.push(quote.bodies[0].byteLength);
      }
      return true;
    },
  };
  const beforeRecovery = org.seen.length;
  assert.throws(() => recoverRegisteredCatalog({...options,
    member: {...member, kind: 'create'}}), {code: 'SalesforceEffectMappingNotInstalled'});
  assert.throws(() => recoverRegisteredCatalog({...options,
    member: {...member, mapping: {...member.mapping, mappingCid: cid('8')}}}),
  {code: 'SalesforceEffectMappingNotInstalled'});
  assert.throws(() => recoverRegisteredCatalog({...options,
    member: {...member, resource: 'Other_Record__c'}}),
  {code: 'SalesforceEffectMappingNotInstalled'});
  org.setNameUpdateable(false);
  const {requestRows} = recoverRegisteredCatalog(options);
  assert.deepEqual(quotes, ['prelude', Buffer.from(catalog.evidence!.describeBodyBase64[0]!, 'base64').byteLength]);
  for (const denied of ['prelude', 'describe']) {
    const attempted: string[] = [];
    assert.throws(() => recoverRegisteredCatalog({...options, reserveRecoveryInput(index, quote) {
      const phase = quote === undefined ? 'prelude' : 'describe';
      attempted.push(phase);
      return options.reserveRecoveryInput(index, quote) && phase !== denied;
    }}), {code: 'InstalledEffectRecoveryConstructionUnavailable'});
    assert.deepEqual(attempted, denied === 'prelude' ? ['prelude'] : ['prelude', 'describe']);
  }
  assert.deepEqual(requestRows.map(driver.requestCid), order.map(index => entries[index].requestCid));
  assert.deepEqual(requestRows.map(request => salesforceMoon.salesforceSingleWriteRequestMethod(request)), ['PATCH', 'PATCH']);
  assert.deepEqual(requestRows.map(request => driver.requestFacts(request).target), ['a00000000000001', 'a00000000000002']);
  assert.throws(() => recoverRegisteredCatalog({...options,
    rows: [{...options.rows[0], dispatchKeyCid: cid('6')}, options.rows[1]]}),
  {code: 'ForeignSalesforceCapturedRequestRecovery'});
  assert.throws(() => recoverRegisteredCatalog({...options,
    rows: [{...options.rows[0], sourceIndex: 0}, options.rows[1]]}),
  {code: 'MoonBitHostFailure'});
  const changed = JSON.parse(recovery.wire);
  changed.requestBindings[0].canonicalRequestCid = cid('7');
  assert.throws(() => recoverRegisteredCatalog({...options,
    recovery: {...options.recovery, wire: JSON.stringify(changed)}}), {code: 'MoonBitHostFailure'});
  assert.equal(org.seen.length, beforeRecovery);

  const changedCatalog = await driver.describe({member, runInvocationCid, dispatchRequestCid: cid('8'), label: 'changed'});
  assert.throws(() => driver.recheckRequests({entries: [{request: requestRows[0]}], current: changedCatalog}),
    isEffectPreparationRefusal);
  assert.equal(org.seen.filter(exchange => exchange.method === 'PATCH').length, 0);
  org.setNameUpdateable(true);
  await t.test('CREATE rebuilds admitted requests from the same named Catalog without a provider read', async () => {
    const create = {...member, kind: 'create' as const, effectId: 'Create',
      mapping: {mappingCid: installedCreate.mappingCid, mappingRef: installedCreate.mappingRef}};
    const current = await driver.describe({member: create, runInvocationCid,
      dispatchRequestCid: cid('a'), label: 'create'});
    const values = ['first', 'second'].map(Name => ({External_Key__c: Name, Name}));
    const createEntries = values.map(value => driver.prepareRequest({member: create, current, value, selector: ''}));
    const proposals = values.map(value => ({state: 'present', value}));
    const createRowInventory = moon.clientProgramEffectCreateRowInventory;
    assert.ok(typeof createRowInventory === 'function');
    const inventory = checked(createRowInventory(proposals.map(canonicalJson),
      proposals.length, maxWireBytes, maxNodes, maxDepth));
    assert.ok(Array.isArray(inventory));
    const createDraft = {...draft, effects: [{...draft.effects[0], effect_id: create.effectId,
      effect_kind: create.kind, mapping: create.mapping.mappingRef, resolved_mapping_contract_cid: create.mapping.mappingCid,
      write_footprint: driver.footprint({entries: createEntries}),
      changes: Array.from(inventory, row => {
        const after = proposals[runtimeField(row, 0) as number];
        return {target_row_identity: JSON.parse(runtimeField(row, 1) as string),
          target_guard: {state: 'not_applicable'}, before: {state: 'absent'}, after,
          intended_changes: after, row_preview_cid: cid('a'), row_idempotency_key: cid('a')};
      }),
    }]};
    const createPreview = checked(moon.clientProgramAuthorEffectPreview(canonicalJson(createDraft), cid('a'),
      contextCid, scope, maxWireBytes, maxNodes, maxDepth, 1, createEntries.length, 128, 8, 3)) as
      {_0: string; _1: readonly (readonly unknown[])[]};
    const selected = effect.admitPreviewIdentity(createPreview._0, cid('a'), contextCid, scope,
      createPreview._1, maxWireBytes, maxNodes, maxDepth);
    const createWire = JSON.parse(createPreview._0).effects[0];
    const ordered: number[] = createWire.row_order.map((id: string) => createWire.changes.findIndex(
      (row: {row_preview_cid: string}) => row.row_preview_cid === id));
    const keys = createPreview._1[0].map(effect.dispatchKeyCid);
    const recovery = {...driver.recoveryEntry({member: create, current, entries: createEntries,
      registeredRequestTags: keys}), memberIndex: 0};
    const extent = recipes.create.recoveryConstruction?.inputExtent;
    assert.ok(extent);
    const before = org.seen.length;
    const restored = recoverRegisteredCatalog({member: create, preview: selected, invocationCid: runInvocationCid,
      recovery, rows: ordered.map(sourceIndex => ({sourceIndex, dispatchKeyCid: keys[sourceIndex]})),
      reserveRecoveryInput(index, quote) {
        return index === 0 && Reflect.apply(extent, undefined, [createPreview._0, [recovery], index, quote]) !== undefined;
      },
    });
    assert.deepEqual(restored.requestRows.map(driver.requestCid), ordered.map(index => createEntries[index].requestCid));
    assert.deepEqual(restored.requestRows.map(request => [salesforceMoon.salesforceSingleWriteRequestMethod(request),
      salesforceMoon.salesforceSingleWriteRequestPath(request), salesforceMoon.salesforceSingleWriteRequestBody(request)]),
    ordered.map(index => ['POST', '/services/data/v62.0/sobjects/Test_Record__c/', JSON.stringify(values[index])]));
    assert.equal(org.seen.length, before);
  });
  const resumedDispatch = {runInvocationCid, dispatchRequestCid: cid('9')};
  const fresh = await driver.describe({member, ...resumedDispatch, label: 'fresh'});
  const entriesToSend = [{request: requestRows[0]}];
  driver.recheckRequests({entries: entriesToSend, current: fresh});
  const originalTarget = observed[order[0]];
  const readTarget = async (useId: string) => {
    const [target] = await driver.observeTargets({member, entries: entriesToSend, current: fresh,
      authorizationForRow: () => ({...org.observe, useId})});
    assert.ok('before' in target, 'the restored UPDATE target must be present');
    return target;
  };
  org.setRecord('a00000000000001', {Name: 'changed-outside'});
  const driftedTarget = await readTarget('recovered-update-drifted-target');
  assert.equal(driftedTarget.identity, originalTarget.identity);
  assert.deepEqual(driftedTarget.before, {Name: 'changed-outside'});
  assert.notEqual(driftedTarget.versionCid, originalTarget.versionCid);
  assert.equal(org.seen.filter(exchange => exchange.method === 'PATCH').length, 0);
  org.setRecord('a00000000000001', {Name: 'record-1'});
  const currentTarget = await readTarget('recovered-update-current-target');
  assert.deepEqual(currentTarget, originalTarget);
  await assert.rejects(driver.send({request: requestRows[0], current: fresh, credential: org.credential,
    authorization: {...org.observe, useId: 'recovered-update-with-read-grant'}}),
  {code: 'ForeignSalesforceSingleWrite'});
  assert.equal(org.seen.filter(exchange => exchange.method === 'PATCH').length, 0);
  const decision = await org.authorization.authorize('effect_commit', {
    connection: org.site.connection, resource: member.resource, operation: 'effect',
  }, {subjectCid: runInvocationCid});
  const grant = org.site.issueGrant({operation: driver.writeOperation(member), decision,
    resource: member.resource, ...resumedDispatch, subjectCid: runInvocationCid});
  const {observation} = await driver.send({request: requestRows[0], current: fresh, credential: org.credential,
    authorization: {...grant, useId: 'recovered-update-write'}});
  assert.equal(observation.statusCode, 204);
  const outcome = driver.project({memberIndex: 0, rowIndex: order[0], preview, request: requestRows[0], observation});
  assert.equal(outcome.kind, 'typed-success-response');
  assert.deepEqual(org.seen.filter(exchange => exchange.method === 'PATCH').map(({path, body}) => ({path, body})),
    [{path: '/services/data/v62.0/sobjects/Test_Record__c/a00000000000001', body: '{"Name":"updated-2"}'}]);
  assert.equal(org.records()?.find(record => record.Id === 'a00000000000001')?.Name, 'updated-2');
});

type Installation = Awaited<ReturnType<typeof installedEffect>>;
type ErrorCode = Error & {code?: string};
type InitializationFailure = ErrorCode & {primaryFailure?: ErrorCode; cleanupPending: boolean;
  cleanupHandle: {status(): {pending: boolean}}; cleanupErrors: readonly {owner: string; error: ErrorCode}[]};

const writesOf = (org: Installation['org']) => org.seen.filter(item =>
  item.method === 'PATCH' || item.method === 'POST');
const update = {resource: 'Test_Record__c', kind: 'update', fields: ['Name']};

// The real installation parent retains the original refusal and its cleanup
// owner. A generic Host failure alone cannot satisfy a provider refusal.
const initializedFailure = (code: string) => (observed: unknown) => {
  const error = observed as InitializationFailure;
  assert.equal(error.code, 'InstalledHostInitializationFailed');
  assert.equal(error.primaryFailure?.code, code);
  assert.strictEqual(error.cause, error.primaryFailure);
  assert.equal(error.cleanupPending, false);
  assert.equal(error.cleanupHandle.status().pending, false);
  assert.deepEqual(error.cleanupErrors, []);
  return true;
};

test('a published generation is restored only as it was published',
  async t => {
    const installation = await installedEffect(t, {writes: [update]});
    // Another write set is another generation.
    await assert.rejects(installation.load({writes: [{...update,
      fields: ['Name', 'External_Key__c']}]}),
    initializedFailure('SalesforceEffectPublicationMismatch'));
    // A tampered Mapping list is not this generation.
    const path = installation.profile.publicationPath;
    const text = await readFile(path, 'utf8');
    const record = JSON.parse(text);
    record.mappings[0]!.mapping_cid = `sha256:${'9'.repeat(64)}`;
    await writeFile(path, JSON.stringify(record));
    await assert.rejects(installation.load(),
      initializedFailure('SalesforceEffectPublicationMismatch'));
    await writeFile(path, text);
    // Another Site generation must publish again first.
    await installation.writeSite({...installation.siteDocument,
      siteGeneration: 2});
    await assert.rejects(installation.load(),
      initializedFailure('ForeignSalesforceDeclaration'));
    // Nothing was read to restore any of them.
    assert.equal(writesOf(installation.org).length, 0);
    // An unknown profile is refused before anything is installed; a checked
    // profile keeps its shape and checks again.
    await assert.rejects(installation.load({version: 'unknown/0.1'}),
      {code: 'InvalidInstalledEffectProfile'});
    const checkedProfile = checkInstalledSalesforceEffectProfile(
      installation.profile);
    assert.deepEqual(checkInstalledSalesforceEffectProfile(checkedProfile),
      checkedProfile);
    for (const write of [{resource: 'Test_Record__c', kind: 'create',
      fields: ['Name']}, {...update, extra: true},
    {resource: 'Test_Record__c', kind: 'upsert', fields: ['Name']}]) {
      assert.throws(() => checkInstalledSalesforceEffectProfile({
        ...installation.profile, writes: [write]}),
      {code: 'InvalidInstalledEffectProfile'});
    }
  });

const other = {resource: 'Other_Record__c', kind: 'update', fields: ['Name']};
const twoTargets = (org: string) => [
  recordEntry(org, 'read'), recordEntry(org, 'effect'),
  recordEntry(org, 'read', 'allow', 'Other_Record__c'),
  recordEntry(org, 'effect', 'allow', 'Other_Record__c')];

test('a republished wider Mapping refuses the original two-member Program at static closure',
  async t => {
    const installation = await installedEffect(t, {writes: [update, other],
      org: {writableObjects: ['Other_Record__c']},
      entries: twoTargets('00D000000000001EAA')});
    const original = await installation.load();
    const document = JSON.stringify(updateProgram(original.mappings));
    const writes = [update, {...other, fields: ['Name', 'External_Key__c']}];
    await installation.publish({writes});
    const current = await installation.load({writes});
    assert.equal(current.mappings.length, 2);
    assert.equal(current.mappings[0]!.mappingRef, original.mappings[0]!.mappingRef);
    assert.notEqual(current.mappings[1].mappingRef, original.mappings[1].mappingRef);
    assert.equal(current.mappings.some(mapping =>
      mapping.mappingRef === original.mappings[1].mappingRef), false);
    const environment = providerMoon.clientProgramCheckEnvironment(current.environmentWire,
      JSON.parse(current.environmentWire).evidence_bundle_cid,
      false, false, true, false, false, false, false);
    assert.ok(environment);
    const seen = installation.org.seen.length;
    // The original Program still names the old Mapping. The existing typed
    // static closure refuses it before recovery, rather than resolving it to
    // the replacement merely because the resource and operation match.
    const outcome = providerMoon.clientProgramPrepareEffectComputationWithParameters(
      document, 'json', environment, undefined, []);
    assert.equal(providerMoon.clientProgramEffectPreparationReady(outcome), undefined);
    assert.equal(providerMoon.clientProgramEffectPreparationIssueCode(outcome),
      'effect_static_rejected');
    assert.equal(installation.org.seen.length, seen);
    assert.equal(writesOf(installation.org).length, 0);
  });

// A loader that fails after acquiring its Site: the load's own failure stays
// the error, and an incomplete Site release travels with it as the caller's
// retry responsibility (the Host's initialization cleanup contract).
test('a failed Salesforce loader keeps its cause and hands over the Site release',
  async t => {
    const installation = await installedEffect(t, {writes: [update]});
    // Effect load: the published generation no longer matches the writes.
    const effectJournal = closeFailingJournal(1);
    const effectFailure = await installation.load({writes: [{...update,
      fields: ['Name', 'External_Key__c']}]},
    {openCredentialJournal: effectJournal.open}).then(() => undefined,
      error => error);
    assert.equal(effectFailure.code, 'InstalledHostInitializationFailed');
    assert.equal(effectFailure.primaryFailure.code, 'SalesforceEffectPublicationMismatch');
    assert.strictEqual(effectFailure.cause, effectFailure.primaryFailure);
    assert.equal(effectFailure.cleanupPending, true);
    assert.deepEqual((effectFailure as InitializationFailure).cleanupErrors.map(({owner, error}) => [owner, error.code]),
      [['source-profile', 'InjectedJournalCloseFailure']]);
    assert.equal((await effectFailure.cleanupHandle.retry()).pending, false);
    assert.equal(effectJournal.calls.close, 2);
    // Source load: its publication is missing.
    const sourceJournal = closeFailingJournal(1);
    const sourceFailure = await installation.loadSource({
      version: 'actql-installed-salesforce-source/0.1', ...salesforceReadProfile,
      siteProfilePath: installation.profile.siteProfilePath,
      publicationPath: join(installation.root, 'missing-source.json'),
      connectorId: 'salesforce', resources: ['Test_Record__c'],
      accountConfigurationWire: installation.profile.accountConfigurationWire,
    }, {openCredentialJournal: sourceJournal.open})
      .then(() => undefined, error => error);
    assert.equal(sourceFailure.code, 'InstalledHostInitializationFailed');
    assert.equal(sourceFailure.primaryFailure.code, 'SalesforcePublicationMissing');
    assert.strictEqual(sourceFailure.cause, sourceFailure.primaryFailure);
    assert.equal(sourceFailure.cleanupPending, true);
    assert.equal((await sourceFailure.cleanupHandle.retry()).pending, false);
    assert.equal(sourceJournal.calls.close, 2);
    // A publication whose describe cannot run (the Resource is not
    // declared) keeps that failure, not the release failure.
    const failedPublish = closeFailingJournal(1);
    const publishFailure = await installation.publish({writes: [{
      resource: 'Not_Declared__c', kind: 'update', fields: ['Name']}]},
    {openCredentialJournal: failedPublish.open}).then(() => undefined,
      error => error);
    assert.equal(publishFailure.code, 'SalesforceCatalogDescribeNotAuthorized');
    assert.equal(publishFailure.cleanupPending, true);
    assert.equal((await publishFailure.cleanupHandle.retry()).pending, false);
    // A successful publication whose release fails reports that release
    // failure with its retry; the generation it wrote stays published.
    const publishedJournal = closeFailingJournal(1);
    const releaseFailure = await installation.publish({},
      {openCredentialJournal: publishedJournal.open}).then(() => undefined,
      error => error);
    assert.equal(releaseFailure.code, 'InjectedJournalCloseFailure');
    assert.equal(releaseFailure.cleanupPending, true);
    assert.equal(publishedJournal.calls.close, 1);
    assert.equal((await releaseFailure.cleanupHandle.retry()).pending, false);
    assert.equal(publishedJournal.calls.close, 2);
    assert.ok(await installation.load());
  });

test('an Effect runtime missing a required entry is refused before provider I/O',
  async t => {
    // The value refusal, and the row value the Preview states.
    for (const entry of ['salesforceWriteValueRefusal',
      'salesforceSingleWriteRequestValue']) {
      const installation = await temporalEffect(t);
      const before = installation.org.seen.length;
      const {[entry]: _omitted, ...runtime} = providerSalesforceMoon as typeof providerSalesforceMoon & Record<string, unknown>;
      await assert.rejects(installation.load({}, {salesforceMoon: runtime as typeof providerSalesforceMoon}),
        initializedFailure('InvalidSalesforceEffectRuntime'), entry);
      assert.equal(installation.org.seen.length, before, entry);
    }
  });
