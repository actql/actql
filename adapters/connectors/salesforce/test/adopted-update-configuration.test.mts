import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import test from 'node:test';
import * as generatedCommon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as generatedSalesforce from '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {isEffectPreparationRefusal} from '../../../host-common/effect-preparation-result.mjs';
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {createInstalledLoaderParent} from '../../../host-node/fixtures/installed-loader-parent.fixture.mjs';
import {loadInstalledEffect, publishInstalledEffectProfile} from '../../../host-node/installed-effect.mjs';
import {installedEffectRegisteredUpdateRecipe} from '../../../host-node/installed-effect-recipe.mjs';
import {installedRowCredentialOperationSite} from '../../../host-node/installed-row-source.mjs';
import {installedRowEffectAdoptedMappingAccess, installedRowEffectMappingAccess} from
  '../../../host-node/installed-row-effect.mjs';
import {INSTALLED_SALESFORCE_EFFECT_VERSION} from '../host/installed-salesforce-effect.mjs';
import {DEFAULT_SALESFORCE_CATALOG_LIMITS} from '../host/installed-salesforce-site.mjs';
import {captureSalesforceEffectPlanRecipeBuilder} from '../host/salesforce-effect-plan.mjs';
import {recoverCheckedSalesforceSingleUpdate} from '../host/salesforce-effect-request-recovery.mjs';
import {salesforceWriteDriver} from '../host/salesforce-write-driver.mjs';
import {fixtureWrites, openSalesforceEffectSiteFixture, salesforceSiteAccountConfiguration} from './salesforce-effect-site.fixture.mjs';

type SiteFixture = Parameters<typeof openSalesforceEffectSiteFixture>[1];
type DriverRuntime = Parameters<typeof salesforceWriteDriver>[0]['salesforceMoon'] &
  Parameters<typeof recoverCheckedSalesforceSingleUpdate>[0]['moon'];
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
  const driver = salesforceWriteDriver({salesforceMoon, site: org.site, mappingOf: id => id === installed.mappingCid ? installed : undefined,
    nextOccurrence: label => `registered-${label}`, siteBindingCid: cid('3'), generationCid: cid('4'), limits});
  const catalog = await driver.describe({member, runInvocationCid, dispatchRequestCid, label: 'update'});
  const entries = ['a00000000000002', 'a00000000000001'].map((selector, index) =>
    driver.prepareRequest({member, current: catalog, selector, value: {Name: `updated-${index + 1}`}}));
  const observed = await driver.observeTargets({entries, current: catalog,
    authorizationForRow: index => ({...org.observe, useId: `registered-target-${index}`})});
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
  assert.equal(installedEffectRegisteredUpdateRecipe(moon, recipe, operations), true);
  assert.equal(installedEffectRegisteredUpdateRecipe(moon, recipes.create, operations), false);
  assert.equal(installedEffectRegisteredUpdateRecipe(moon, recipes.upsert, operations), false);
  for (const phase of ['capture-describe', 'capture-target', 'resume-describe', 'resume-target', 'write']) {
    const incomplete: Parameters<typeof installedEffectRegisteredUpdateRecipe>[1] = {...recipe,
      credentialOperations: recipe.credentialOperations.filter(slot => slot.phase !== phase)};
    assert.equal(installedEffectRegisteredUpdateRecipe(moon, incomplete, operations), false);
  }
  assert.equal(installedEffectRegisteredUpdateRecipe(moon, recipe, {...operations, describe: operations.write}), false);
  const inputExtent = recipe.recoveryConstruction?.inputExtent;
  assert.equal(typeof inputExtent, 'function');
  const quotes: (number | 'prelude')[] = [];
  const recoverRegisteredUpdate = driver.recoverRegisteredUpdate;
  assert.ok(recoverRegisteredUpdate);
  const options: Parameters<typeof recoverRegisteredUpdate>[0] = {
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
  assert.throws(() => recoverRegisteredUpdate({...options,
    member: {...member, kind: 'create'}}), {code: 'SalesforceEffectMappingNotInstalled'});
  assert.throws(() => recoverRegisteredUpdate({...options,
    member: {...member, mapping: {...member.mapping, mappingCid: cid('8')}}}),
  {code: 'SalesforceEffectMappingNotInstalled'});
  assert.throws(() => recoverRegisteredUpdate({...options,
    member: {...member, resource: 'Other_Record__c'}}),
  {code: 'SalesforceEffectMappingNotInstalled'});
  org.setNameUpdateable(false);
  const {requestRows} = recoverRegisteredUpdate(options);
  assert.deepEqual(quotes, ['prelude', Buffer.from(catalog.evidence!.describeBodyBase64[0]!, 'base64').byteLength]);
  for (const denied of ['prelude', 'describe']) {
    const attempted: string[] = [];
    assert.throws(() => recoverRegisteredUpdate({...options, reserveRecoveryInput(index, quote) {
      const phase = quote === undefined ? 'prelude' : 'describe';
      attempted.push(phase);
      return options.reserveRecoveryInput(index, quote) && phase !== denied;
    }}), {code: 'InstalledEffectRecoveryConstructionUnavailable'});
    assert.deepEqual(attempted, denied === 'prelude' ? ['prelude'] : ['prelude', 'describe']);
  }
  assert.deepEqual(requestRows.map(driver.requestCid), order.map(index => entries[index].requestCid));
  assert.deepEqual(requestRows.map(request => salesforceMoon.salesforceSingleWriteRequestMethod(request)), ['PATCH', 'PATCH']);
  assert.deepEqual(requestRows.map(request => driver.requestFacts(request).target), ['a00000000000001', 'a00000000000002']);
  assert.throws(() => recoverRegisteredUpdate({...options,
    rows: [{...options.rows[0], dispatchKeyCid: cid('6')}, options.rows[1]]}),
  {code: 'ForeignSalesforceCapturedRequestRecovery'});
  assert.throws(() => recoverRegisteredUpdate({...options,
    rows: [{...options.rows[0], sourceIndex: 0}, options.rows[1]]}),
  {code: 'MoonBitHostFailure'});
  const changed = JSON.parse(recovery.wire);
  changed.requestBindings[0].canonicalRequestCid = cid('7');
  assert.throws(() => recoverRegisteredUpdate({...options,
    recovery: {...options.recovery, wire: JSON.stringify(changed)}}), {code: 'MoonBitHostFailure'});
  assert.equal(org.seen.length, beforeRecovery);

  const changedCatalog = await driver.describe({member, runInvocationCid, dispatchRequestCid: cid('8'), label: 'changed'});
  assert.throws(() => driver.recheckRequests({entries: [{request: requestRows[0]}], current: changedCatalog}),
    isEffectPreparationRefusal);
  assert.equal(org.seen.filter(exchange => exchange.method === 'PATCH').length, 0);
  org.setNameUpdateable(true);
  const resumedDispatch = {runInvocationCid, dispatchRequestCid: cid('9')};
  const fresh = await driver.describe({member, ...resumedDispatch, label: 'fresh'});
  const entriesToSend = [{request: requestRows[0]}];
  driver.recheckRequests({entries: entriesToSend, current: fresh});
  const originalTarget = observed[order[0]];
  const readTarget = async (useId: string) => (await driver.observeTargets({
    entries: entriesToSend, current: fresh,
    authorizationForRow: () => ({...org.observe, useId}),
  }))[0];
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
