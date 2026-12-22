import assert from 'node:assert/strict';
import {createClientDispatchCleanup} from './client-dispatch-cleanup.mjs';
import {readFileSync} from 'node:fs';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {parse} from 'acorn';
import {computePhysicalCapacity} from '../connectors/duckdb/node/physical-capacity.mjs';
import {contentCid} from './local-account-config.mjs';
import {duckDBPhysicalTarget} from './duckdb-physical-target.mjs';
import {validInstallationBinding} from './ordinary-source-binding.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {captureSourceAliasConstruction} from './source-alias-construction.mjs';
import {createInstalledRowSourcePreparation} from './installed-row-source-preparation.mjs';
import {createInstalledRowSource} from './installed-row-source.mjs';
const duckdbCapacityRuntime = () => import(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');

test('prepared Source reuses only the exact read decision and rechecks its Account', async () => {
  const runtime = await duckdbCapacityRuntime();
  const owner = runtime.clientNodeSourceReadDecisionNew();
  const tuple = {connection: 'installed', resource: 'source/one', operation: 'read'};
  const key = {boundary: 'preparation', subject_cid: 'source-original', ...tuple};
  const original = {action: 'dispatch', boundary: key.boundary, subjectCid: key.subject_cid, tuple};
  const revoked = new Error('ReadAccountRevoked');
  const steps = [];
  const ports = {
    check_signal: () => steps.push('signal'),
    async authorize() {steps.push('authorize'); return original;},
    assert_account_current(decision) {
      assert.strictEqual(decision, original);
      steps.push('account');
      throw revoked;
    },
    release_settled: () => steps.push('release'),
  };
  assert.strictEqual(await runtime.clientNodeAuthorizeSourceRead(owner, key, ports), original);
  await assert.rejects(runtime.clientNodeAuthorizeSourceRead(owner, key, ports), error => error === revoked);
  await assert.rejects(runtime.clientNodeAuthorizeSourceRead(owner, {...key, resource: 'source/two'}, {
    ...ports,
    async authorize() {steps.push('authorize'); throw undefined;},
  }), error => error === undefined);
  assert.deepEqual(steps, ['signal', 'authorize', 'release', 'signal', 'account', 'signal', 'authorize', 'release']);
});

// Execute the actual Host boundary with explicit nominal service ports. This
// does not supply a native database, Resource admission or physical close ACK.
function visit(node, select) {
  if (node === null || typeof node !== 'object') return;
  select(node);
  for (const child of Object.values(node)) {
    if (Array.isArray(child)) for (const value of child) visit(value, select);
    else if (child && typeof child === 'object') visit(child, select);
  }
}

test('Source reauthorization preserves its original read and refuses foreign, concurrent and retired preparations', async () => {
  // Execute the actual authority-transition boundary with explicit nominal
  // ports. Public recovery separately exercises the real Core and Site.
  const prepared = {}, program = {}, request = {}, run = {}, read = {}, access = {};
  const occurrence = {stage: 0, input: 0, task: 0};
  const original = Object.freeze({checkedOwner: program, requestIdentity: request,
    managedRun: run, originalRead: read, occurrence, effectful: false, access: {}});
  const preparations = new WeakMap([[prepared, original]]), pending = new Set([read]);
  let current = async () => {}, checks = 0;
  const {prepare} = createInstalledRowSourcePreparation({
    preparations, preparingSourceReads: pending, reauthorizingPreparations: new WeakSet(),
    ordinaryRecoveryBinding(value) {assert.equal(value, prepared);},
    moon: {clientProgramInstalledSourceReadCheckCurrent(value) {assert.equal(value, read); checks++; return {$tag: 1};}},
    currentRead(value, selected) {assert.equal(value, prepared); assert.equal(selected, access); return current();},
  });
  const facts = {preparedProgram: program, requestIdentity: request, managedRun: run,
    preparedSource: prepared, sourceAccess: access, occurrence};
  assert.equal(await prepare(facts), prepared);
  const updated = preparations.get(prepared);
  assert.equal(updated.originalRead, read);
  assert.equal(updated.access, access);
  assert.equal(checks, 2, 'the same Core read is current before and after authorization');
  for (const changed of [{preparedSource: {...prepared}}, {preparedProgram: {}},
    {requestIdentity: {}}, {managedRun: {}}, {occurrence: {stage: 1, input: 0, task: 1}}]) {
    await assert.rejects(prepare({...facts, ...changed}), /InstalledSourcePreparationMismatch/);
  }
  const denied = new Error('same authority refusal');
  current = async () => {throw denied;};
  await assert.rejects(prepare(facts), error => error === denied);
  assert.equal(preparations.get(prepared), updated);
  let release;
  current = () => new Promise(resolve => {release = resolve;});
  const awaiting = prepare(facts);
  await assert.rejects(prepare(facts), /InstalledSourcePreparationMismatch/);
  pending.delete(read);
  release();
  await assert.rejects(awaiting, /InstalledSourcePreparationMismatch/);
  assert.equal(preparations.get(prepared), updated, 'retirement cannot revive the original preparation');
});

test('DuckDB quotes its actual pending capture and physical transport without selecting or reading it', async () => {
  const text = readFileSync(new URL('./installed-duckdb-source.mjs', import.meta.url), 'utf8');
  const syntax = parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
  const node = syntax.body.find(node => node.type === 'ExportNamedDeclaration' &&
    node.declaration?.type === 'FunctionDeclaration' && node.declaration.id.name === 'createInstalledDuckDBSource')?.declaration;
  assert(node);
  const AsyncFunction = Object.getPrototypeOf(async function() {}).constructor;
  const requirement = {}, pending = {}, capacity = {}, calls = [];
  const authorization = Object.freeze({close() {assert.equal(this,authorization);calls.push('authorization-close');return true;}});
  const profile = {database: '/never-opened.duckdb', schema: 'main', table: 'four_rows', sourceRef: 'source:rows',
    environmentWire: '{"connector_catalogs":[]}',sourceAccess:{authorization}, transportLimits: {maxRows: 4, maxCells: 4,
      maxTransportBytes: 1024, maxSqlBytes: 4096, maxParameters: 0, maxColumns: 1, memoryBytes: 1048576, threads: 1}};
  const {duckdbNodeCapacityQuote} = await duckdbCapacityRuntime();
  const moon = {duckdbNodeCapacityQuote,
    clientProgramQueryRequirementSourceRef(value) {return value === requirement ? profile.sourceRef : 'source:foreign';},
    clientProgramPrepareDuckDBCaptureCapacity(value, schema, table, ...contracts) {
      assert.strictEqual(value, requirement); assert.equal(schema, 'main'); assert.equal(table, 'four_rows');
      assert.deepEqual(contracts.map(body => JSON.parse(body).version),
        ['actql-query-acquisition-contract/0.1', 'actql-query-process-evidence-contract/0.1']);
      calls.push('pending'); return pending;
    },
    clientProgramInstalledPendingDuckDBCaptureCapacity(value) {assert.strictEqual(value, pending); calls.push('typed-capacity'); return capacity;},
  };
  const create = await new AsyncFunction('loadDuckDBSession', 'readFile', 'checked',
    'computePhysicalCapacity', 'importMetaUrl', 'contentCid', 'duckDBPhysicalTarget',
    text.slice(node.start, node.end).replaceAll('import.meta.url', 'importMetaUrl') + ';return createInstalledDuckDBSource;')(
    async () => {}, readFile, value => value, computePhysicalCapacity, new URL('./installed-duckdb-source.mjs', import.meta.url).href,
    contentCid, duckDBPhysicalTarget);
  const adapter = await create(profile, moon, {root: '/unused', principalId: 'original'});
  const selection = adapter.managedEffectPlanSelection();
  const native = selection.nativeSource;
  assert.deepEqual([native.sourceRef, native.schema, native.table],
    [profile.sourceRef, profile.schema, profile.table]);
  assert(Object.isFrozen(selection)); assert(Object.isFrozen(native)); assert(Object.isFrozen(native.contracts));
  assert.deepEqual(native.contracts.map(body => JSON.parse(body).version),
    ['actql-query-acquisition-contract/0.1', 'actql-query-process-evidence-contract/0.1']);
  assert.equal(Object.hasOwn(selection, 'declaration'), false);
  assert.equal(Object.hasOwn(selection, 'provider'), false);
  assert.deepEqual(calls, [], 'selecting inert native inputs prepares no Query or capture');
  const result = adapter.managedCaptureCapacity(requirement), physical = computePhysicalCapacity(profile.transportLimits, moon);
  assert.deepEqual([selection.transferBytes, selection.executionBytes], [physical.transferBytes, physical.executionBytes]);
  assert.deepEqual(result, {capacity, transferBytes: physical.transferBytes, executionBytes: physical.executionBytes});
  assert.deepEqual(calls, ['pending', 'typed-capacity']);
  assert.throws(() => adapter.managedCaptureCapacity({}), /InstalledSourceProgramMismatch/);
  assert.deepEqual(calls, ['pending', 'typed-capacity']);
  adapter.close();
  assert.deepEqual(calls, ['pending','typed-capacity','authorization-close']);
  assert.throws(() => adapter.managedCaptureCapacity(requirement), /InstalledSourceReaderNotCurrent/);
  assert.throws(() => adapter.managedEffectPlanSelection(), /InstalledSourceReaderNotCurrent/);
});


test('DuckDB bound recovery keeps the original preparation and selected installation', async () => {
  const text = readFileSync(new URL('./installed-duckdb-source.mjs', import.meta.url), 'utf8');
  const syntax = parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
  const node = syntax.body.find(node => node.declaration?.id?.name === 'createInstalledDuckDBSource').declaration;
  const AsyncFunction = Object.getPrototypeOf(async function() {}).constructor;
  const view = `sha256:${'a'.repeat(64)}`, authorization = {close() {return true;}};
  const profile = {database: '/never-opened.duckdb', schema: 'main', table: 'records',
    sourceRef: 'connector://fixture/records#v', sourceAccess: {authorization},
    environmentWire: JSON.stringify({connector_catalogs: [{connector_id: 'fixture',
      source_views: [{contract_cid: view}]}]})};
  const installation = Object.freeze({registration: 'duckdb', revision: 'duckdb/0.1'});
  const parent = {}, preparedProgram = {}, preparedEffect = {}, request = {}, requirement = {}, capacity = {};
  let next, getters = 0, effectGetters = 0, prepares = 0, originalIssue, forwardedCapture, forwardedContracts;
  const moon = {clientProgramInstalledManagedDuckDBCapture(run, program, identity, task) {
    assert.equal(this, moon); assert.equal(run, parent); assert.equal(program, preparedProgram);
    assert.equal(identity, request); assert.equal(task, 1); getters++; return {_0: requirement, _1: capacity};
  }, clientProgramInstalledEffectManagedDuckDBCapture(run, program, identity, task) {
    assert.equal(this, moon); assert.equal(run, parent); assert.equal(program, preparedEffect);
    assert.equal(identity, request); assert.equal(task, 1); effectGetters++;
    if (originalIssue !== undefined) throw originalIssue;
    return {_0: requirement, _1: capacity};
  }};
  const create = await new AsyncFunction('loadDuckDBSession', 'readFile', 'checked',
    'contentCid', 'duckDBPhysicalTarget', 'validInstallationBinding', 'prepareCapturedDuckDBSource',
    'runtimeField', 'importMetaUrl', text.slice(node.start, node.end).replaceAll('import.meta.url', 'importMetaUrl') +
      ';return createInstalledDuckDBSource;')(async () => {}, readFile, value => value,
    contentCid, duckDBPhysicalTarget, validInstallationBinding, async options => {
      prepares++; forwardedCapture = options.originalCapture; forwardedContracts = options.originalContracts; return next;
    }, runtimeField,
    new URL('./installed-duckdb-source.mjs', import.meta.url).href);
  const adapter = await create(profile, moon, {root: '/same-root', principalId: 'same-principal', installation});
  next = Object.freeze({physicalBinding: duckDBPhysicalTarget(profile),
    checkedSource: Object.freeze({sourceRef: profile.sourceRef, sourceViewContractCid: view})});
  const prepared = await adapter.prepare({}), binding = adapter.ordinaryRecoveryBinding(prepared);
  assert.equal(validInstallationBinding(binding), true);
  assert.equal(binding.connectorId, 'fixture');
  assert.equal(binding.connectorRegistration, installation.registration);
  assert.equal(binding.connectorRevision, installation.revision);
  assert.equal(binding.bindingCid, adapter.connectorBindings[0].bindingCid);
  assert.equal(adapter.ordinaryRecoveryBinding(prepared), binding);
  assert.equal(forwardedCapture, undefined);
  const originalContracts = forwardedContracts;
  assert.equal(Object.isFrozen(originalContracts), true);
  assert.deepEqual(originalContracts.map(body => JSON.parse(body).version),
    ['actql-query-acquisition-contract/0.1', 'actql-query-process-evidence-contract/0.1']);
  assert.throws(() => adapter.ordinaryRecoveryBinding({...prepared}), /InstalledSourcePreparationMismatch/);
  await adapter.prepare({preparedProgram, requestIdentity: request, managedRun: parent, occurrence: {task: 1}});
  assert.equal(getters, 1);
  assert.equal(forwardedCapture.requirement, requirement);
  assert.equal(forwardedCapture.capacity, capacity);
  assert.equal(forwardedContracts, originalContracts);
  await adapter.prepare({preparedEffect, requestIdentity: request, managedRun: parent, occurrence: {task: 1}});
  assert.equal(effectGetters, 1); assert.equal(getters, 1);
  assert.equal(forwardedCapture.requirement, requirement);
  assert.equal(forwardedCapture.capacity, capacity);
  assert.equal(forwardedContracts, originalContracts);
  assert.equal(prepares, 3);
  originalIssue = new TypeError('ForeignOriginal');
  await assert.rejects(adapter.prepare({preparedEffect, requestIdentity: request,
    managedRun: parent, occurrence: {task: 1}}), error => error === originalIssue);
  assert.equal(prepares, 3, 'refused original never falls back to a fresh Query or physical preparation');
  await assert.rejects(adapter.prepare({preparedProgram, preparedEffect, requestIdentity: request,
    managedRun: parent, occurrence: {task: 1}}), /InstalledSourcePreparationMismatch/);
  const other = await create(profile, {}, {root: '/same-root', principalId: 'same-principal', installation});
  await assert.rejects(other.prepare({preparedEffect, requestIdentity: request,
    managedRun: parent, occurrence: {task: 1}}), /InstalledSourcePreparationMismatch/);
  assert.equal(prepares, 3);
  assert.throws(() => other.ordinaryRecoveryBinding(prepared), /InstalledSourcePreparationMismatch/);
  adapter.close();
  assert.throws(() => adapter.ordinaryRecoveryBinding(prepared), /InstalledSourceReaderNotCurrent/);
  other.close();
});

// Same actual Host selector as the Pure controls above. The selected Effect
// record carries its original bound Plan getter rather than a Pure check.
// Explicit service ports only; not Resource funding or ordinary acceptance.





test('dispatch retains an unreturned original Source preparation after physical cleanup', () => {
  let returns = 0;
  const entry = {ref: 'original', settled: true, physicalStarted: false,
    sourcePreparations: [{original: 'same unreturned preparation'}],
    retirePreparation() {returns++;}};
  const entries = new Map([['original', entry]]);
  const {retire} = createClientDispatchCleanup({entries, keyOf: ref => ref});
  retire(entry);
  assert.equal(returns, 0);
  assert.equal(entries.get('original'), entry);
  entry.sourcePreparations = undefined;
  retire(entry);
  assert.equal(returns, 1);
  assert.equal(entries.size, 0);
});

test('DuckDB readonly metadata and explicit retained capture keep original bindings without acquisition', async () => {
  const {prepareRetainedCapturedDuckDBSource, capturedDuckDBRequirement, openCapturedDuckDBSource} = await import('./captured-duckdb-source.mjs');
  const text = readFileSync(new URL('./installed-duckdb-source.mjs', import.meta.url), 'utf8');
  const node = parse(text, {ecmaVersion: 'latest', sourceType: 'module'}).body.find(node =>
    node.declaration?.type === 'FunctionDeclaration' && node.declaration.id.name === 'createInstalledDuckDBSource').declaration;
  const program = {}, request = {}, requirement = {}, occurrence = Object.freeze({stage: 3, input: 1, task: 0});
  let requirements = 0, capacities = 0;
  const pendingCapture = {}, captureCapacity = {};
  const profile = {database: '/UNOPENED/readonly.duckdb', schema: 'main', table: 'records', sourceRef: 'source:records',
    environmentWire: JSON.stringify({connector_catalogs: [{connector_id: 'fixture', source_views: [{contract_cid: 'view'}]}]}),
    transportLimits: {maxRows: 4, maxCells: 4, maxTransportBytes: 1024, maxSqlBytes: 4096,
      maxParameters: 0, maxColumns: 1, memoryBytes: 1048576, threads: 1},
    sourceAccess: {sourceRef: 'source:records', connection: 'original', resource: '/UNOPENED/readonly.duckdb',
      authorization: Object.freeze({close() {return true;}, authorize() {assert.fail('No new authorization');}})}};
  const {duckdbNodeCapacityQuote} = await duckdbCapacityRuntime();
  const moon = {duckdbNodeCapacityQuote,
    clientProgramMatchesRequestIdentity: (p, r) => p === program && r === request,
    clientProgramQueryRequirementSourceRef(value) {assert.equal(value, requirement); return profile.sourceRef;},
    clientProgramPrepareDuckDBCaptureCapacity(value, schema, table, ...contracts) {
      assert.equal(value, requirement); assert.deepEqual([schema, table], [profile.schema, profile.table]);
      assert.deepEqual(contracts.map(body => JSON.parse(body).version),
        ['actql-query-acquisition-contract/0.1', 'actql-query-process-evidence-contract/0.1']);
      capacities++; return {$tag: 1, _0: pendingCapture};
    },
    clientProgramInstalledPendingDuckDBCaptureCapacity(value) {
      assert.equal(value, pendingCapture); return captureCapacity;
    },
    clientProgramPrepareLocalQueryRequirement(p, stage, input, registry, values, fragment, ordered, sourceRef) {
      assert.equal(p, program); assert.deepEqual([stage, input], [3, 1]);
      assert.deepEqual([registry, values, fragment, ordered], ['registry', 'values', 'fragment', 'ordered']);
      assert.equal(sourceRef, profile.sourceRef); requirements++; return {$tag: 1, _0: requirement};
    },
    clientProgramQueryRequirementSourceEvidenceFacts: r => {assert.equal(r, requirement); return {$tag: 1, _0: [profile.sourceRef, 'contract', 'schema', 'policy', 'internal', 'view']};},
    clientProgramQueryRequirementCid: () => 'requirement', clientProgramQueryRequirementInputContractCid: () => 'input',
    clientProgramQueryRequirementOutputContractCid: () => 'output',
  };
  const ports = {loadDuckDBSession() {}, readFile, contentCid, duckDBPhysicalTarget,
    validInstallationBinding, prepareRetainedCapturedDuckDBSource, capturedDuckDBRequirement,
    computePhysicalCapacity, checked: value => {assert.equal(value.$tag, 1); return value._0;}};
  const AsyncFunction = Object.getPrototypeOf(async function() {}).constructor;
  const create = await new AsyncFunction(...Object.keys(ports), 'importMetaUrl',
    text.slice(node.start, node.end).replaceAll('import.meta.url', 'importMetaUrl') + ';return createInstalledDuckDBSource;')
    (...Object.values(ports), new URL('./installed-duckdb-source.mjs', import.meta.url).href);
  const adapter = await create(profile, moon, {root: '/UNOPENED/Host', principalId: 'principal',
    installation: {registration: 'fixture', revision: 'original'}});
  const facts = {preparedProgram: program, requestIdentity: request, occurrence,
    registry: 'registry', values: 'values', fragment: 'fragment', ordered: 'ordered'};
  assert.throws(() => adapter.prepareRetained({...facts, requestIdentity: {}}), /InstalledSourcePreparationMismatch/u);
  const prepared = adapter.prepareRetained(facts);
  assert.equal(requirements, 1); assert.equal(prepared.selection, undefined);
  assert.deepEqual(prepared.physicalBinding, duckDBPhysicalTarget(profile));
  assert.deepEqual(prepared.occurrence, occurrence); assert(Object.isFrozen(prepared.physicalPolicy));
  const binding = adapter.ordinaryRecoveryBinding(prepared); assert(validInstallationBinding(binding));
  assert.equal(binding.connectorRevision, 'original');
  assert.throws(() => adapter.ordinaryRecoveryBinding({...prepared}), /InstalledSourcePreparationMismatch/u);
  assert.throws(() => adapter.retainedCapture(prepared), /InstalledSourcePreparationMismatch/u);
  assert.equal(capacities, 0, 'Readonly metadata does not construct a capture capacity');
  assert.throws(() => adapter.prepareRetainedCapture({...facts, requestIdentity: {}}), /InstalledSourcePreparationMismatch/u);
  assert.equal(capacities, 0);
  const restored = adapter.prepareRetainedCapture(facts);
  assert.notEqual(restored, prepared); assert.equal(requirements, 2); assert.equal(capacities, 1);
  assert.deepEqual(adapter.retainedCapture(restored), {requirement, capacity: captureCapacity});
  await assert.rejects(openCapturedDuckDBSource({moon, preparedProgram: program, preparedSource: restored,
    requestIdentity: request, occurrence, registry: 'registry', values: 'values', fragment: 'fragment', ordered: 'ordered',
    database: profile.database, schema: profile.schema, table: profile.table, sourceAccess: profile.sourceAccess,
    transportLimits: profile.transportLimits}), error => error.cause?.message === 'InstalledSourcePreparationMismatch');
  assert.deepEqual(adapter.ordinaryRecoveryBinding(restored), adapter.ordinaryRecoveryBinding(prepared));
  assert.throws(() => adapter.retainedCapture(prepared), /InstalledSourcePreparationMismatch/u);
  adapter.close();
  assert.throws(() => adapter.ordinaryRecoveryBinding(prepared), /InstalledSourceReaderNotCurrent/u);
  assert.throws(() => adapter.prepareRetained(facts), /InstalledSourceReaderNotCurrent/u);
  assert.throws(() => adapter.prepareRetainedCapture(facts), /InstalledSourceReaderNotCurrent/u);
  assert.equal(capacities, 1);
});

const originalSourceRef = 'source:original-table';
const sourcePublicationFields = ['realizationKey','supportsRetainedRelationOutput','connectorRegistration','connectorRevision',
  'environmentWire','connectorBindings','readAuthorization','sourceAccess','sourceReadAccesses',
  'admitsSource','ledgerCapacity','prepare','open','close'];

function openRowSource(options = {}) {
  return createInstalledRowSource({
    moon: {}, declaration: {},
    declared: {views: [{resource: 'records', source_ref: originalSourceRef}]},
    environmentWire: '{}', connectorId: 'fixture', connectorRegistration: 'fixture', connectorRevision: 'fixture/0.1',
    site: {connection: 'fixture:records', issueReadGrant() {assert.fail('No physical read');}, close() {}},
    authorization: {authorize() {assert.fail('No decision in construction');}},
    readOperation: 'read',
    readPages: () => assert.fail('No physical page'),
    physicalTarget: () => assert.fail('No physical target is selected'),
    limits: {maxPages: 3, maxCaptureRows: 16, maxPageBytes: 4194304, maxPageRows: 16},
    ...options,
  });
}

test('common row Source publication retains its readonly metadata and retirement entries', async () => {
  const publicationSurface = Object.freeze([...sourcePublicationFields]);
  const adapter = await openRowSource({publicationSurface});
  try {
    assert.deepEqual(Object.keys(adapter), [...sourcePublicationFields, 'retirePreparedSource', 'prepareRetained']);
    assert.equal(Object.isFrozen(adapter), true);
    assert.deepEqual(publicationSurface, sourcePublicationFields, 'Keep the original provider DATA unchanged');
  } finally {
    await adapter.close();
  }
});

test('common row Source publication retains the original Environment when present', async () => {
  const publicationSurface = Object.freeze([...sourcePublicationFields]);
  const environment = Object.freeze({wire: '{}'});
  const adapter = await openRowSource({publicationSurface, environment, environmentWire: environment.wire});
  try {
    assert.deepEqual(Object.keys(adapter),
      [...sourcePublicationFields, 'retirePreparedSource', 'prepareRetained', 'environmentOriginal']);
    assert.strictEqual(adapter.environmentOriginal, environment);
    assert.deepEqual(publicationSurface, sourcePublicationFields, 'Keep the original provider DATA unchanged');
  } finally {
    await adapter.close();
  }
});

test('DuckDB readonly and held-read preparations share their checked target and policy descriptor', async () => {
  const {prepareRetainedCapturedDuckDBSource, prepareCapturedDuckDBSource,
    capturedDuckDBConfiguration, capturedDuckDBPhysicalCapacity} = await import('./captured-duckdb-source.mjs');
  const program = {}, identity = {}, requirement = {};
  let authorizations = 0;
  const sourceAccess = {sourceRef: 'source:original', connection: 'original', resource: '/UNOPENED/rows.duckdb',
    authorization: {async authorize() {authorizations++; return {action: 'waiting'};}}};
  const {duckdbNodeCapacityQuote} = await duckdbCapacityRuntime();
  const moon = {duckdbNodeCapacityQuote,
    clientProgramMatchesRequestIdentity: (p, r) => p === program && r === identity,
    clientProgramPrepareQueryAcquisition: () => ({$tag: 1, _0: {}}),
    clientProgramPrepareLocalQueryRequirement: () => ({$tag: 1, _0: requirement}),
    clientProgramQueryRequirementSourceEvidenceFacts: () => ({$tag: 1, _0: [sourceAccess.sourceRef, 'contract', 'schema', 'policy', 'internal', 'view']}),
    clientProgramQueryRequirementCid: () => 'requirement', clientProgramQueryRequirementInputContractCid: () => 'input',
    clientProgramQueryRequirementOutputContractCid: () => 'output',
    clientProgramPrepareDuckDBSourceEvidenceContext: () => ({$tag: 1, _0: {}}),
    clientProgramPrepareDuckDBCaptureCapacity: () => ({$tag: 1, _0: {}}),
  };
  const options = {moon, preparedProgram: program, requestIdentity: identity, sourceAccess,
    registry: {}, values: 'values', fragment: 'fragment', ordered: 'ordered',
    database: '/UNOPENED/rows.duckdb', schema: 'main', table: 'records', occurrence: {stage: 0, input: 0, task: 0},
    transportLimits: {maxRows: 4, maxCells: 4, maxTransportBytes: 1024, maxSqlBytes: 4096,
      maxParameters: 0, maxColumns: 1, memoryBytes: 1048576, threads: 1}};
  const retained = prepareRetainedCapturedDuckDBSource(options);
  assert.equal(authorizations, 0);
  assert.throws(() => capturedDuckDBConfiguration(retained), /InstalledSourceSelectionRequired/u);
  assert.throws(() => capturedDuckDBPhysicalCapacity(retained), /InstalledSourcePreparationMismatch/u);
  const original = await prepareCapturedDuckDBSource(options);
  assert.deepEqual(retained, original, 'The same immutable descriptor rules apply to both purposes');
  assert.equal(authorizations, 1, 'Only ordinary held-read preparation observes authorization');
});


test('normal Whole Effect selection borrows the exact prepared policy and keeps legacy and typed refusal', async () => {
  const prepared = {}, declaration = {}, normal = {}, legacy = {}, cause = {};
  const limits = {maxPages: 3, maxCaptureRows: 16, maxPageBytes: 4194304, maxPageRows: 16};
  const calls = [];
  const noRead = () => assert.fail('Plan selection must not open a read');
  const moon = {
    clientProgramInstalledSourceReadCheckCurrent: noRead,
    clientProgramInstalledSourceReadBindProgram: noRead,
    clientProgramInstalledSourceReadBindEffectProgram: noRead,
    clientProgramInstalledSourceReadAttachAcquisition: noRead,
    clientProgramInstalledRowInputPolicy(...args) {calls.push(['legacy', ...args]); return legacy;},
    clientProgramInstalledEffectRowInputPolicy(...args) {
      calls.push(['normal', ...args]);
      return this.refuse ? {$tag: 0, _0: cause} : {$tag: 1, _0: normal};
    },
  };
  const originalReadTransports = Object.freeze({
    [originalSourceRef]: Object.freeze({transferBytes: 23n, executionBytes: 19n}),
  });
  const adapter = await openRowSource({
    moon, declaration, limits, prepareSourceRead: noRead, originalReadTransports,
  });
  try {
    const selected = adapter.managedEffectPlanSelection(Object.freeze({preparedEffect: prepared}), originalSourceRef);
    assert.strictEqual(selected.inputLimits, normal);
    assert.strictEqual(selected.declaration, declaration);
    assert.equal(selected.transferBytes, 23n);
    assert.equal(selected.executionBytes, 19n);
    const regular = adapter.managedEffectPlanSelection();
    assert.strictEqual(regular.inputLimits, legacy);
    assert.equal(regular.transferBytes, 12582912n);
    assert.equal(regular.executionBytes, 4194304n);
    assert.deepEqual(calls, [
      ['normal', 3, 16, 4194304, 400000, 32, 16], ['legacy', 16, 4194304, 400000, 32, 16],
    ]);
    moon.refuse = true;
    assert.throws(() => adapter.managedEffectPlanSelection(Object.freeze({preparedEffect: prepared})),
      error => error.cause === cause);
    let getters = 0;
    const forged = Object.freeze({get preparedEffect() {getters++; return prepared;}});
    assert.throws(() => adapter.managedEffectPlanSelection(forged), {code: 'InstalledSourcePlanConstructorUnavailable'});
    assert.equal(getters, 0);
    assert.throws(() => adapter.managedEffectPlanSelection({preparedEffect: prepared}),
      {code: 'InstalledSourcePlanConstructorUnavailable'});
  } finally {
    await adapter.close();
  }
});
