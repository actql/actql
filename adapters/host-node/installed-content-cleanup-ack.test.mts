// Actual installed Content cleanup composition and real physical Store. The
// portable computation is a finite transport fixture, not public execution.
// Refuse the original Content holding's retirement Write and keep its bytes,
// reservation and managed prefix until the execution's close can finish.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readdir, readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {prepareCombinedWorkspacePublication} from './fixtures/workspace-combined-content-store.fixture.mjs';
import {installNodeContentRun} from './installed-content-run.mjs';
import {selectInstalledSerializationGraph} from './local-model-content-publication.mjs';
import {localOutputLimits} from './local-values-plan.mjs';

type Setup = Parameters<typeof installNodeContentRun>[0];
type Run = ReturnType<typeof installNodeContentRun>;
type Invocation = Parameters<Run>[0];
type Canonical = NonNullable<Invocation['canonical']>;
type Preparation = Parameters<Run['prepareRun']>[0];
type Execution = Parameters<Invocation['retainExecution']>[0];
type Control = Setup['core']['contentGenerationControl'];
type ManagedOriginal = NonNullable<ReturnType<NonNullable<Setup['prepareSerializationManagedRun']>>>;
type FixtureSetup = Omit<Partial<Setup>, 'moon' | 'core' | 'prepareSerializationManagedRun' | 'assertRunCurrent'> & {
  moon: Pick<Setup['moon'], 'clientProgramAcquisitionCount' | 'clientProgramInstalledManagedRunAccounting'> & {
    clientProgramAcquisitionLedger(): unknown;
  };
  core: {
    contentGenerationControl: FixtureControl;
    publicationControl: Pick<Setup['core']['publicationControl'], 'checkedClientSerializationGenerationLimits' |
      'checkClientCompiledRunOwner' | 'prepareNodeGeneratedContent'>;
  };
  assertRunCurrent(): void;
  prepareSerializationManagedRun?: (...args: Parameters<NonNullable<Setup['prepareSerializationManagedRun']>>) =>
    Omit<ManagedOriginal, 'runtime' | 'prepared' | 'request'>;
};
// The fixture stops at Content persistence, before Result publication.
type FixtureControl = Pick<Control, 'workspaceCapacity' | 'requestPrefixCapacity' | 'prefixCapacity' |
  'startRequestPrefix' | 'cleanupRequestPrefix' | 'prefixWork' | 'prepare' | 'encoder' |
  'bindInput' | 'writeInput' | 'inputCancel' | 'inputIdentityStart' | 'inputIdentityFinish' | 'retireNodeContent'> & {
  prefixAdvance(): Pick<ReturnType<Control['prefixAdvance']>, 'work' | 'stopped' | 'output'>;
  prefixCancel(): void;
  inputIdentityAdvance(): Pick<ReturnType<Control['inputIdentityAdvance']>, 'work' | 'ready'>;
  inputIdentityCancel(): void;
};

const cid = (value: string) => `sha256:${createHash('sha256').update(value).digest('hex')}`;

test('installed Content cleanup retains the original holding until its retirement Write succeeds', async t => {
  const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
    prefix: 'content-cleanup-ack-', label: 'installed Content prepared release ACK'});
  const bytes = 'id\n';
  const contentCid = cid(bytes);
  const authorityScopeCid = cid('independent scope');
  const root = join(scratch.path, 'host');
  const dbPath = join(root, 'state', 'client.sqlite3');
  const retireFailure = new Error('Content retirement Write refused');
  let refuseRetirement = true, retiring = false, retireRefusals = 0;
  const realExec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (retiring && refuseRetirement && sql === 'BEGIN IMMEDIATE' && this.location('main') === dbPath) {
      retireRefusals++;
      throw retireFailure;
    }
    return Reflect.apply(realExec, this, [sql]);
  });
  const {journal, openPublisher} = prepareCombinedWorkspacePublication({directory: root,
    capacityBytes: 2 * localOutputLimits.maxWireBytes, maxObjectBytes: localOutputLimits.maxWireBytes,
    maxObjects: 16, maxContractNodes: 256, maxContractDepth: 32});
  const publisher = await openPublisher();
  const results = join(root, 'results');
  const before = await readdir(results);
  const usage = () => publisher.database.store.read(rows => rows.namespaceUsage('publication_payload'));
  const beforeUsage = usage();
  const {createGeneratedContentFixture, generatedContentFixtureControl} =
    await import(new URL('./fixtures/generated-content.fixture.mjs', import.meta.url).href);
  const generated = await createGeneratedContentFixture(t);
  await generated.physical.prepared.release();
  const runtime = runtimeCore(moon);
  const actual: Control = generatedContentFixtureControl;
  const preparedProgram = generated.prepared as Preparation['preparedProgram'];
  const graph = selectInstalledSerializationGraph({moon, control: runtime.publicationControl, preparedProgram});
  const compiled = runtime.publicationControl.prepareCheckedClientCompiledRun(preparedProgram, 'serialization',
    {executionContextCid: cid('execution context'), hostPolicyCid: cid('host policy'),
      expiresAt: '2026-10-14T00:00:00.000Z'}, graph);
  const definition = runtime.publicationControl.defineCheckedClientCompiledRun(compiled, {namespaceId: 'fixture',
    runId: 'combined-content-cleanup', createdAt: '2026-10-13T00:00:00.000Z', validUntil: '2026-10-14T00:00:00.000Z'});
  const originalFailure = new Error('Content persistence stopped before publication');
  let holding: object | undefined, execution: Execution | undefined;
  let starts = 0, contentWrites = 0, releaseCalls = 0, stops = 0, prefixWork = 0n;
  let ledgerPreparations = 0, managedPreparations = 0;
  const request = {}, managed = {value: {}, serialization: {}, closed: false};
  const selectedWorkspace = Object.freeze({retainedBytes: 1n, executionBytes: 1n});
  const ledger = Object.freeze({fixture: 'original Pure acquisition ledger'});
  t.after(async () => {
    refuseRetirement = false;
    if (execution?.cleanupPending()) assert.equal(await execution.close(), true);
    assert.equal((await journal.closeValuesJournal()).pending, false);
    assert.equal((await journal.close()).pending, false);
  });
  const control: FixtureControl = {
    workspaceCapacity: () => ({retainedBytes: 1n, executionBytes: 1n}),
    prefixCapacity() {assert.fail('Do not rebuild the selected Request provider');},
    requestPrefixCapacity: value => {assert.equal(value, managed.serialization);return {retainedBytes: 1n, executionBytes: 1n};},
    startRequestPrefix(value, program, selected) {
      assert.equal(value, managed.value);assert.equal(program, preparedProgram);assert.equal(selected, managed.serialization);
      starts++; return Object.freeze({fixture: 'original prefix'});
    },
    prefixWork: () => prefixWork,
    prefixAdvance() { prefixWork++; return {work: 1n, stopped: false, output: {fixture: 'completed output'}}; },
    prefixCancel() {},
    cleanupRequestPrefix(value, selected) {assert.equal(value, managed.value);assert.equal(selected, managed.serialization);stops++; return true;},
    prepare: () => ({fixture: 'serialization barrier'}),
    encoder: () => actual.encoder(generated.barrier, {maxRows: 10, maxBytes: 32, maxValueNodes: 100,
      maxValueDepth: 8, maxFrames: 20}),
    bindInput: (_barrier, _prefix, encoder) => generated.bindInput(encoder),
    async writeInput(input, allowance, chargeWork, signal, destination) {
      assert('holding' in destination);
      assert.strictEqual(destination.holding, holding);
      contentWrites++;
      const written = await actual.writeInput(input, allowance, chargeWork, signal, destination);
      assert.equal(written.contentCid, contentCid);
      assert.equal(written.sizeBytes, Buffer.byteLength(bytes));
      throw originalFailure;
    },
    inputCancel() {},
    inputIdentityStart: () => ({fixture: 'identity cursor'}),
    inputIdentityAdvance: () => ({work: 1n, ready: true}),
    inputIdentityFinish: () => ({fixture: 'input evidence'}),
    inputIdentityCancel() {},
    retireNodeContent(original) {
      assert.strictEqual(original, holding);
      releaseCalls++;
      retiring = true;
      try { actual.retireNodeContent(original); }
      finally { retiring = false; }
    },
  };
  const publications: FixtureSetup['core']['publicationControl'] = {
    checkedClientSerializationGenerationLimits(value, graph) {
      assert.equal(value, compiled); assert.strictEqual(graph, plan.serializationGraph);
      return {maxRows: localOutputLimits.maxRows, maxBytes: localOutputLimits.maxWireBytes};
    },
    checkClientCompiledRunOwner(run, prepared) {
      assert.equal(run, compiled); assert.equal(prepared, preparedProgram);
    },
    prepareNodeGeneratedContent(storage, original, runDefinition, encoder) {
      assert.strictEqual(storage, publisher.generatedContentStorage);
      assert.strictEqual(original, compiled);
      assert.strictEqual(runDefinition, definition);
      holding = runtime.publicationControl.prepareNodeGeneratedContent(storage, original, runDefinition, encoder);
      return holding;
    },
  };
  const run = installNodeContentRun({
    moon: {clientProgramAcquisitionLedger: () => {ledgerPreparations++; return {$tag: 1, _0: ledger};},
      clientProgramAcquisitionCount: () => 0,
      clientProgramInstalledManagedRunAccounting: owner => {assert.equal(owner, managed.value); return {$tag: 1, _0: Array(13).fill(0n)};}},
    core: {contentGenerationControl: control, publicationControl: publications},
    registry: '{}', values: '{}', fragment: undefined, ordered: undefined,
    namespaceId: 'fixture', authorityScopeCid, storeAuthorityCid: publisher.view.storeAuthorityCid,
    ownerPrincipal: 'fixture', now: () => '2026-10-13T00:00:00.000Z', authorize: () => true,
    retainPreparation(p,original){assert.equal(p,preparedProgram);original.inputHolder={};},
    prepareSerializationOutputDemand(program, compilation, selection, generation, _reference, _contract, output, identitySlots) {
      assert.strictEqual(program, preparedProgram);
      assert.strictEqual(compilation, compiled);
      assert.strictEqual(selection, plan.serializationGraph);
      assert.strictEqual(output, localOutputLimits);
      return {generationLimits: generation, outputLimits: output, identitySlots, workspace: selectedWorkspace};
    },
    prepareSerializationManagedRun(program, identity, selected, _limits, workspace) {
      assert.strictEqual(program, preparedProgram);
      assert.strictEqual(identity, request);
      assert.strictEqual(selected, plan);
      assert.strictEqual(workspace, selectedWorkspace);
      managedPreparations++;
      return managed;
    },
    preparedRunRequired: true, assertRunCurrent: () => assert.equal(publisher.view.status().closed, false),
  } satisfies FixtureSetup as unknown as Setup);
  // The original Run is checked and the fixture stops before its publication inputs are consumed.
  const plan = Object.freeze({kind: 'serialization', compiled,
    runDefinition: definition, serializationGraph: graph}) as unknown as Preparation['plan'];
  const canonical = Object.freeze({view: publisher.view, storage: publisher.generatedContentStorage,
    complete: () => assert.fail('Stopped Content cannot be published'),
    confirm(key: Parameters<Canonical['confirm']>[0]) {
      assert.deepEqual(key, {namespaceId: 'fixture', authorityScopeCid, runDefinitionCid: definition.identity});
      return undefined;
    }, retention: {} as Canonical['retention']}) satisfies Canonical;
  await assert.rejects(run({preparedProgram, plan, canonical, principalId: 'fixture',
    retainExecution() {assert.fail('Unprepared Run cannot acquire cleanup custody');}}),
  {message: 'InstalledContentRunPreparationUnavailable'});
  assert.equal(ledgerPreparations, 0);
  assert.equal(starts, 0);
  run.prepareRun({preparedProgram, plan, request});
  run.prepareRun({preparedProgram, plan, request});
  assert.equal(ledgerPreparations, 0, 'terminal Content cannot create a scalar Ledger');
  assert.equal(managedPreparations, 1, 'one original Request preparation before dispatch');
  assert.throws(() => run.prepareRun({preparedProgram, plan: {...plan}, request}),
    {message: 'ForeignInstalledContentRun'});
  await assert.rejects(run({preparedProgram, plan,
    canonical, principalId: 'fixture', retainExecution: value => { execution = value; }}),
  error => error === originalFailure);
  assert.throws(() => run.prepareRun({preparedProgram, plan, request}), {message: 'ForeignInstalledContentRun'});
  assert(execution);
  const paths = (await readdir(results)).filter(name => !before.includes(name));
  assert.equal(paths.length, 1);
  const staged = join(results, paths[0]!);
  assert.deepEqual(await readFile(staged), Buffer.from(bytes));
  const held = usage();
  assert.equal(held?.reservations, 1n);
  assert.equal(held?.objects, 1n);
  await assert.rejects(execution.close(), error => error instanceof Error && error.cause === retireFailure);
  assert.equal(retireRefusals, 1);
  assert.equal(execution.cleanupPending(), true);
  assert.equal(stops, 0, 'do not settle prefix custody before physical child ACK');
  assert.deepEqual(usage(), held);
  assert.deepEqual(await readFile(staged), Buffer.from(bytes));
  await assert.rejects(execution.cleanup(), error => error instanceof Error && error.cause === retireFailure);
  assert.equal(retireRefusals, 2);
  assert.equal(stops, 0);
  assert.deepEqual(usage(), held);
  assert.deepEqual(await readFile(staged), Buffer.from(bytes));
  assert.equal(releaseCalls, 2, 'retry the same original handle, not generation');
  refuseRetirement = false;
  const first = execution.cleanup();
  assert.equal(execution.close(), first, 'existing cleanup remains single-flight');
  assert.equal(await first, true);
  assert.equal(execution.cleanupPending(), false);
  assert.equal(releaseCalls, 3);
  assert.equal(stops, 1);
  assert.equal(await execution.cleanup(), true);
  assert.equal(releaseCalls, 3, 'confirmed cleanup never releases twice');
  assert.equal(starts, 1);
  assert.equal(ledgerPreparations, 0);
  assert.equal(managedPreparations, 1);
  assert.equal(contentWrites, 1, 'cleanup retry never writes the Content again');
  assert.deepEqual(usage(), beforeUsage);
  await assert.rejects(readFile(staged), {code: 'ENOENT'});
  assert.equal((await journal.closeValuesJournal()).pending, false);
  assert.equal((await journal.close()).pending, false);
  scratch.passed();
});
