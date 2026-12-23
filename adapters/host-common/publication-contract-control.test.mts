import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import type {completedPublicationCapacity} from './publication-capacity.mjs';
import type {ManagedFailure} from './managed-failure.mjs';
import {readFile} from 'node:fs/promises';
import {parse} from 'acorn';
import {runtimeCore} from './runtime-core.mjs';
import type {NodeEffectRunPublication} from '../host-node/effect-run-completion.mjs';
import {checked} from './runtime-result.mjs';
import {publishCompletedEffectFreeRun} from
  './completed-run-publication.mjs';
import {prepareCompletedEffectFreeRunPublication} from
  './run-publication-preflight.mjs';
import {deliverPublishedResult} from './result-delivery-store.mjs';

const moon = await import(process.env.ACTQL_TEST_COMMON_RUNTIME ?? new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href);

const completeEffectPublication: NodeEffectRunPublication = moon.clientCompleteEffectRunPublication;

type Control = ReturnType<typeof runtimeCore>['publicationControl'];
type Contract = ReturnType<Control['seal']>;
type CompletedPublication = Parameters<typeof publishCompletedEffectFreeRun>[0];
type Delivery = Parameters<typeof deliverPublishedResult>[0];
type PublicationFailure = ManagedFailure & {outcome?: string; publicationState?: string};
type ConstructionArgs = Parameters<Control['beginEffectfulPublicationConstruction']>[2];

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const limits = Object.freeze({
  maxWireBytes: 64 * 1024,
  maxNodes: 4096,
  maxDepth: 64,
});

test('publication metadata is bounded by its original Read before token-array construction', () => {
  const owner = {}, primary = new Error('original Read unavailable');
  let refused = false, entered = 0, limitsRead = 0;
  const observed = Object.freeze({...moon,
    clientProgramInstalledEffectCapturePublicationInputLimit(actual: object) {
      assert.strictEqual(actual, owner); limitsRead++;
      if (refused) throw primary;
      return {$tag:1, _0:16};
    },
    clientProgramBeginInstalledEffectCapturePublication() {entered++; assert.fail('No metadata before funding');},
  });
  const control = runtimeCore(observed).publicationControl;
  const oversized = new Array(17);
  Object.defineProperty(oversized, 0, {get() {assert.fail('Do not flatten an unfunded list');}});
  const chain = {definitions:oversized, artifacts:[], derivations:[], orderings:[], retentions:[], durableBindings:[]};
  const receiptWires = {setWire:'{}', memberWires:[] as string[]};
  // Oversized metadata must be refused before the remaining inputs are read.
  const args = [chain, {}, receiptWires, limits] as unknown as ConstructionArgs;
  assert.throws(() => control.beginEffectfulPublicationConstruction(owner, true, args, []),
    {name:'RangeError', message:'EffectfulPublicationMetadataLimit'});
  chain.definitions = [];
  receiptWires.memberWires = oversized;
  assert.throws(() => control.beginEffectfulPublicationConstruction(owner, true, args, []),
    {name:'RangeError', message:'EffectfulPublicationMetadataLimit'});
  receiptWires.memberWires = new Array(5);
  const additional = new Array(7);
  Object.defineProperty(additional, 0, {get() {assert.fail('The aggregate metadata must be funded');}});
  assert.throws(() => control.beginEffectfulPublicationConstruction(owner, true, args, additional),
    {name:'RangeError', message:'EffectfulPublicationMetadataLimit'});
  refused = true;
  assert.throws(() => control.beginEffectfulPublicationConstruction(owner, true, args, []), error => error === primary);
  assert.equal(limitsRead, 4); assert.equal(entered, 0);
});

test('publication originals preserve owner identity and captured issuance bounds', () => {
  const control = runtimeCore(moon).publicationControl;
  const selected = {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64};
  const original = control.seal('run_invocation', JSON.stringify({
    version: 'actql-run-invocation/0.1', invocation_template_cid: cid('1'),
    observation_set_cid: cid('2'),
  }), selected);
  selected.maxWireBytes = selected.maxNodes = selected.maxDepth = 1;
  assert.equal(control.admitOriginal(original, limits), original);
  assert.equal(control.admitOriginal(original, {...limits, maxNodes: original.wire.length}), original);
  assert.equal(control.admitOriginal(original, {...limits, maxNodes: 1}), undefined);
  assert.equal(control.admitOriginal(original, {...limits, maxDepth: 1}), undefined);
  assert.equal(control.admitOriginal(original, {...limits,
    maxWireBytes: Buffer.byteLength(original.wire, 'utf8') - 1}), undefined);
  assert.equal(control.admitOriginal(Object.freeze({...original}), limits), undefined);
  const foreign = runtimeCore(Object.freeze({...moon})).publicationControl;
  assert.equal(foreign.admitOriginal(original, limits), undefined);
  const admitted = control.admit(original.name, original.wire, limits);
  assert.equal(control.admitOriginal(admitted, limits), admitted);
  const {run, invoked} = admittedRun(control, cid('6'));
  assert.equal(control.admitOriginal(run, limits), run, 'actual Run issuer retains its checked bounds');
  assert.equal(control.admitOriginal(invoked, limits), invoked, 'actual Invocation issuer retains its checked bounds');
});

test('publication persister retains legacy receivers and waits for the selected group outcome', async () => {
  const source = await readFile(new URL('./run-publication.mjs', import.meta.url), 'utf8');
  const declaration = parse(source, {sourceType: 'module', ecmaVersion: 'latest'}).body
    .find(node => node.type === 'FunctionDeclaration' && node.id?.name === 'persistContracts');
  assert.ok(declaration);
  // Execute this exact private adapter function, not a second publication
  // implementation. The real Common/Store integration is checked below.
  const persist = Function('return ('+source.slice(declaration!.start, declaration!.end)+')')();
  const first = Object.freeze({identity: cid('1'), name: 'first', wire: 'first-body'});
  const second = Object.freeze({identity: cid('2'), name: 'second', wire: 'second-body'});
  const calls: [string, string][] = [];
  const legacy = {async putPublicationContract(name: string, wire: string) {
    assert.equal(this, legacy);calls.push([name, wire]);
  }};
  await persist(legacy, [first, second, first]);
  assert.deepEqual(calls, [['first', 'first-body'], ['second', 'second-body']]);
  const gate = Promise.withResolvers<void>();let batches = 0, settled = false;
  const grouped = {putPublicationContract() {throw new Error('NoIndividualFallback');},
    async putPublicationContracts(contracts: readonly Pick<Contract, 'name' | 'wire'>[]) {
      assert.equal(this, grouped);batches++;
      assert.equal(Object.isFrozen(contracts), true);
      assert(contracts.every(Object.isFrozen));
      assert.deepEqual(contracts, [{name: 'first', wire: 'first-body'}, {name: 'second', wire: 'second-body'}]);
      await gate.promise;
    }};
  const pending = persist(grouped, [first, second, first]).then(() => {settled = true;});
  await Promise.resolve();assert.equal(settled, false);assert.equal(batches, 1);
  gate.resolve();await pending;
  const original = new Error('OriginalGroupFailure');
  grouped.putPublicationContracts = async () => {throw original;};
  await assert.rejects(persist(grouped, [first]), error => error === original);
  await persist({putPublicationContracts() {throw new Error('EmptyGroupDoesNoWork');}}, []);
  const owned = {putPublicationContracts() {throw new Error('NoRawFallback');},
    async putOriginalPublicationContracts(contracts: readonly Pick<Contract, 'name' | 'wire' | 'identity'>[]) {
      assert.equal(this, owned);
      assert.equal(Object.isFrozen(contracts), true);
      assert.equal(contracts[0], first);
      assert.equal(contracts[1], second);
      assert.equal(contracts.length, 2);
      throw original;
    }};
  await assert.rejects(persist(owned, [first, second, first]), error => error === original);
});

test('generated publication owner crosses the JS bridge as named actions', () => {
  const core = runtimeCore(moon);
  const control = core.publicationControl;
  assert.equal(control.publicationSetupAction(false, false, false, false,
    false, false, false), 'check_existing_commit');
  assert.equal(control.publicationAttemptAction(undefined, false, false),
    'append_preparing');
  assert.equal(control.publicationCancellationAction(undefined), 'rethrow');
  assert.equal(control.committedPublicationFinalizationAction(undefined),
    'invalid');
  assert.equal(control.publicationCommitFailureAction(false, false, false,
    false), 'reconcile_commit');
  assert.equal(control.publicationUnknownRetryAction(false, false, false,
    false), 'reconcile');
  assert.equal(control.publicationPreparedReleaseAction(-1, 0, false, false,
    false), 'finished');
  assert.equal(control.publicationCleanupOwnerAction(0, 0, false, false,
    false, false), 'finished');
  assert.equal(core.outputExportControl.payloadFailureAction(false, false,
    false, false, false, false, false, false), 'finished');
});

const publicationOutputLimits = Object.freeze({
  maxResultFields: 10,
  maxResultMappingWork: 100,
  maxResultOrderWork: 100,
  maxResultWorkspaceEntries: 10,
  maxRows: 100,
  maxValueNodes: 1000,
  maxValueTextBytes: 4096,
  maxValueDepth: 10,
  maxValueWork: 8192,
  maxWireBytes: 4096,
  maxWireNodes: 1000,
  maxWireDepth: 10,
  maxColumns: 10,
  maxOrderWork: 1000,
  maxLogicalWireBytes: 8192,
  maxLogicalWireNodes: 1003,
  maxLogicalWireDepth: 12,
  maxSchemaFields: 10,
  maxSchemaBytes: 4096,
  maxSchemaNodes: 100,
  maxSchemaDepth: 10,
  maxBatchBytes: 1024,
});
const canonical = (value: unknown): unknown => Array.isArray(value)
  ? value.map(canonical)
  : value !== null && typeof value === 'object'
    ? Object.fromEntries(Object.keys(value).sort()
      .map(key => [key, canonical((value as Record<string, unknown>)[key])]))
    : value;
const canonicalCid = (value: unknown) => `sha256:${createHash('sha256')
  .update(JSON.stringify(canonical(value))).digest('hex')}`;

function invocation(control: Control) {
  return control.seal('run_invocation', JSON.stringify({
    version: 'actql-run-invocation/0.1',
    invocation_template_cid: cid('1'),
    observation_set_cid: cid('2'),
  }), limits);
}

function admittedRun(control: Control, programDefinitionCid: string) {
  const template = control.sealRunEvidence(
    'bound_invocation_template',
    JSON.stringify({
      version: 'actql-bound-invocation-template/0.1',
      program_definition_cid: programDefinitionCid,
      parameter_values_cid: cid('2'),
      invocation_bindings_cid: cid('3'),
      check_environment_cid: cid('4'),
      grammar_manifest_cid: cid('5'),
      required_profile_contracts: [],
      barrier_contract_manifest_cid: cid('6'),
      source_evidence: 'unbound',
    }),
    limits,
  );
  const compiledPlan = control.seal('compiled_plan', JSON.stringify({
    version: 'actql-compiled-plan/0.1',
    compiler_version: 'compiler-0.1',
    aoa_ir_version: 'aoa-ir-0.1',
    executable_plan_cid: cid('0'),
    program_definition_cid: programDefinitionCid,
    program_semantics_cid: cid('a'),
    aoa_contract_cid: cid('b'),
    aoa_logical_cid: cid('c'),
  }), limits);
  const prepared = control.sealRunEvidence(
    'prepared_invocation',
    JSON.stringify({
      version: 'actql-prepared-invocation/0.1',
      invocation_template_cid: template.identity,
      compiled_plan_cid: compiledPlan.identity,
      execution_context_cid: cid('8'),
      host_policy_cid: cid('9'),
      policy_decision: 'allow',
      expires_at: '2026-09-18T03:00:00.000Z',
    }),
    limits,
  );
  const authorization = control.sealRunEvidence(
    'run_authorization',
    JSON.stringify({
      version: 'actql-run-authorization/0.1',
      prepared_invocation_cid: prepared.identity,
      execution_context_cid: cid('8'),
      host_policy_cid: cid('9'),
      decision: 'allowed',
    }),
    limits,
  );
  const admission = control.admitRunPublication(
    template,
    prepared,
    authorization,
    compiledPlan,
  );
  const run = control.issueRunDefinition(admission, {
    scopeId: 'scope',
    runId: 'run',
    inputArtifactSetCid: cid('a'),
    createdAt: '2026-09-18T00:00:00.000Z',
    validUntil: '2026-09-18T02:00:00.000Z',
  }, limits);
  const observation = control.sealRunEvidence(
    'observation_set',
    JSON.stringify({
      version: 'actql-observation-set/0.1',
      invocation_template_cid: template.identity,
      source_evidence_cids: [],
      captured_input_artifact_cids: [],
      consistency: 'no_external_sources',
      capture_started_at: null,
      capture_completed_at: null,
      replayability: {
        materialized: false,
        availability_evidence_cids: [],
      },
      data_policy_cid: cid('a'),
    }),
    limits,
  );
  return Object.freeze({
    admission,
    run,
    observation,
    invoked: control.issueRunInvocation(template, observation, limits),
  });
}

test('Checkpoint lifetime projects only the same original admitted Run without renewal', () => {
  const control = runtimeCore(moon).publicationControl;
  const {run, invoked} = admittedRun(control, cid('6'));
  const lifetime = control.runDefinitionLifetime(run, run.identity);
  assert.deepEqual(lifetime, {createdAt: '2026-09-18T00:00:00.000Z',
    validUntil: '2026-09-18T02:00:00.000Z'});
  assert.equal(Object.isFrozen(lifetime), true);
  assert.throws(() => control.runDefinitionLifetime(run, cid('f')));
  assert.throws(() => control.runDefinitionLifetime(invoked, invoked.identity));
  assert.throws(() => control.runDefinitionLifetime({...run}, run.identity),
    /Foreign publication contract/u);
  assert.deepEqual(control.runDefinitionLifetime(run, run.identity), lifetime);
});

function deliveryRoot(control: Control) {
  const artifact = control.seal('result_artifact', JSON.stringify({
    version: 'actql-result-artifact/0.1',
    result_definition_cid: cid('1'),
    invocation_cid: cid('2'),
    logical_result_cid: cid('3'),
    result_schema_cid: cid('4'),
    ordering_evidence_cid: cid('5'),
    actual_row_count: 1,
    actual_completeness: 'complete',
    effective_data_policy_cid: cid('6'),
    effective_retention_policy_cid: cid('7'),
    provenance_evidence_cids: [cid('8')],
  }), limits);
  const manifest = control.seal('result_manifest', JSON.stringify({
    version: 'actql-result-manifest/0.1',
    run_definition_cid: cid('9'),
    invocation_cid: cid('2'),
    results: {answer: JSON.parse(artifact.wire)},
  }), limits);
  const index = control.seal('public_index_entry', JSON.stringify({
    version: 'actql-public-index-entry/0.1',
    namespace_id: 'namespace',
    authority_scope_cid: cid('a'),
    run_definition_cid: cid('9'),
    invocation_cid: cid('2'),
    result_manifest_cid: manifest.identity,
    run_receipt_cid: cid('b'),
    captured_run_cid: cid('c'),
    durable_result_binding_cids: [cid('d')],
    publication_request_cid: cid('e'),
    publication_attempt_cid: cid('f'),
    committed_at: '2026-09-18T00:00:00.000Z',
  }), limits);
  return {artifact, manifest, index};
}

test('installed publication control uses the portable contract owner', () => {
  const control = runtimeCore(moon).publicationControl;
  const sealed = invocation(control);
  assert.deepEqual(sealed, {
    name: 'run_invocation',
    identityField: 'invocation_cid',
    identity:
      'sha256:49e5afcdeaf57b77db072d5db04ce83fcaf25b6eee8f5d33ae9606fb504ded18',
    wire: '{"invocation_cid":"sha256:' +
      '49e5afcdeaf57b77db072d5db04ce83fcaf25b6eee8f5d33ae9606fb504ded18' +
      '","invocation_template_cid":"' + cid('1') +
      '","observation_set_cid":"' + cid('2') +
      '","version":"actql-run-invocation/0.1"}',
  });
  assert.deepEqual(
    control.admit('run_invocation', sealed.wire, limits),
    sealed,
  );
  assert.throws(
    () => control.recordAllowsCommit(Object.freeze({...sealed})),
    /Foreign publication contract/u,
  );
});

test('portable delivery owner binds grants attempts and receipts', () => {
  const control = runtimeCore(moon).publicationControl;
  const {artifact, manifest, index} = deliveryRoot(control);
  assert.equal(
    control.resultSerializationContractCid('json', limits),
    // Fixed profile preimage from portability/corpus/typed-json-literals.json.
    canonicalCid({
      json_value_wire_contract_cid:
        'sha256:8ce92036074141bdc4b39436fe2460c7d1460810af1c345b45c6fc102b36791b',
      version: 'actql-json/0.1',
    }),
  );
  const grant = control.issueResultReadGrant(index, manifest, {
    resultNames: ['answer'],
    formats: ['json', 'jsonl', 'csv'],
    principalId: 'principal',
    purpose: 'download',
    dataCeilingCid: cid('1'),
    maxBytes: 4096,
    maxUses: 2,
    expiresAt: '2026-09-19T00:00:00.000Z',
    authorizationContextCid: cid('2'),
    egressAdmissionCid: cid('3'),
  }, limits);
  assert.deepEqual(JSON.parse(grant.wire).results, [{
    result_artifact_cid: artifact.identity,
    result_name: 'answer',
  }]);
  const attempt = control.issueDeliveryAttempt(
    index,
    manifest,
    grant,
    {
      resultName: 'answer',
      format: 'json',
      attemptId: 'attempt-1',
      requestedAt: '2026-09-18T01:00:00.000Z',
    },
    limits,
  );
  const streaming = control.issueDeliveryRecord(attempt, undefined, {
    state: 'streaming',
    confirmedByteCount: 0,
    exposure: 'exact',
    possibleUnconfirmedMaxBytes: undefined,
    deliveredSha256: undefined,
    receipt: undefined,
    failureCid: undefined,
    observedAt: '2026-09-18T01:00:00.000Z',
    cleanupOwnerCids: [],
  }, limits);
  const receipt = control.issueResultDeliveryReceipt(
    index,
    manifest,
    grant,
    attempt,
    {byteCount: 2, sha256: '0'.repeat(64)},
    limits,
  );
  const succeeded = control.issueDeliveryRecord(attempt, streaming, {
    state: 'succeeded',
    confirmedByteCount: 2,
    exposure: 'exact',
    possibleUnconfirmedMaxBytes: undefined,
    deliveredSha256: '0'.repeat(64),
    receipt,
    failureCid: undefined,
    observedAt: '2026-09-18T01:00:01.000Z',
    cleanupOwnerCids: [],
  }, limits);
  assert.equal(
    JSON.parse(succeeded.wire).result_delivery_receipt_cid,
    receipt.identity,
  );
});

test('portable delivery serializer owns the three canonical formats', () => {
  const control = runtimeCore(moon).publicationControl;
  const schema = JSON.stringify({
    amount: {nullable: false, precision: 4, scale: 2, type: 'decimal'},
    enabled: {nullable: false, type: 'boolean'},
    meta: {
      additional_properties: false,
      fields: {k: {nullable: false, type: 'string'}},
      nullable: false,
      type: 'object',
    },
    missing: {nullable: true, type: 'number'},
    name: {nullable: false, type: 'string'},
    score: {nullable: false, type: 'number'},
  });
  const fields = ['name', 'score', 'amount', 'enabled', 'missing', 'meta'];
  const row = JSON.stringify({
    amount: '2.30',
    enabled: false,
    meta: {k: 'é'},
    missing: null,
    name: 'x,"y',
    score: 1.5,
  });
  const expected =
    '{"name":"x,\\"y","score":1.5,"amount":"2.30",' +
    '"enabled":false,"missing":null,"meta":{"k":"é"}}';

  const serialize = (format: Delivery['format']) => {
    const serializer = control.prepareResultDeliverySerializer(
      format,
      schema,
      fields,
      limits,
    );
    return Buffer.concat([
      control.beginResultDelivery(serializer),
      control.nextResultDeliveryRow(serializer, row),
      control.finishResultDelivery(serializer),
    ]).toString('utf8');
  };

  assert.equal(serialize('json'), `[${expected}]`);
  assert.equal(serialize('jsonl'), `${expected}\n`);
  assert.equal(
    serialize('csv'),
    '"name","score","amount","enabled","missing","meta"\n' +
      '"x,""y",1.5,2.30,false,\\N,"{""k"":""é""}"\n',
  );
});

test('portable evidence owner issues Invocation after exact capture', () => {
  const control = runtimeCore(moon).publicationControl;
  const template = control.sealRunEvidence(
    'bound_invocation_template',
    JSON.stringify({
      version: 'actql-bound-invocation-template/0.1',
      program_definition_cid: cid('1'),
      parameter_values_cid: cid('2'),
      invocation_bindings_cid: cid('3'),
      check_environment_cid: cid('4'),
      grammar_manifest_cid: cid('5'),
      required_profile_contracts: [],
      barrier_contract_manifest_cid: cid('6'),
      source_evidence: 'unbound',
    }),
    limits,
  );
  const observation = control.sealRunEvidence(
    'observation_set',
    JSON.stringify({
      version: 'actql-observation-set/0.1',
      invocation_template_cid: template.identity,
      source_evidence_cids: [],
      captured_input_artifact_cids: [],
      consistency: 'no_external_sources',
      capture_started_at: null,
      capture_completed_at: null,
      replayability: {
        materialized: false,
        availability_evidence_cids: [],
      },
      data_policy_cid: cid('7'),
    }),
    limits,
  );
  assert.deepEqual(
    control.admitRunEvidence(template.name, template.wire, limits),
    template,
  );
  const issued = control.issueRunInvocation(template, observation, limits);
  assert.deepEqual(JSON.parse(issued.wire), {
    invocation_cid: issued.identity,
    invocation_template_cid: template.identity,
    observation_set_cid: observation.identity,
    version: 'actql-run-invocation/0.1',
  });
  const foreign = control.sealRunEvidence(
    'bound_invocation_template',
    JSON.stringify({
      ...JSON.parse(template.wire),
      bound_invocation_template_cid: undefined,
      program_definition_cid: cid('8'),
    }),
    limits,
  );
  assert.throws(
    () => control.issueRunInvocation(foreign, observation, limits),
    {code: 'MoonBitHostFailure'},
  );
});

test('portable admission issues Run Definition from exact authority', () => {
  const control = runtimeCore(moon).publicationControl;
  const template = control.sealRunEvidence(
    'bound_invocation_template',
    JSON.stringify({
      version: 'actql-bound-invocation-template/0.1',
      program_definition_cid: cid('1'),
      parameter_values_cid: cid('2'),
      invocation_bindings_cid: cid('3'),
      check_environment_cid: cid('4'),
      grammar_manifest_cid: cid('5'),
      required_profile_contracts: [],
      barrier_contract_manifest_cid: cid('6'),
      source_evidence: 'unbound',
    }),
    limits,
  );
  const compiledPlan = control.seal('compiled_plan', JSON.stringify({
    version: 'actql-compiled-plan/0.1',
    compiler_version: 'compiler-0.1',
    aoa_ir_version: 'aoa-ir-0.1',
    executable_plan_cid: cid('0'),
    program_definition_cid: cid('1'),
    program_semantics_cid: cid('a'),
    aoa_contract_cid: cid('b'),
    aoa_logical_cid: cid('c'),
  }), limits);
  const prepared = control.sealRunEvidence(
    'prepared_invocation',
    JSON.stringify({
      version: 'actql-prepared-invocation/0.1',
      invocation_template_cid: template.identity,
      compiled_plan_cid: compiledPlan.identity,
      execution_context_cid: cid('8'),
      host_policy_cid: cid('9'),
      policy_decision: 'allow',
      expires_at: '2026-09-18T03:00:00.000Z',
    }),
    limits,
  );
  const authorization = control.sealRunEvidence(
    'run_authorization',
    JSON.stringify({
      version: 'actql-run-authorization/0.1',
      prepared_invocation_cid: prepared.identity,
      execution_context_cid: cid('8'),
      host_policy_cid: cid('9'),
      decision: 'allowed',
    }),
    limits,
  );
  const admission = control.admitRunPublication(
    template,
    prepared,
    authorization,
    compiledPlan,
  );
  const definition = control.issueRunDefinition(admission, {
    scopeId: 'scope',
    runId: 'run',
    inputArtifactSetCid: cid('a'),
    createdAt: '2026-09-18T00:00:00.000Z',
    validUntil: '2026-09-18T02:00:00.000Z',
  }, limits);
  assert.deepEqual(JSON.parse(definition.wire), {
    authorization_context_cid: cid('8'),
    compiled_plan_cid: compiledPlan.identity,
    created_at: '2026-09-18T00:00:00.000Z',
    input_artifact_set_cid: cid('a'),
    invocation_template_cid: template.identity,
    run_definition_cid: definition.identity,
    run_id: 'run',
    scope_id: 'scope',
    valid_until: '2026-09-18T02:00:00.000Z',
    version: 'actql-run-definition/0.1',
  });
  assert.throws(
    () => control.issueRunDefinition(
      Object.freeze({kind: 'run-publication-admission'}),
      {
        scopeId: 'scope',
        runId: 'run',
        inputArtifactSetCid: cid('a'),
        createdAt: '2026-09-18T00:00:00.000Z',
        validUntil: '2026-09-18T02:00:00.000Z',
      },
      limits,
    ),
    /Foreign Run publication admission/u,
  );
});

test('publication preflight rejects immutable or physical incompatibility',
  () => {
    const control = runtimeCore(moon).publicationControl;
    const {admission, run, invoked, observation} = admittedRun(control, cid('6'));
    const normalizationJournal = control.sealRunEvidence('normalization_journal',
      JSON.stringify({version: 'actql-normalization-journal/0.1',
        rule_catalog_cid: cid('c'), entries: []}), limits);
    const authoringContext = control.sealRunEvidence('authoring_context',
      JSON.stringify({version: 'actql-authoring-context/0.1',
        program_definition_cid: cid('6'), annotations: []}), limits);
    const definition = control.seal('result_definition', JSON.stringify({
      version: 'actql-result-definition/0.1',
      program_definition_cid: cid('6'),
      result_name: 'answer',
    }), limits);
    const retention = control.seal(
      'result_retention_policy',
      JSON.stringify({
        version: 'actql-result-retention-policy/0.1',
        retention_contract_cid: cid('b'),
        effective_data_policy_cid: cid('a'),
        available_until: '2026-09-18T01:00:00.000Z',
        delete_by: '2026-09-18T02:00:00.000Z',
        extension_ceiling_at: '2026-09-18T03:00:00.000Z',
        metadata_retention_policy_cid: cid('c'),
        metadata_delete_by: '2026-09-18T04:00:00.000Z',
        clock_contract_cid: cid('d'),
      }),
      limits,
    );
    const plan = Object.freeze({
      admission,
      runDefinition: run,
      invocation: invoked,
      observation,
      normalizationJournal,
      authoringContext,
      results: Object.freeze([
        Object.freeze({
          retention,
          evidenceContext: Object.freeze({
            computationContractCid: cid('1'),
            inputRelationCids: Object.freeze([]),
            scopeCid: cid('2'),
            effectiveDataPolicyCid: cid('a'),
            authorityScopeCid: cid('7'),
          }),
        }),
      ]),
      receiptEvidence: Object.freeze({
        bindings: Object.freeze([]),
        sourceEvidence: Object.freeze([]),
        modelEvidence: Object.freeze([]),
        barrierAttemptReceiptCids: Object.freeze([]),
      }),
      captureEvidence: Object.freeze({
        pendingSourceStateAdvances: Object.freeze([]),
        modelEvidence: Object.freeze([]),
      }),
      request: Object.freeze({
        namespaceId: 'namespace-a',
        authorityScopeCid: cid('7'),
        publicationPolicyCid: cid('8'),
        publicationTargetCid: cid('9'),
        requestedAt: '2026-09-18T00:00:00.000Z',
      }),
      attempt: Object.freeze({
        attemptId: 'attempt-a',
        fenceCid: cid('0'),
        externalIdempotencyKey: undefined,
        startedAt: '2026-09-18T00:00:01.000Z',
      }),
      outputLimits: publicationOutputLimits,
      contractLimits: limits,
      now: () => '2026-09-18T00:00:02.000Z',
    });
    const publicationInventory = Object.freeze({
      programDefinitionCid: cid('6'),
      occurrences: Object.freeze([
        Object.freeze({definitionContract: definition}),
      ]),
    });
    let requirement;
    const admitted = prepareCompletedEffectFreeRunPublication({
      store: {
        publicationCapacitySupports(value: ReturnType<typeof completedPublicationCapacity>) {
          requirement = value;
          return true;
        },
      },
      control,
      publicationInventory,
      plan,
    });
    assert.equal(admitted.request.name, 'publication_request');
    assert.equal(admitted.attempt.name, 'publication_attempt');
    // Common owns the per-kind schema bounds. Independently sum the Host's
    // six known originals, six Result objects and nine global obligations;
    // this attempt reserves the foreign terminal because no retained winner
    // preflight token funds it.
    const resultBounds = control.resultPublicationContractByteBounds(
      [], publicationOutputLimits.maxSchemaBytes, limits);
    const frontier = control.ordinaryPublicationFrontierByteBounds(
      admitted.request, 1, limits);
    const volumes = [run, invoked, definition, retention,
      admitted.request, admitted.attempt].map(contract =>
        Buffer.byteLength(contract.wire, 'utf8'));
    volumes.push(publicationOutputLimits.maxWireBytes,
      publicationOutputLimits.maxSchemaBytes, ...resultBounds,
      frontier.manifest,
      control.ordinaryPublicationReceiptByteBound(plan, admitted.request, limits),
      limits.maxWireBytes, frontier.index, frontier.current.preparing,
      frontier.current.committing, frontier.current.publicationUnknown,
      frontier.current.terminal, frontier.possibleForeignWinnerTerminal);
    assert.equal(volumes.length, 21);
    const expectedBytes = volumes.reduce((sum, size) => sum + size, 0);
    assert.deepEqual(requirement, {
      requiredBytes: expectedBytes,
      objectCount: 21,
      maxObjectBytes: Math.max(...volumes),
    });
    for (const available of [expectedBytes, expectedBytes - 1]) {
      const prepare = () => prepareCompletedEffectFreeRunPublication({
        store: {publicationCapacitySupports: (value: ReturnType<typeof completedPublicationCapacity>) => value.requiredBytes <= available},
        control, publicationInventory, plan,
      });
      if (available === expectedBytes) assert.doesNotThrow(prepare);
      else assert.throws(prepare, {code: 'RunPublicationCapacityUnsupported'});
    }
    for (const name of ['observation', 'normalizationJournal'] as const) {
      assert.throws(() => prepareCompletedEffectFreeRunPublication({
        store: {publicationCapacitySupports: () => true},
        control, publicationInventory,
        plan: Object.freeze({...plan, [name]: Object.freeze({...plan[name]})}),
      }), error => (error as PublicationFailure).code === 'InvalidRunPublicationPreflight' &&
        ((error as Error).cause as Error | undefined)?.message === 'Foreign Run evidence');
    }
    assert(Object.isFrozen(admitted.plan));
    assert.throws(() => prepareCompletedEffectFreeRunPublication({
      store: {publicationCapacitySupports: () => false},
      control,
      publicationInventory,
      plan,
    }), {code: 'RunPublicationCapacityUnsupported'});
    assert.throws(() => prepareCompletedEffectFreeRunPublication({
      store: {publicationCapacitySupports: () => true},
      control,
      publicationInventory: Object.freeze({occurrences: Object.freeze([])}),
      plan,
    }), {code: 'InvalidRunPublicationPreflight'});
    const missingBatchLimit = Object.freeze(Object.fromEntries(
      Object.entries(publicationOutputLimits)
        .filter(([name]) => name !== 'maxBatchBytes'),
    ));
    assert.throws(() => prepareCompletedEffectFreeRunPublication({
      store: {publicationCapacitySupports: () => true},
      control,
      publicationInventory,
      plan: Object.freeze({...plan, outputLimits: missingBatchLimit}),
    }), {code: 'InvalidRunPublicationPreflight'});
    assert.throws(() => prepareCompletedEffectFreeRunPublication({
      store: {publicationCapacitySupports: () => true},
      control,
      publicationInventory,
      plan: Object.freeze({
        ...plan,
        outputLimits: Object.freeze({
          ...publicationOutputLimits,
          maxSchemaBytes: -1,
        }),
      }),
    }), {code: 'InvalidRunPublicationPreflight'});
    assert.throws(() => prepareCompletedEffectFreeRunPublication({
      store: {publicationCapacitySupports: () => true},
      control,
      publicationInventory,
      plan: Object.freeze({
        ...plan,
        outputLimits: Object.freeze({
          ...publicationOutputLimits,
          unboundedBytes: 1,
        }),
      }),
    }), {code: 'InvalidRunPublicationPreflight'});
  });

test('portable control validates the exact Run Result publication chain', () => {
  const control = runtimeCore(moon).publicationControl;
  const run = control.seal('run_definition', JSON.stringify({
    version: 'actql-run-definition/0.1',
    scope_id: 'scope',
    run_id: 'run',
    compiled_plan_cid: cid('3'),
    invocation_template_cid: cid('1'),
    authorization_context_cid: cid('4'),
    input_artifact_set_cid: cid('5'),
    created_at: '2026-09-18T00:00:00.000Z',
    valid_until: '2026-09-18T01:00:00.000Z',
  }), limits);
  const invoked = invocation(control);
  const definition = control.seal('result_definition', JSON.stringify({
    version: 'actql-result-definition/0.1',
    program_definition_cid: cid('6'),
    result_name: 'answer',
  }), limits);
  const retention = control.seal('result_retention_policy', JSON.stringify({
    version: 'actql-result-retention-policy/0.1',
    retention_contract_cid: cid('b'),
    effective_data_policy_cid: cid('a'),
    available_until: '2026-09-18T01:00:00.000Z',
    delete_by: '2026-09-18T02:00:00.000Z',
    extension_ceiling_at: '2026-09-18T03:00:00.000Z',
    metadata_retention_policy_cid: cid('c'),
    metadata_delete_by: '2026-09-18T04:00:00.000Z',
    clock_contract_cid: cid('d'),
  }), limits);
  const resultSchema = Object.freeze({
    value: Object.freeze({nullable: false, type: 'integer'}),
  });
  const resultSchemaWire = JSON.stringify(canonical(resultSchema));
  const resultSchemaCid = canonicalCid(resultSchema);
  const derivation = control.seal('derivation_evidence', JSON.stringify({
    version: 'actql-acquisition-derivation-evidence/0.1',
    producer_contract_cid: definition.identity,
    computation_contract_cid: cid('3'),
    input_relation_cids: [],
    logical_value_cid: canonicalCid({
      sort: 'relation',
      value: [{value: 7}],
    }),
    relation_schema_cid: resultSchemaCid,
    scope_cid: cid('5'),
    effective_data_policy_cid: cid('a'),
    ordering: {kind: 'occurrence', terms: []},
    issuer_id: 'common-host',
    authority_scope_cid: cid('d'),
  }), limits);
  const ordering = control.seal('ordering_evidence', JSON.stringify({
    version: 'actql-acquisition-ordering/0.1',
    producer_contract_cid: definition.identity,
    kind: 'occurrence',
    terms: [],
    witness_evidence: [{kind: 'derivation', cid: derivation.identity}],
  }), limits);
  const resultRows = [{value: 7}];
  const logicalResultCid = canonicalCid({sort: 'relation', value: resultRows});
  const artifact = control.seal('result_artifact', JSON.stringify({
    version: 'actql-result-artifact/0.1',
    result_definition_cid: definition.identity,
    invocation_cid: invoked.identity,
    logical_result_cid: logicalResultCid,
    result_schema_cid: resultSchemaCid,
    ordering_evidence_cid: ordering.identity,
    actual_row_count: 1,
    actual_completeness: 'complete',
    effective_data_policy_cid: cid('a'),
    effective_retention_policy_cid: retention.identity,
    provenance_evidence_cids: [derivation.identity],
  }), limits);
  const manifest = control.issueResultManifest(
    run, invoked, [definition], [artifact], limits,
  );
  assert.equal(control.runChainValid(
    run, invoked, [definition], [artifact], manifest, limits,
  ), true);
  assert.equal(control.runChainValid(
    run, invoked, [definition], [], manifest, limits,
  ), false);
});

test('portable control validates Receipt and Captured Run references', async () => {
  const control = runtimeCore(moon).publicationControl;
  const template = control.sealRunEvidence(
    'bound_invocation_template',
    JSON.stringify({
      version: 'actql-bound-invocation-template/0.1',
      program_definition_cid: cid('6'),
      parameter_values_cid: cid('1'),
      invocation_bindings_cid: cid('2'),
      check_environment_cid: cid('4'),
      grammar_manifest_cid: cid('5'),
      required_profile_contracts: [],
      barrier_contract_manifest_cid: cid('7'),
      source_evidence: 'unbound',
    }),
    limits,
  );
  const compiledPlan = control.seal('compiled_plan', JSON.stringify({
    version: 'actql-compiled-plan/0.1',
    compiler_version: 'compiler-0.1',
    aoa_ir_version: 'aoa-ir-0.1',
    executable_plan_cid: cid('0'),
    program_definition_cid: cid('6'),
    program_semantics_cid: cid('e'),
    aoa_contract_cid: cid('d'),
    aoa_logical_cid: cid('f'),
  }), limits);
  const prepared = control.sealRunEvidence(
    'prepared_invocation',
    JSON.stringify({
      version: 'actql-prepared-invocation/0.1',
      invocation_template_cid: template.identity,
      compiled_plan_cid: compiledPlan.identity,
      execution_context_cid: cid('4'),
      host_policy_cid: cid('5'),
      policy_decision: 'allow',
      expires_at: '2026-09-18T03:00:00.000Z',
    }),
    limits,
  );
  const authorization = control.sealRunEvidence(
    'run_authorization',
    JSON.stringify({
      version: 'actql-run-authorization/0.1',
      prepared_invocation_cid: prepared.identity,
      execution_context_cid: cid('4'),
      host_policy_cid: cid('5'),
      decision: 'allowed',
    }),
    limits,
  );
  const admission = control.admitRunPublication(
    template,
    prepared,
    authorization,
    compiledPlan,
  );
  const run = control.issueRunDefinition(admission, {
    scopeId: 'scope',
    runId: 'run',
    inputArtifactSetCid: cid('5'),
    createdAt: '2026-09-18T00:00:00.000Z',
    validUntil: '2026-09-18T01:00:00.000Z',
  }, limits);
  const observation = control.sealRunEvidence(
    'observation_set',
    JSON.stringify({
      version: 'actql-observation-set/0.1',
      invocation_template_cid: template.identity,
      source_evidence_cids: [],
      captured_input_artifact_cids: [],
      consistency: 'no_external_sources',
      capture_started_at: null,
      capture_completed_at: null,
      replayability: {
        materialized: false,
        availability_evidence_cids: [],
      },
      data_policy_cid: cid('a'),
    }),
    limits,
  );
  const invoked = control.issueRunInvocation(template, observation, limits);
  const definition = control.seal('result_definition', JSON.stringify({
    version: 'actql-result-definition/0.1',
    program_definition_cid: cid('6'),
    result_name: 'answer',
  }), limits);
  const retention = control.seal('result_retention_policy', JSON.stringify({
    version: 'actql-result-retention-policy/0.1',
    retention_contract_cid: cid('b'),
    effective_data_policy_cid: cid('a'),
    available_until: '2026-09-18T01:00:00.000Z',
    delete_by: '2026-09-18T02:00:00.000Z',
    extension_ceiling_at: '2026-09-18T03:00:00.000Z',
    metadata_retention_policy_cid: cid('c'),
    metadata_delete_by: '2026-09-18T04:00:00.000Z',
    clock_contract_cid: cid('d'),
  }), limits);
  const resultSchema = Object.freeze({
    value: Object.freeze({nullable: false, type: 'integer'}),
  });
  const resultSchemaWire = JSON.stringify(canonical(resultSchema));
  const resultSchemaCid = canonicalCid(resultSchema);
  const derivation = control.seal('derivation_evidence', JSON.stringify({
    version: 'actql-acquisition-derivation-evidence/0.1',
    producer_contract_cid: definition.identity,
    computation_contract_cid: cid('3'),
    input_relation_cids: [],
    logical_value_cid: canonicalCid({
      sort: 'relation',
      value: [{value: 7}],
    }),
    relation_schema_cid: resultSchemaCid,
    scope_cid: cid('5'),
    effective_data_policy_cid: cid('a'),
    ordering: {kind: 'occurrence', terms: []},
    issuer_id: 'common-host',
    authority_scope_cid: cid('d'),
  }), limits);
  const ordering = control.seal('ordering_evidence', JSON.stringify({
    version: 'actql-acquisition-ordering/0.1',
    producer_contract_cid: definition.identity,
    kind: 'occurrence',
    terms: [],
    witness_evidence: [{kind: 'derivation', cid: derivation.identity}],
  }), limits);
  const resultRows = [{value: 7}];
  const logicalResultCid = canonicalCid({sort: 'relation', value: resultRows});
  const artifact = control.seal('result_artifact', JSON.stringify({
    version: 'actql-result-artifact/0.1',
    result_definition_cid: definition.identity,
    invocation_cid: invoked.identity,
    logical_result_cid: logicalResultCid,
    result_schema_cid: resultSchemaCid,
    ordering_evidence_cid: ordering.identity,
    actual_row_count: 1,
    actual_completeness: 'complete',
    effective_data_policy_cid: cid('a'),
    effective_retention_policy_cid: retention.identity,
    provenance_evidence_cids: [derivation.identity],
  }), limits);
  const manifest = control.issueResultManifest(
    run, invoked, [definition], [artifact], limits,
  );
  const normalizationJournal = control.sealRunEvidence(
    'normalization_journal',
    JSON.stringify({
      version: 'actql-normalization-journal/0.1',
      rule_catalog_cid: cid('c'),
      entries: [],
    }),
    limits,
  );
  const receipt = control.issueEffectFreeRunReceipt({
    admission,
    runDefinition: run,
    invocation: invoked,
    observation,
    definitions: [definition],
    artifacts: [artifact],
    manifest,
  }, {
    normalizationJournal,
    bindings: [],
    sourceEvidence: [],
    modelEvidence: [],
    barrierAttemptReceiptCids: [],
  }, limits);
  const authoringContext = control.sealRunEvidence(
    'authoring_context',
    JSON.stringify({
      version: 'actql-authoring-context/0.1',
      program_definition_cid: cid('6'),
      annotations: [],
    }),
    limits,
  );
  const snapshot = control.admitCapturedResultSnapshot(
    definition,
    artifact,
    JSON.stringify(resultRows),
    ['value'],
    limits,
  );
  const captured = await control.issueEffectFreeCapturedRun({
    runDefinition: run,
    invocation: invoked,
    definitions: [definition],
    artifacts: [artifact],
    manifest,
    receipt,
  }, {
    snapshots: [snapshot],
    pendingSourceStateAdvances: [],
    authoringContext,
    modelEvidence: [],
  }, limits);
  const receiptBody = JSON.parse(receipt.wire);
  const {result_definition_cid: ignoredDefinition,
    ordering_evidence_cid: ignoredOrdering,
    result_artifact_cid: ignoredIdentity, ...artifactBody} =
    JSON.parse(artifact.wire);
  const sourceArtifact = control.seal('effect_source_artifact',
    JSON.stringify({...artifactBody,
      version: 'actql-effect-source-artifact/0.1',
      source_result: 'rows', source_binding_cid: cid('9'),
      store_authority_cid: cid('a')}), limits);
  const previewBody = {
    version: 'actql-effect-preview/0.1', sensitivity: 'private',
    retention_class: 'authority-evidence', encryption_required: true,
    program_semantics_cid: receiptBody.program_semantics_cid,
    program_definition_cid: receiptBody.program_definition_cid,
    invocation_cid: invoked.identity, run_identity_cid: run.identity,
    compiled_plan_cid: receiptBody.compiled_plan_cid,
    check_environment_cid: receiptBody.check_environment_cid,
    authoring_context: JSON.parse(authoringContext.wire),
    barrier_provenance_cids: [], model_derived: false,
    model_task_contract_cids: [], model_invocation_evidence_cids: [],
    model_response_artifact_cids: [],
    effects: [{
      effect_id: 'WriteOne', effect_kind: 'update', target: 'Object',
      mapping: 'mapping:fixture', resolved_mapping_contract_cid: cid('9'),
      effect_identity_cid: cid('9'), effect_plan_logical_cid: cid('9'),
      source_result: 'rows', result_artifact_cid: sourceArtifact.identity,
      preview_strength: 'full_diff', source_binding_cid: cid('9'),
      capability_evidence_cid: cid('9'), authority_scope_cid: cid('9'),
      write_footprint: {kind: 'exact_targets',
        resource_identity_scheme_cid: cid('9'),
        provider_namespace: 'provider', provider_boundary_cid: cid('9'),
        resource_kind: 'Object', provider_object_identity_cids: [cid('1')]},
      count: 0, max_items: 1, required_permissions: ['write'],
      approval: 'none', on_item_failure: 'halt', changes: [], row_order: [],
      effect_member_preview_cid: cid('1'), executed: false,
    }],
    executed: false, effect_preview_cid: cid('2'),
  };
  const previewWire = () => JSON.stringify(canonical(previewBody));
  previewBody.effects[0].effect_member_preview_cid =
    (checked(moon.strategyEffectPreviewIdentities(previewWire(),
      limits.maxWireBytes, limits.maxNodes, limits.maxDepth)) as readonly [string, string])[1];
  previewBody.effect_preview_cid =
    (checked(moon.strategyEffectPreviewIdentities(previewWire(),
      limits.maxWireBytes, limits.maxNodes, limits.maxDepth)) as readonly [string, string])[0];
  assert.equal(previewBody.authoring_context.authoring_context_cid,
    authoringContext.identity);
  assert.equal(previewBody.authoring_context.program_definition_cid,
    previewBody.program_definition_cid);
  assert.equal(previewBody.run_identity_cid, run.identity);
  assert.deepEqual(checked(moon.strategyEffectPreviewIdentities(previewWire(),
    limits.maxWireBytes, limits.maxNodes, limits.maxDepth)),
  [previewBody.effect_preview_cid,
    previewBody.effects[0].effect_member_preview_cid]);
  const preview = control.admitEffectComputationPreview(
    previewWire(), run, authoringContext, limits);
  const privateBinding = control.effectPrivateEvidenceBinding(preview, cid('a'));
  assert.deepEqual(Object.keys(privateBinding),
    ['name', 'semanticCid', 'holdingCid', 'wire']);
  assert.equal(privateBinding.name, 'effect_preview');
  assert.equal(privateBinding.semanticCid, previewBody.effect_preview_cid);
  assert.equal(privateBinding.wire, previewWire());
  assert.match(privateBinding.holdingCid, /^sha256:[0-9a-f]{64}$/u);
  assert.notEqual(control.effectPrivateEvidenceBinding(
    preview, cid('b')).holdingCid, privateBinding.holdingCid);
  assert.throws(() => control.effectPrivateEvidenceBinding(
    Object.freeze({kind: 'effect-computation-preview'}), cid('a')),
  /Foreign Effect computation Preview/u);
  assert.throws(() => control.effectPrivateEvidenceBinding(
    preview, 'foreign'), {code: 'MoonBitHostFailure'});
  const computationChain = {
    runDefinition: run, invocation: invoked, definitions: [definition],
    artifacts: [artifact], manifest, receipt,
  };
  const computationEvidence = {snapshots: [snapshot],
    effectSources: [control.admitCapturedEffectSourceArtifact(
      preview, 0, invoked, sourceArtifact, cid('a'))],
    pendingSourceStateAdvances: [], authoringContext, modelEvidence: []};
  await assert.rejects(() => control.issueEffectfulCapturedRun(
    computationChain, computationEvidence as unknown as Parameters<Control['issueEffectfulCapturedRun']>[1], preview,
    [{name: 'WriteOne', wire: '{}'}], limits),
  {name: 'TypeError', message: 'Invalid Effectful Captured Run request'});
  const localDefinitionBody = {
    version: 'actql-local-result-definition/0.1',
    unit_definition_cid: cid('1'), result_name: 'rows',
  };
  const localDefinition = canonical({
    ...localDefinitionBody,
    self_cid: canonicalCid(localDefinitionBody),
  }) as {self_cid: string};
  const localInvocationBody = {
    version: 'actql-local-computation-semantics/0.1',
    unit_definition_cid: cid('1'), used_values_cid: cid('2'),
    local_contracts_cid: cid('3'), observation_cids: [],
    policy_cid: cid('a'),
  };
  const localInvocation = canonical({
    ...localInvocationBody,
    self_cid: canonicalCid(localInvocationBody),
  }) as {self_cid: string};
  const localDerivationBody = {...JSON.parse(derivation.wire),
    producer_contract_cid: localDefinition.self_cid};
  delete localDerivationBody[derivation.identityField];
  const localDerivation = control.seal('derivation_evidence',
    JSON.stringify(localDerivationBody), limits);
  const localOrderingBody = {...JSON.parse(ordering.wire),
    producer_contract_cid: localDefinition.self_cid,
    witness_evidence: [{kind: 'derivation',
      cid: localDerivation.identity}]};
  delete localOrderingBody[ordering.identityField];
  const localOrdering = control.seal('ordering_evidence',
    JSON.stringify(localOrderingBody), limits);
  const localArtifact = control.seal('result_artifact', JSON.stringify({
    ...artifactBody,
    version: 'actql-result-artifact/0.1',
    result_definition_cid: localDefinition.self_cid,
    invocation_cid: localInvocation.self_cid,
    ordering_evidence_cid: localOrdering.identity,
    provenance_evidence_cids: [localDerivation.identity],
  }), limits);
  const localManifestBody = {
    version: 'actql-local-result-manifest/0.1',
    unit_definition_cid: cid('1'),
    local_invocation_cid: localInvocation.self_cid,
    results: {rows: localArtifact.identity},
  };
  const localManifest = canonical({
    ...localManifestBody,
    self_cid: canonicalCid(localManifestBody),
  });
  const rawContract = (value: Pick<Contract, 'name' | 'wire'>) => checked(moon.strategyPublicationAdmit(
    value.name, value.wire,
    limits.maxWireBytes, limits.maxNodes, limits.maxDepth));
  const rawPreview = checked(moon.strategyAdmitEffectComputationPreview(
    previewWire(), run.identity, authoringContext.identity,
    limits.maxWireBytes, limits.maxNodes, limits.maxDepth));
  const rawSource = checked(moon.strategyAdmitCapturedEffectSourceArtifact(
    rawPreview, 0, rawContract(invoked), rawContract(sourceArtifact), cid('a')));
  const rawLocal = checked(moon.strategyAdmitCapturedLocalEffectSource(
    rawSource, JSON.stringify(localDefinition),
    JSON.stringify(localInvocation), JSON.stringify(localManifest),
    rawContract(localArtifact), rawContract(localDerivation),
    rawContract(localOrdering), rawContract(retention),
    limits.maxWireBytes, limits.maxNodes, limits.maxDepth));
  const issueDirect = (plans: readonly Pick<Contract, 'name' | 'wire'>[]) => {
    const rawCaptured = checked(moon.strategyIssueEffectfulCapturedRun(
      rawContract(run), rawContract(invoked), [rawContract(definition)],
      [rawContract(artifact)], rawContract(manifest), rawContract(receipt),
      [checked(moon.strategyAdmitCapturedResultSnapshot(
        rawContract(definition), rawContract(artifact),
        JSON.stringify(resultRows), ['value'],
        limits.maxWireBytes, limits.maxNodes, limits.maxDepth))],
      [rawSource], [rawLocal], [],
      checked(moon.strategyRunEvidenceAdmit('authoring_context',
        authoringContext.wire, limits.maxWireBytes, limits.maxNodes,
        limits.maxDepth)), [], rawPreview,
      plans.map(value => value.name), plans.map(value => value.wire),
      limits.maxWireBytes, limits.maxNodes, limits.maxDepth));
    return control.admit('captured_run',
      moon.strategyPublicationContractJson(rawCaptured), limits);
  };
  const effectfulCaptured = issueDirect([{name: 'WriteOne', wire: '{}'}]);
  assert.equal(effectfulCaptured.name, 'captured_run');
  assert.deepEqual(Object.keys(JSON.parse(effectfulCaptured.wire)
    .effect_context.effect_source_local_inventory), ['WriteOne']);
  assert.deepEqual(Object.keys(JSON.parse(effectfulCaptured.wire)
    .effect_context.effects), ['WriteOne']);
  assert.throws(() => issueDirect([]),
  {code: 'MoonBitHostFailure'});
  assert.throws(() => issueDirect([{name: 'Foreign', wire: '{}'}]),
  {code: 'MoonBitHostFailure'});
  const memberReceipt = control.seal('effect_apply_receipt',
    JSON.stringify({
      version: 'actql-effect-apply-receipt/0.1',
      run_identity_cid: previewBody.run_identity_cid,
      effect_preview_cid: previewBody.effect_preview_cid,
      effect_member_preview_cid:
        previewBody.effects[0].effect_member_preview_cid,
      rows: [], status: 'applied',
    }), limits);
  const setReceipt = control.seal('effect_set_apply_receipt',
    JSON.stringify({
      version: 'actql-effect-set-apply-receipt/0.1',
      effect_preview_cid: previewBody.effect_preview_cid,
      apply_policy: 'attempt_all',
      effects: [{
        effect_id: 'WriteOne',
        effect_member_preview_cid:
          previewBody.effects[0].effect_member_preview_cid,
        state: 'applied', replayed: false,
        member_receipt_cid: memberReceipt.identity,
      }],
      status: 'applied',
    }), limits);
  const issuedSet = control.issueEffectSetApplyReceiptFromMembers(
    preview, [memberReceipt], [false], limits);
  assert.equal(issuedSet.identity, setReceipt.identity);
  const disposition = control.effectSetReceiptRunDisposition(preview, {
    setWire: issuedSet.wire, memberWires: [memberReceipt.wire],
  }, limits);
  const permitted = await completeEffectPublication({status: 'applied'}, async () => issuedSet,
    () => control.publishEffectOutcome(disposition, async () => setReceipt));
  assert.equal(permitted.status, 'published');
  assert.equal(permitted.completed, setReceipt);
  assert.throws(() => control.issueEffectSetApplyReceiptFromMembers(
    preview, [memberReceipt], [], limits), {code: 'MoonBitHostFailure'});
  const finalChain = {
    runDefinition: run, invocation: invoked,
    definitions: [definition], artifacts: [artifact], manifest,
    computationReceipt: receipt, capturedRun: effectfulCaptured,
  };
  // Receipt issuance reads this chain before the physical bindings are built.
  const receiptChain = finalChain as typeof finalChain & Parameters<Control['issueEffectfulFinalRunReceipt']>[0];
  const finalReceipt = control.issueEffectfulFinalRunReceipt(
    receiptChain, preview, {setWire: setReceipt.wire,
      memberWires: [memberReceipt.wire]}, limits);
  assert.equal(JSON.parse(finalReceipt.wire).captured_run_cid,
    effectfulCaptured.identity);
  assert.equal(JSON.parse(finalReceipt.wire).effect_preview_cid,
    previewBody.effect_preview_cid);
  assert.notEqual(finalReceipt.identity, receipt.identity);
  assert.throws(() => control.issueEffectfulFinalRunReceipt(
    receiptChain, {}, {setWire: setReceipt.wire,
      memberWires: [memberReceipt.wire]}, limits),
  {name: 'TypeError', message: 'Foreign Effect computation Preview'});
  assert.throws(() => control.issueEffectfulFinalRunReceipt(
    receiptChain, preview, {setWire: setReceipt.wire,
      memberWires: []}, limits),
  {code: 'MoonBitHostFailure'});
  assert.throws(() => control.issueEffectfulFinalRunReceipt(
    {...receiptChain, capturedRun: captured}, preview,
    {setWire: setReceipt.wire,
      memberWires: [memberReceipt.wire]}, limits),
  {code: 'MoonBitHostFailure'});
  const payloadWire = JSON.stringify(resultRows);
  const payloadBytes = Buffer.byteLength(payloadWire, 'utf8');
  const physicalCid = `sha256:${createHash('sha256')
    .update(payloadWire).digest('hex')}`;
  const binding = control.issueDurableResultBinding({
    runDefinition: run,
    definition,
    invocation: invoked,
    artifact,
    ordering,
    retention,
  }, {
    codecContractCid: cid('b'),
    resultFields: ['value'],
    resultSchemaWire,
    materialGenerationCid: physicalCid,
    storeAuthorityCid: cid('a'),
    rowCount: 1,
    byteCount: payloadBytes,
    physicalSha256: physicalCid.slice(7),
  }, limits);
  const request = control.issuePublicationRequest(run, [definition], {
    namespaceId: 'namespace-a',
    authorityScopeCid: cid('d'),
    publicationPolicyCid: cid('e'),
    publicationTargetCid: cid('f'),
    requestedAt: '2026-09-18T00:00:00.000Z',
  }, limits);
  const attempt = control.issuePublicationAttempt(request, run, {
    attemptId: 'attempt-1',
    fenceCid: cid('0'),
    startedAt: '2026-09-18T00:00:01.000Z',
  }, limits);
  const indexEntry = control.issuePublicIndexEntry({
    runDefinition: run,
    invocation: invoked,
    manifest,
    receipt,
    capturedRun: captured,
    durableBindings: [binding],
    request,
    attempt,
  }, '2026-09-18T00:00:02.000Z', limits);
  const effectfulIndex = control.issuePublicIndexEntry({
    runDefinition: run,
    invocation: invoked,
    manifest,
    receipt: finalReceipt,
    capturedRun: effectfulCaptured,
    durableBindings: [binding],
    request,
    attempt,
  }, '2026-09-18T00:00:02.000Z', limits);
  assert.equal(control.publicIndexSameCommittedContent(
    indexEntry, indexEntry), true);
  assert.equal(control.publicIndexSameCommittedContent(
    indexEntry, effectfulIndex), false);
  const effectfulEvidence = {
    ...finalChain,
    derivations: [derivation],
    orderings: [ordering],
    retentions: [retention],
    durableBindings: [binding],
  };
  const effectfulReceipts = {setWire: setReceipt.wire,
    memberWires: [memberReceipt.wire], finalWire: finalReceipt.wire};
  assert.equal(control.effectfulCommitValid(effectfulEvidence, preview,
    effectfulReceipts, request, attempt, effectfulIndex, limits), true);
  assert.equal(control.effectfulCommitValid(effectfulEvidence, preview,
    effectfulReceipts, request, attempt, indexEntry, limits), false);
  assert.equal(control.effectfulCommitValid({...effectfulEvidence,
    derivations: []}, preview, effectfulReceipts, request, attempt,
  effectfulIndex, limits), false);
  assert.throws(() => control.effectfulCommitValid(effectfulEvidence, {},
    effectfulReceipts, request, attempt, effectfulIndex, limits),
  {name: 'TypeError', message: 'Foreign Effect computation Preview'});
  assert.equal(await control.effectFreeChainValid(
    run,
    invoked,
    [definition],
    [artifact],
    manifest,
    receipt,
    captured,
    limits,
  ), true);
  assert.equal(await control.effectFreeCommitValid(
    run,
    invoked,
    [definition],
    [artifact],
    [derivation],
    [ordering],
    [retention],
    [binding],
    manifest,
    receipt,
    captured,
    request,
    attempt,
    indexEntry,
    limits,
  ), true);
  const foreignDefinition = control.seal(
    'result_definition',
    JSON.stringify({
      version: 'actql-result-definition/0.1',
      program_definition_cid: cid('f'),
      result_name: 'answer',
    }),
    limits,
  );
  assert.equal(await control.effectFreeChainValid(
    run,
    invoked,
    [foreignDefinition],
    [artifact],
    manifest,
    receipt,
    captured,
    limits,
  ), false);
  const wrongReceiptValue = JSON.parse(receipt.wire);
  delete wrongReceiptValue.receipt_identity_cid;
  wrongReceiptValue.compiled_plan_cid = cid('e');
  const wrongReceipt = control.seal(
    'run_receipt', JSON.stringify(wrongReceiptValue), limits,
  );
  const wrongReceiptCaptureValue = JSON.parse(captured.wire);
  delete wrongReceiptCaptureValue.captured_run_cid;
  wrongReceiptCaptureValue.receipt = JSON.parse(wrongReceipt.wire);
  const wrongReceiptCapture = control.seal(
    'captured_run', JSON.stringify(wrongReceiptCaptureValue), limits,
  );
  assert.equal(await control.effectFreeChainValid(
    run,
    invoked,
    [definition],
    [artifact],
    manifest,
    wrongReceipt,
    wrongReceiptCapture,
    limits,
  ), false);
  const wrongInventoryValue = JSON.parse(captured.wire);
  delete wrongInventoryValue.captured_run_cid;
  const wrongEffect = wrongInventoryValue.effect_context;
  delete wrongEffect.effect_context_cid;
  wrongEffect.result_payloads = {foreign: wrongEffect.result_payloads.answer};
  wrongEffect.effect_context_cid = canonicalCid(wrongEffect);
  const wrongInventoryCapture = control.seal(
    'captured_run', JSON.stringify(wrongInventoryValue), limits,
  );
  assert.equal(await control.effectFreeChainValid(
    run,
    invoked,
    [definition],
    [artifact],
    manifest,
    receipt,
    wrongInventoryCapture,
    limits,
  ), false);
  const wrongIndex = control.seal('public_index_entry', JSON.stringify({
    ...JSON.parse(indexEntry.wire),
    public_index_entry_cid: undefined,
    result_manifest_cid: cid('0'),
  }), limits);
  assert.equal(await control.effectFreeCommitValid(
    run,
    invoked,
    [definition],
    [artifact],
    [derivation],
    [ordering],
    [retention],
    [binding],
    manifest,
    receipt,
    captured,
    request,
    attempt,
    wrongIndex,
    limits,
  ), false);
});

test('complete publication reclaims prepared payloads after a later export fails',
  async () => {
    const definition = Object.freeze({
      name: 'result_definition', identity: cid('1'), wire: '{}',
    });
    const runDefinition = Object.freeze({
      name: 'run_definition', identity: cid('2'), wire: '{}',
    });
    const invoked = Object.freeze({
      name: 'run_invocation', identity: cid('3'), wire: '{}',
    });
    const retention = Object.freeze({
      name: 'result_retention_policy', identity: cid('4'), wire: '{}',
    });
    let pending = true;
    let releases = 0;
    const prepared = Object.freeze({
      status: () => Object.freeze({pending, errors: Object.freeze([])}),
      async release() { releases++; pending = false; return true; },
      async retry() { pending = false; return this.status(); },
    });
    const publication = Object.freeze({
      artifact: definition,
      derivation: definition,
      ordering: definition,
      durableBinding: definition,
      snapshot: Object.freeze({}),
    });
    const occurrences = Object.freeze([0, 1].map((_, index) =>
      Object.freeze({
        name: `result-${index}`,
        task: index + 1,
        definitionContract: definition,
      })));
    const execution = Object.freeze({
      status: 'host-tasks-completed',
      resultInventory: occurrences,
      publicationInventory: Object.freeze({occurrences}),
      async storePublicationResult(index: number) {
        if (index === 1) throw new Error('second export failed');
        return Object.freeze({
          occurrence: Object.freeze({
            name: 'result-0', task: 1, definition,
          }),
          publication,
          prepared,
        });
      },
    });
    const progress = runtimeCore(moon).publicationControl;
    const control = Object.freeze({
      publicationPreparedReleaseAction:
        progress.publicationPreparedReleaseAction,
      publicationCleanupOwnerAction:
        progress.publicationCleanupOwnerAction,
      issueResultManifest() { assert.fail('Manifest must not be issued'); },
      issueEffectFreeRunReceipt() { assert.fail('Receipt must not be issued'); },
      issueEffectFreeCapturedRun() {
        assert.fail('Captured Run must not be issued');
      },
    });
    await assert.rejects(publishCompletedEffectFreeRun({
      execution,
      store: Object.freeze({}),
      control,
      admission: Object.freeze({}),
      runDefinition,
      invocation: invoked,
      observation: Object.freeze({}),
      normalizationJournal: Object.freeze({}),
      authoringContext: Object.freeze({}),
      results: [0, 1].map(() => ({
        retention,
        evidenceContext: Object.freeze({}),
      })),
      receiptEvidence: {
        bindings: [], sourceEvidence: [], modelEvidence: [],
        barrierAttemptReceiptCids: [],
      },
      captureEvidence: {
        pendingSourceStateAdvances: [], modelEvidence: [],
      },
      request: Object.freeze({}),
      attempt: Object.freeze({}),
      outputLimits: Object.freeze({}),
      contractLimits: Object.freeze({}),
      now: () => '2026-09-18T00:00:00.000Z',
      signal: undefined,
    } as unknown as CompletedPublication), /second export failed/u);
    assert.equal(releases, 1);
    assert.equal(pending, false);
  });

test('complete publication composes every unresolved cleanup owner',
  async () => {
    const definition = Object.freeze({
      name: 'result_definition', identity: cid('1'), wire: '{}',
    });
    const runDefinition = Object.freeze({
      name: 'run_definition', identity: cid('2'), wire: '{}',
    });
    const invoked = Object.freeze({
      name: 'run_invocation', identity: cid('3'), wire: '{}',
    });
    const retention = Object.freeze({
      name: 'result_retention_policy', identity: cid('4'), wire: '{}',
    });
    let preparedPending = true;
    let primaryPending = true;
    let allowPrepared = false;
    let allowPrimary = false;
    let preparedRetries = 0;
    let primaryRetries = 0;
    const prepared = Object.freeze({
      status: () => Object.freeze({
        pending: preparedPending, errors: Object.freeze([]),
      }),
      async release() { throw new Error('prepared release failed'); },
      async retry() {
        preparedRetries++;
        if (allowPrepared) preparedPending = false;
        return this.status();
      },
    });
    const primaryCleanup = Object.freeze({
      status: () => Object.freeze({
        pending: primaryPending, errors: Object.freeze([]),
      }),
      async retry() {
        primaryRetries++;
        if (allowPrimary) primaryPending = false;
        return this.status();
      },
    });
    const primary = Object.freeze({
      code: 'SecondExportFailed',
      cleanupPending: true,
      cleanupHandle: primaryCleanup,
    });
    const publication = Object.freeze({
      artifact: definition,
      derivation: definition,
      ordering: definition,
      durableBinding: definition,
      snapshot: Object.freeze({}),
    });
    const occurrences = Object.freeze([0, 1].map((_, index) =>
      Object.freeze({
        name: `result-${index}`,
        task: index + 1,
        definitionContract: definition,
      })));
    const execution = Object.freeze({
      status: 'host-tasks-completed',
      resultInventory: occurrences,
      publicationInventory: Object.freeze({occurrences}),
      async storePublicationResult(index: number) {
        if (index === 1) throw primary;
        return Object.freeze({
          occurrence: Object.freeze({
            name: 'result-0', task: 1, definition,
          }),
          publication,
          prepared,
        });
      },
    });
    const progress = runtimeCore(moon).publicationControl;
    const control = Object.freeze({
      publicationPreparedReleaseAction:
        progress.publicationPreparedReleaseAction,
      publicationCleanupOwnerAction:
        progress.publicationCleanupOwnerAction,
      issueResultManifest() { assert.fail('Manifest must not be issued'); },
      issueEffectFreeRunReceipt() { assert.fail('Receipt must not be issued'); },
      issueEffectFreeCapturedRun() {
        assert.fail('Captured Run must not be issued');
      },
    });
    let failure: PublicationFailure | undefined;
    await assert.rejects(publishCompletedEffectFreeRun({
      execution,
      store: Object.freeze({}),
      control,
      admission: Object.freeze({}),
      runDefinition,
      invocation: invoked,
      observation: Object.freeze({}),
      normalizationJournal: Object.freeze({}),
      authoringContext: Object.freeze({}),
      results: [0, 1].map(() => ({
        retention,
        evidenceContext: Object.freeze({}),
      })),
      receiptEvidence: {
        bindings: [], sourceEvidence: [], modelEvidence: [],
        barrierAttemptReceiptCids: [],
      },
      captureEvidence: {
        pendingSourceStateAdvances: [], modelEvidence: [],
      },
      request: Object.freeze({}),
      attempt: Object.freeze({}),
      outputLimits: Object.freeze({}),
      contractLimits: Object.freeze({}),
      now: () => '2026-09-18T00:00:00.000Z',
      signal: undefined,
    } as unknown as CompletedPublication), error => {
      failure = error as PublicationFailure;
      return failure?.code === 'SecondExportFailed' &&
        failure.primaryFailure === primary &&
        failure.cleanupHandle?.status().pending === true;
    });
    assert(failure);
    allowPrepared = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, true);
    assert.equal(preparedPending, false);
    assert.equal(primaryPending, true);
    allowPrimary = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(preparedRetries, 1);
    assert.equal(primaryRetries, 2);
  });

// This adapter-only control isolates physical custody metadata classification.
// Contract admission is stubbed; it does not claim a Captured Run chain, Store
// custody or recovery authority. Actual Table/import inventory admission is
// covered by the existing real Common Host controls and installed campaign.
test('portable dependency payload custody retains Table and Result roots with exact coverage', () => {
  const metadataMoon = {...moon,
    strategyPublicationAdmit(name: string, wire: string) { return {$tag: 1, _0: {name, wire}}; },
    strategyPublicationContractName: (value: Pick<Contract, 'name'>) => value.name,
    strategyPublicationContractIdentityField: () => 'captured_run_cid',
    strategyPublicationContractIdentity: () => cid('f'),
    strategyPublicationContractJson: (value: Pick<Contract, 'wire'>) => value.wire};
  const control = runtimeCore(metadataMoon).publicationControl;
  const capture = (inventory: readonly {kind: string; cid: string}[]) => control.admit('captured_run', JSON.stringify({
    effect_context: {effect_dependency_inventory: inventory}}), limits);
  const table = {artifact_cid: cid('a'), physical_cid: cid('c'), byte_count: 13};
  const result = {artifact_cid: cid('b'), physical_cid: cid('d'), byte_count: 21};
  const inventory = [{kind: 'table_input_artifact', cid: table.artifact_cid},
    {kind: 'result_artifact', cid: result.artifact_cid},
    {kind: 'relation_schema', cid: cid('e')}];
  const captured = capture(inventory);
  const bind = (values: Parameters<Control['capturedEffectDependencyPayloadBindings']>[1]) => control.capturedEffectDependencyPayloadBindings(captured, values);
  assert.deepEqual(bind([table, result]), [table, result]);
  assert.deepEqual(bind([result, table]), [result, table]);
  assert.deepEqual(control.capturedEffectDependencyPayloadBindings(capture([]), []), []);
  assert.deepEqual(control.capturedEffectDependencyPayloadBindings(
    capture([{kind: 'result_artifact', cid: result.artifact_cid}]), [result]), [result]);
  assert.deepEqual(control.capturedEffectDependencyPayloadBindings(
    capture([{kind: 'table_input_artifact', cid: table.artifact_cid}]), [table]), [table]);
  for (const omitted of [[table], [result], []]) {
    assert.throws(() => bind(omitted), /IncompleteEffectDependencyPayloadBindings/);
  }
  for (const changed of [[table, result, result], [{...table, artifact_cid: cid('e')}, result],
    [{...table, extra: true}, result], [{...table, byte_count: -1}, result],
    [{...table, physical_cid: 'not-a-cid'}, result]]) {
    assert.throws(() => bind(changed), /InvalidEffectDependencyPayloadBindings/);
  }
  assert.throws(() => control.capturedEffectDependencyPayloadBindings({...captured}, [table, result]),
    /Foreign publication contract/);
  assert(Object.isFrozen(bind([table, result])));
  assert(bind([table, result]).every(Object.isFrozen));
});
