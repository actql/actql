import assert from 'node:assert/strict';
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};
import installedRunShapes from './fixtures/installed-run-shape-cases.json' with {type: 'json'};
import {test, type TestContext} from 'node:test';
import {createHash} from 'node:crypto';
import {once} from 'node:events';
import {readFile} from 'node:fs/promises';
import {createServer, request, type ServerResponse} from 'node:http';
import type {AddressInfo, Socket} from 'node:net';
import {canonicalText} from './check-canonical-json.mjs';
import {nativeFileModelEffectPolicy} from './fixtures/native-file-model-effect-policy.mjs';
import {nativeFileModelEffect, requireNativeFileModelEffectTrace} from './fixtures/native-file-model-effect.mjs';
import {nativeModelTerminalCases, requireNativeFileModelDeletePreview,
  requireNativeTerminalModelAttempt} from './native-cli-model-scenario.mjs';
import {nativeJoinedModelRun, requireModelAttempts, requireNativeJoinedDelivery} from './fixtures/native-joined-model-run.mjs';
import {dropNativeDependentModelReply, nativeDependentModelDocument, nativeDependentModelInput, nativeDependentModelOutputPolicy,
  nativeDependentModelRun, nativeModelBindingIdentity} from './fixtures/native-dependent-model-run.mjs';

type FileEffectTrace = Parameters<typeof requireNativeFileModelEffectTrace>[0];
type Event = FileEffectTrace['phases'][number]['events'][number];
type PayloadPart = Readonly<Record<string, unknown>>;

const hash = (bytes: string | Uint8Array) => createHash('sha256').update(bytes).digest('hex');
const identity = (value: unknown) => 'sha256:' + hash(canonicalText(value));
test('only participating Models contribute unknown provenance to a File Effect Result', () => {
  const inferred = nativeFileModelEffectPolicy();
  const projected = nativeFileModelEffectPolicy(nativeFileModelEffect('model-task:unused', {withoutInfer: true}).withoutInfer);
  assert.deepEqual(projected.modelRawDataPolicy, inferred.modelRawDataPolicy);
  assert.deepEqual(projected.finalResultPolicy, {...inferred.finalResultPolicy,
    classification: 'internal', unknown_provenance: false});
  assert.equal(identity(projected.finalResultPolicy), 'sha256:5c667b7f5dcf1fb5f89b2f1cf0cffba193a77fc695cb9613084e06323b8f98b6');
  assert.equal(identity(inferred.finalResultPolicy), 'sha256:0b6c8cd48c86cd6970f2d24dfe4df9bd732c37e473b62275d7711d8a08ae2a39');
});

const seal = <Body extends object, Field extends string>(body: Body, name: Field) =>
  ({...body, [name]: identity(body)} as Body & Record<Field, string>);

test('Native File Model Effect inputs retain the File source and an independent original DELETE oracle', () => {
  const fixture = nativeFileModelEffect('model-task:churn-risk.v1');
  const {files, document, before, after} = fixture;
  const project = JSON.parse(files['actql.config.json']);
  assert.equal(project.state_dir, './' + localSqliteFormat.storeLocation.stateDirectory);
  assert.deepEqual(project.mock.answers, {});
  assert.deepEqual(JSON.parse(files['model-tasks.json']).tasks, {});
  assert.deepEqual(JSON.parse(files['model-tasks.json']).providers, {});
  const catalog = JSON.parse(files['mock/catalog.json']);
  const {views, query_aliases, data} = catalog.connections.drive;
  assert.equal(views.length, 1);
  assert.deepEqual([views[0].resource, views[0].resource_kind, views[0].data_classification],
    ['files', 'record', 'internal']);
  assert.deepEqual(views[0].facts.relation_keys.candidate_keys, [['id']]);
  assert.deepEqual(views[0].schema, {
    id: {type: 'string', nullable: false}, notes: {type: 'string', nullable: false},
    active_users: {type: 'int64', nullable: false}, trend: {type: 'string', nullable: false},
  });
  assert.deepEqual(query_aliases, [{name: 'drive.files', resource: 'files'}]);
  assert.deepEqual(data, [{resource: 'files', items_path: ['drive', 'files', 'rows'],
    key_path: ['drive', 'files', 'key'], primary_identity: 'id'}]);
  assert.deepEqual(catalog.connections.salesforce.writes.map(
    ({resource, operation, permission}: {resource: string; operation: string; permission: string}) =>
      [resource, operation, permission]), [['Opportunity', 'delete', 'salesforce:record:delete']]);
  const rows = JSON.parse(before);
  assert.deepEqual(rows.drive.files, {key: ['id'], rows: [{id: '006Acme', ...fixture.input}]});
  assert.deepEqual(fixture.input, {notes: 'Acme Corp - Renewal', active_users: '17', trend: 'declining'});
  assert.equal(files[document as keyof typeof files].split('\n|> INFER ')[0],
    'SELECT f.id, f.notes, f.active_users, f.trend\nFROM drive.files AS f\n|> ASSERT UNIQUE BY (id)');
  rows.salesforce.Opportunity.rows.shift();
  assert.deepEqual(JSON.parse(after), rows);
  assert.equal(before, files['mock/data.json']);
  assert.match(files[document as keyof typeof files], /FROM drive\.files AS f[\s\S]*INFER .+ AS advice[\s\S]*advice\.value\.level = 'high'[\s\S]*EFFECT DELETE salesforce\.Opportunity ID id;/u);
  assert.deepEqual(fixture.rows, [{id: '006Acme', outcome: 'ok', value: fixture.reply}]);
});

test('Native File Model Effect Preview displays the original full DELETE and rejects foreign rows', () => {
  const fixture = nativeFileModelEffect('model-task:churn-risk.v1');
  const expected = {run_id: identity('run'), status: 'waiting_checkpoint',
    checkpoint: {checkpoint_id: 'checkpoint', checkpoint_cid: identity('checkpoint')}};
  const before = {id: '006Acme', name: 'Acme Corp - Renewal', StageName: 'Proposal', NextStep: null};
  const stdout = [
    `Run: ${JSON.stringify(expected.run_id)}`, 'State: "waiting_checkpoint"', 'Checkpoint: "checkpoint"',
    `  Original CID: ${JSON.stringify(expected.checkpoint.checkpoint_cid)}`,
    'Stored Effect Preview (read-only; not approval):',
    '  Effect: "delete"  Target: "connector://salesforce/Opportunity"',
    '  Items: 1', '  Preview strength: "full_diff"', '  Changes:', '    Row: "006Acme"',
    `      Before: ${JSON.stringify({state: 'present', value: before})}`,
    '      After: {"state":"absent"}', '',
  ].join('\n');
  assert.deepEqual(requireNativeFileModelDeletePreview(stdout, fixture), expected);
  assert.throws(() => requireNativeFileModelDeletePreview(stdout.replace('006Acme', '006Globex'), fixture));
  assert.throws(() => requireNativeFileModelDeletePreview(stdout.replace('state":"absent', 'state":"present'), fixture));
});

test('Native File Model Effect acceptance compares approval, cold output and peer counters independently', () => {
  const fixture = nativeFileModelEffect('model-task:churn-risk.v1');
  const run_id = identity('run');
  const checkpoint = {checkpoint_id: 'checkpoint', checkpoint_cid: identity('checkpoint')};
  const waiting = {status: 'waiting_checkpoint', run_id, checkpoint};
  const names = ['adopt', 'check', 'run', 'waiting-status', 'approve', 'saved-status', 'saved-result'];
  const before = {bytes: fixture.before, sha256: hash(fixture.before), inode: '100'} as FileEffectTrace['before'];
  const applied = {bytes: fixture.after, sha256: hash(fixture.after), inode: '101'} as FileEffectTrace['applied'];
  const observations = {
    run: [0, 1, 2].map(tag => attempt(tag, 'a')),
    approve: [attempt(5, 'b'), {tag: 6, ordinal: -1, identity: ''} as Event,
      {tag: 7, ordinal: -1, identity: ''} as Event, attempt(8, 'b'), attempt(9, 'c'),
      attempt(10, 'd'), attempt(11, 'e')],
  };
  const baseline = {
    fixture, waiting, input: {notes: 'Acme Corp - Renewal', active_users: '17', trend: 'declining'},
    preview: structuredClone(waiting), completed: {status: 'succeeded', run_id},
    savedRows: [{id: '006Acme', outcome: 'ok', value: {level: 'high', reason: 'controlled File decision'}}],
    before, pending: {...before}, applied, afterSaved: {...applied},
    phases: names.map((phase, index) => {
      const sends = index < 2 ? 0 : 1;
      return {phase, pid: index + 10, firstClose: true, physicalRequests: sends,
        connections: {tcp: sends, tls: sends}, events: observations[phase as keyof typeof observations] ?? []};
    }),
  };
  assert.equal(requireNativeFileModelEffectTrace(baseline as FileEffectTrace).runId, run_id);
  const changes: ((state: typeof baseline) => void)[] = [
    state => {state.pending = applied;},
    state => {state.applied = before;},
    state => {state.afterSaved.inode = '102';},
    state => {state.input.notes = 'wrong Source';},
    state => {state.phases[4].physicalRequests = 2;},
    state => {state.phases[6].connections.tls = 2;},
    state => {state.phases[6].pid = state.phases[2].pid;},
    state => {state.phases[4].firstClose = false;},
    state => {state.phases[4].events.pop();},
    state => {state.preview.checkpoint.checkpoint_cid = identity('foreign');},
    state => {state.completed.run_id = identity('saved foreign');},
    state => {state.savedRows[0].value = {level: 'low', reason: 'different answer'};},
  ];
  for (const change of changes) {
    const candidate = structuredClone(baseline);
    change(candidate);
    assert.throws(() => requireNativeFileModelEffectTrace(candidate as FileEffectTrace), {code: 'ERR_ASSERTION'});
  }
});

test('Native joined Model fixture names two File sources and joins two distinct Model results', () => {
  const firstTask = 'model-task:churn-risk.v1';
  const secondTask = 'model-task:churn-risk-confirm.v1';
  const scenario = nativeJoinedModelRun(firstTask, secondTask);
  const {connection, catalog, payload, program} = scenario;
  assert.notEqual(scenario.finalResultPolicy, scenario.modelRawDataPolicy);
  assert.notEqual(scenario.finalResultPolicy.source_response_policy_cids,
    scenario.modelRawDataPolicy.source_response_policy_cids);
  assert.equal(scenario.finalResultPolicy.classification, 'unknown');
  assert.equal(scenario.finalResultPolicy.source_response_policy_cids.length, 2);
  const [source, first, second, combined] = program.stages;
  assert.deepEqual(Object.values(source.inputs).map(({resource}) => resource), ['accounts', 'usage']);
  for (const {resource, items_path} of catalog.connections[connection as keyof typeof catalog.connections].data) {
    const [row] = items_path.reduce<unknown>((value, part) => (value as PayloadPart)[part], payload) as readonly {id: string}[];
    assert.equal(row.id, 'joined-1');
    assert.equal(catalog.connections[connection as keyof typeof catalog.connections].views.find(view => view.resource === resource)!.data_classification,
      'internal');
  }
  assert.deepEqual(source.steps[0].join.select, {
    id: 'left.id', notes: 'left.notes', active_users: 'right.active_users', trend: 'right.trend',
  });
  for (const [stage, contract] of [[first, firstTask], [second, secondTask]] as const) {
    assert.equal(stage.inputs.rows.result.stage, 'source');
    assert.equal(stage.steps[1].infer.contract, contract);
  }
  assert.deepEqual(Object.values(combined.inputs).map(({result}) => result.stage), ['first', 'second']);
  assert.deepEqual(combined.steps[0].join.select, {
    id: 'left.id', first_outcome: 'left.outcome', first_value: 'left.value',
    second_outcome: 'right.outcome', second_value: 'right.value',
  });
  assert.deepEqual(program.results, {answer: {from: {stage: 'combined', result: 'rows'}}});
  const [row] = scenario.expectedRows;
  assert.notEqual(row.first_value.level, row.second_value!.level);
  scenario.answers[0].reason = 'wrong reply';
  assert.equal(row.first_value.reason, 'independent first Model reply');
});

test('Native dependent fixture passes the actual typed producer body through the exact receiving port', async () => {
  const source = JSON.parse(await readFile(new URL('./fixtures/public-model-task-signed64.json', import.meta.url), 'utf8'));
  const input = nativeDependentModelInput(source.output_schema);
  assert.deepEqual(input.fields.prior, {...source.output_schema, nullable: true});
  assert(!source.output_schema.nullable);
  const document = nativeDependentModelDocument(source.document, input);
  const {additional_properties, ...authored} = input.fields.prior;
  assert.equal(additional_properties, false);
  assert(document.includes('input:\n  prior: ' + canonicalText(authored) + '\ninstructions:'));
  const scenario = nativeDependentModelRun('fixture-a', 'fixture-b');
  const [, producer, receiver, finalUnit] = scenario.program.stages;
  assert.equal(producer.steps[1].infer.on_non_success, 'fail');
  assert.deepEqual(receiver.inputs, {rows: {result: {stage: 'first', result: 'rows'}}});
  assert.deepEqual(receiver.steps[1].infer.input, {prior: {field: 'value'}});
  assert.deepEqual(scenario.expectedReceiverInput, {prior: scenario.answers[0]});
  assert.deepEqual(Object.values(finalUnit.inputs).map(({result}) => result.stage), ['first', 'second']);
  scenario.answers[0].reason = 'unexpected reply';
  assert.equal(scenario.expectedReceiverInput.prior.reason, 'typed output of the first controlled Model');
  assert.equal(scenario.expectedRows[0].first_value.reason, 'typed output of the first controlled Model');
});

test('Native dependent policy binds the produced Schema and both exact original Model bindings', () => {
  const vendor = {installationRevision: {cid: identity('revision')}, configurationContract: {cid: identity('contract')}};
  const firstConfig = {model_defaults: {default_model: 'a'}, credential_ref: 'file:a.key'};
  const secondConfig = {model_defaults: {default_model: 'b'}, credential_ref: 'file:b.key'};
  const configuration_cid = identity(firstConfig);
  const first = {task: identity('Task A'), profile: identity('Profile A'), outputSchema: identity('Schema A'),
    binding: nativeModelBindingIdentity('models/http', vendor, firstConfig)};
  const second = {task: identity('Task B'), profile: identity('Profile B'), outputSchema: identity('Schema B'),
    binding: nativeModelBindingIdentity('models/http', vendor, secondConfig)};
  const positions = {producer: {stage: 1, step: 1}, receiver: {stage: 2, step: 1}};
  assert.equal(first.binding, identity({configuration_cid, provider_id: 'models/http',
    installation_revision_cid: vendor.installationRevision.cid, configuration_contract_cid: vendor.configurationContract.cid,
    version: 'actql-model-provider-binding/0.1'}));
  assert.deepEqual(nativeDependentModelOutputPolicy(first, second, positions), {
    version: 'actql-local-model-output-policy/0.1', receiving_profile_cid: second.profile,
    receiving_task_cid: second.task, inputs: [{input_index: 0, producer_stage: 1, producer_step: 1,
      producer_task_cid: first.task, producer_binding_cid: first.binding, producer_schema_cid: first.outputSchema,
      producer_profile_cid: first.profile, receiving_binding_cid: second.binding, classification: 'internal'}],
  });
  // Ordered Mock Tasks share one adopted binding while retaining distinct Task identities.
  const shared = nativeDependentModelOutputPolicy(first, {...second, binding: first.binding}, positions);
  assert.equal(shared.receiving_task_cid, second.task);
  assert.equal(shared.inputs[0].producer_task_cid, first.task);
  assert.equal(shared.inputs[0].producer_binding_cid, first.binding);
  assert.equal(shared.inputs[0].receiving_binding_cid, first.binding);
  assert.throws(() => nativeDependentModelOutputPolicy(first, {...second, task: first.task}, positions), {code: 'ERR_ASSERTION'});
});

test('Native dependent policies distinguish two occurrences of the same adopted Task in AQL and JSON', () => {
  const original = {task: identity('same Task'), profile: identity('same Profile'),
    binding: identity('same Binding'), outputSchema: identity('same Schema')};
  // The installed CLI explanation gives the lowered AQL coordinates. The
  // structured JSON fixtures already name the operation at its authored index.
  const aqlPositions = {producer: {stage: 0, step: 5}, receiver: {stage: 0, step: 13}};
  const jsonPositions = {producer: {stage: 1, step: 1}, receiver: {stage: 1, step: 3}};
  const expectedCases = new Map([
    ['f-m1-w0', {format: 'aql', positions: aqlPositions}],
    ['f-m1-w1', {format: 'aql', positions: aqlPositions}],
    ['f20-14-j-m1-w0', {format: 'json', positions: jsonPositions}],
    ['f20-14-j-m1-w1', {format: 'json', positions: jsonPositions}],
  ]);
  const cases = installedRunShapes.cases.filter(item => 'dependentModel' in item);
  assert.deepEqual(cases.map(item => item.name).sort(), [...expectedCases.keys()].sort());
  for (const item of cases) {
    const expected = expectedCases.get(item.name);
    assert(expected && 'dependentModel' in item && item.dependentModel);
    assert.equal(item.format, expected.format);
    const positions = item.dependentModel;
    assert.deepEqual(positions, expected.positions);
    if (item.format === 'aql') {
      const pipeline = item.source.split('|>').map(step => step.trim());
      const inferences = pipeline.filter(step => step.startsWith('INFER '));
      assert.deepEqual(inferences, [
        'INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) KEEP (id) AS assessment',
        'INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) AS assessment',
      ]);
      const between = pipeline.slice(pipeline.indexOf(inferences[0]) + 1, pipeline.indexOf(inferences[1]));
      assert.deepEqual(between.filter(step => step.startsWith('SELECT ')), ['SELECT id, assessment.outcome AS text']);
    } else {
      const {stages} = JSON.parse(item.source);
      assert.deepEqual(stages[positions.producer.stage].steps[positions.producer.step].infer, {
        contract: 'model-task:first.v1', key: 'id', input: {text: {field: 'text'}},
      });
      assert.deepEqual(stages[positions.receiver.stage].steps[positions.receiver.step].infer, {
        contract: 'model-task:first.v1', key: 'id', input: {text: {field: 'outcome'}},
      });
      const undeclared = installedRunShapes.modelImports.find(candidate => candidate.name === item.name + '-undeclared');
      assert(undeclared);
      assert.equal(undeclared.source, item.source);
      assert(!Object.hasOwn(undeclared, 'dependentModel'));
      assert.deepEqual(undeclared.expectedPosts, []);
    }
    assert.deepEqual(nativeDependentModelOutputPolicy(original, original, positions), {
      version: 'actql-local-model-output-policy/0.1', receiving_profile_cid: original.profile,
      receiving_task_cid: original.task, inputs: [{input_index: 0,
        producer_stage: expected.positions.producer.stage, producer_step: expected.positions.producer.step,
        producer_task_cid: original.task, producer_binding_cid: original.binding, producer_schema_cid: original.outputSchema,
        producer_profile_cid: original.profile, receiving_binding_cid: original.binding, classification: 'internal'}],
    });
    assert.throws(() => nativeDependentModelOutputPolicy(original, original, {
      ...positions, receiver: positions.producer,
    }), {code: 'ERR_ASSERTION'});
    assert.throws(() => nativeDependentModelOutputPolicy(original, original, {
      producer: positions.receiver, receiver: positions.producer,
    }), {code: 'ERR_ASSERTION'});
    for (const property of ['profile', 'binding', 'outputSchema'] as const) {
      assert.throws(() => nativeDependentModelOutputPolicy(original, {...original, [property]: identity('foreign')}, positions),
        {code: 'ERR_ASSERTION'});
    }
  }
});

test('Native File and Model named Results select two different checked producer ports', () => {
  const firstTask = 'model-task:churn-risk.v1';
  const secondTask = 'model-task:churn-risk-confirm.v1';
  const one = nativeJoinedModelRun(firstTask, secondTask);
  const named = nativeJoinedModelRun(firstTask, secondTask, {includeReview: true});
  assert.deepEqual(named.program.stages, one.program.stages);
  assert.deepEqual(named.expectedRows, one.expectedRows);
  assert.deepEqual(named.program.results, {
    answer: {from: {stage: 'combined', result: 'rows'}},
    review: {from: {stage: 'first', result: 'rows'}},
  });
  assert.deepEqual(named.additionalResults, {review: [{
    id: 'joined-1', outcome: 'ok', value: {level: 'low', reason: 'independent first Model reply'},
  }]});
  assert.deepEqual(one.additionalResults, {});
});

const attempt = (tag: number, digit: string, ordinal = 0): Event =>
  ({tag, identity: 'sha256:' + digit.repeat(64), ordinal} as Event);

test('Native terminal Model observes typed schema rejection after the same returned response', () => {
  const rejected = nativeModelTerminalCases.find(({status}) => status === 200)!;
  const gateway = nativeModelTerminalCases.find(({status}) => status === 503)!;
  const returned = [0, 1, 2].map(tag => attempt(tag, 'a'));
  const failed = attempt(3, 'a');
  assert.deepEqual(requireNativeTerminalModelAttempt([...returned, failed], rejected), [failed.identity]);
  assert.deepEqual(requireNativeTerminalModelAttempt(returned, gateway), [failed.identity]);
  for (const events of [
    returned, [...returned, attempt(3, 'b')], [...returned, failed, failed], [...returned, attempt(3, 'a', 1)],
  ]) assert.throws(() => requireNativeTerminalModelAttempt(events, rejected), {code: 'ERR_ASSERTION'});
  assert.throws(() => requireNativeTerminalModelAttempt([...returned, failed], gateway), {code: 'ERR_ASSERTION'});
  assert.throws(() => requireModelAttempts([...returned, failed], 1), {code: 'ERR_ASSERTION'});
});

test('Native Model observations preserve individual attempt order under interleaving', () => {
  assert.deepEqual(requireModelAttempts([
    attempt(0, 'a'), attempt(0, 'b'), attempt(1, 'a'), attempt(1, 'b'), attempt(2, 'b'), attempt(2, 'a'),
  ], 2), ['sha256:' + 'a'.repeat(64), 'sha256:' + 'b'.repeat(64)]);
});

test('Native Model observations refuse a second send, a foreign row and an incomplete attempt', () => {
  assert.throws(() => requireModelAttempts([
    attempt(0, 'a'), attempt(1, 'a'), attempt(1, 'a'), attempt(2, 'a'),
  ], 1), {name: 'AssertionError'});
  assert.throws(() => requireModelAttempts([
    attempt(0, 'a'), attempt(1, 'a', 1), attempt(2, 'a'),
  ], 1), {name: 'AssertionError'});
  assert.throws(() => requireModelAttempts([
    attempt(0, 'a'), attempt(1, 'a'), attempt(2, 'a'), attempt(0, 'b'), attempt(1, 'b'),
  ], 2), {name: 'AssertionError'});
});

function deliveryFixture({receiverRateLimited = false, includeReview = false, aliasesAnswer = false} = {}) {
  const fixture = receiverRateLimited ? nativeDependentModelRun('test-a', 'test-b', {receiverRateLimited}) :
    nativeJoinedModelRun('test-a', 'test-b', {includeReview});
  const {expectedRows: rows, finalResultPolicy, additionalResults = {}} = fixture;
  const runId = identity('public run');
  const definition = identity('original definition');
  const invocation = identity('original invocation');
  const policyCid = identity(finalResultPolicy);
  const artifact = seal({version: 'actql-result-artifact/0.1', invocation_cid: invocation,
    actual_completeness: 'complete', actual_row_count: 1, effective_data_policy_cid: policyCid,
    result_schema_cid: identity('joined Result schema'),
    logical_result_cid: identity('typed original row')}, 'result_artifact_cid');
  const results: Record<string, typeof artifact> = {answer: artifact};
  if (includeReview) {
    results.review = aliasesAnswer ? artifact : seal({
      version: 'actql-result-artifact/0.1', invocation_cid: invocation,
      actual_completeness: 'complete', actual_row_count: 1, effective_data_policy_cid: policyCid,
      result_schema_cid: identity('first Model Result schema'),
      logical_result_cid: identity('first Model typed original row'),
    }, 'result_artifact_cid');
  }
  const names = Object.keys(results);
  const manifest = seal({version: 'actql-result-manifest/0.1', run_definition_cid: definition,
    invocation_cid: invocation, results}, 'result_manifest_cid');
  const sourceEvidence = [identity('accounts'), identity('usage')];
  const modelEvidence = [identity('first model'), identity('second model')];
  const observedModels = receiverRateLimited ? modelEvidence.slice(0, 1) : modelEvidence;
  const runReceipt = seal({version: 'actql-run-receipt/0.1', invocation_cid: invocation,
    result_manifest_cid: manifest.result_manifest_cid, result_manifest: manifest, result_artifacts: manifest.results,
    source_evidence_cids: sourceEvidence,
    external_observation_evidence: [
      ...sourceEvidence.map(evidence_cid => ({kind: 'source_lookup', evidence_cid})),
      ...observedModels.map(evidence_cid => ({kind: 'model_invocation', evidence_cid})),
    ]}, 'receipt_identity_cid');
  const expectedResults: Record<string, readonly unknown[]> = {answer: rows, ...additionalResults};
  const outputs = Object.fromEntries(names.map(name => [name, {
    path: `/original/${name}-outside-host.jsonl`,
    payload: Buffer.from(expectedResults[name].map(row => JSON.stringify(row) + '\n').join('')),
  }]));
  const deliveries = names.map(name => {
    const {path, payload} = outputs[name];
    const resultCid = results[name].result_artifact_cid;
    const receipt = seal({version: 'actql-result-delivery-receipt/0.1', run_definition_cid: definition,
      invocation_cid: invocation, result_artifact_cid: resultCid,
      result_manifest_cid: manifest.result_manifest_cid, result_name: name,
      delivered_byte_count: payload.length, delivered_sha256: hash(payload)}, 'result_delivery_receipt_cid');
    return {run_id: runId, status: 'delivered', receipt,
      request: {result: name, result_cid: resultCid, format: 'jsonl', path}};
  });
  const now = '2026-11-26T04:59:44.607Z';
  const report = {version: 'actql-cli-run-response/0.1', delivery_status: 'delivered',
    run: {run_id: runId, status: 'succeeded', updated_at: now, result_available: false,
      next_action: {kind: 'refresh_availability', results: names},
      result_availability: Object.fromEntries(names.map(name =>
        [name, {state: 'unknown', reason: 'verification_pending', observed_at: now}]))},
    deliveries};
  const custody = {definition, runId, observed: modelEvidence.map((evidenceCid, index) => ({
    task: index === 0 ? 'test-a' : 'test-b',
    evidence: receiverRateLimited && index === 1 ?
      [{role: 'model_raw_response', evidenceCid: identity('receiver rejected Raw')}] :
      [{role: 'model_invocation_evidence', evidenceCid}],
  }))};
  return {report, runReceipt, outputs, rows, policyCid, custody, additionalResults,
    failedModelTask: receiverRateLimited ? 'test-b' : null};
}

test('Native JOIN delivery verifies the typed file independently of the saved Run availability projection', () => {
  const fixture = deliveryFixture();
  const result = requireNativeJoinedDelivery(fixture);
  assert.equal(result.bytes, fixture.outputs.answer.payload.length);
  assert.equal(result.sha256, hash(fixture.outputs.answer.payload));
  assert.equal(result.runReceiptCid, fixture.runReceipt.receipt_identity_cid);
});

test('dependent JOIN delivery proves B RateLimit in the typed Result without a successful B invocation', () => {
  const fixture = deliveryFixture({receiverRateLimited: true});
  const {program, expectedReceiverInput} = nativeDependentModelRun('test-a', 'test-b', {receiverRateLimited: true});
  const [, producer, receiver] = program.stages;
  assert.equal(producer.steps[1].infer.on_non_success, 'fail');
  assert.equal(receiver.steps[1].infer.on_non_success, 'outcomes');
  assert.deepEqual(receiver.steps[1].infer.input, {prior: {field: 'value'}});
  const [row] = fixture.rows;
  assert.deepEqual(expectedReceiverInput, {prior: row.first_value});
  assert.deepEqual([row.first_outcome, row.second_outcome, row.second_value], ['ok', 'failed:rate_limit', null]);
  assert.equal(requireNativeJoinedDelivery(fixture).bytes, fixture.outputs.answer.payload.length);
  const [first, second] = fixture.custody.observed;
  const inventedSuccess = {role: 'model_invocation_evidence', evidenceCid: identity('foreign B')};
  for (const evidence of [[], [...second.evidence, inventedSuccess]]) {
    const custody = {...fixture.custody, observed: [first, {...second, evidence}]};
    assert.throws(() => requireNativeJoinedDelivery({...fixture, custody}), {code: 'ERR_ASSERTION'});
  }
  const {receipt_identity_cid, ...body} = fixture.runReceipt;
  assert(receipt_identity_cid);
  const runReceipt = seal({...body, external_observation_evidence: [
    ...body.external_observation_evidence, {kind: 'model_invocation', evidence_cid: identity('invented B')},
  ]}, 'receipt_identity_cid');
  assert.throws(() => requireNativeJoinedDelivery({...fixture, runReceipt}), {code: 'ERR_ASSERTION'});
});

test('Native JOIN delivery requires the complete named inventory and refuses a reused Artifact', () => {
  const fixture = deliveryFixture({includeReview: true});
  const proof = requireNativeJoinedDelivery(fixture);
  assert.equal(proof.manifestCid, fixture.runReceipt.result_manifest_cid);
  assert.deepEqual(Object.keys(proof.namedDeliveries!), ['answer', 'review']);
  for (const [name, {resultCid, sha256}] of Object.entries(proof.namedDeliveries!)) {
    assert.equal(resultCid, fixture.runReceipt.result_manifest.results[name].result_artifact_cid);
    assert.equal(sha256, hash(fixture.outputs[name].payload));
  }
  assert.throws(() => requireNativeJoinedDelivery({...fixture, additionalResults: {}}),
    {code: 'ERR_ASSERTION'});
  assert.throws(() => requireNativeJoinedDelivery(deliveryFixture({includeReview: true, aliasesAnswer: true})),
    {code: 'ERR_ASSERTION'});
});

test('Native named JOIN delivery refuses an omitted, swapped or copied delivery', () => {
  const fixture = deliveryFixture({includeReview: true});
  const {report, outputs} = fixture;
  const [answer, review] = report.deliveries;
  for (const deliveries of [[answer], [answer, answer], [answer, {...review, receipt: answer.receipt}]]) {
    assert.throws(() => requireNativeJoinedDelivery({...fixture, report: {...report, deliveries}}),
      {code: 'ERR_ASSERTION'});
  }
  for (const altered of [
    {answer: outputs.answer},
    {answer: outputs.answer, review: {...outputs.review, path: outputs.answer.path}},
    {answer: outputs.answer, review: {...outputs.review, payload: outputs.answer.payload}},
  ]) {
    assert.throws(() => requireNativeJoinedDelivery({...fixture, outputs: altered as typeof outputs}), {code: 'ERR_ASSERTION'});
  }
  const payload = Buffer.from(outputs.review.payload.toString('utf8').replace('"low"', '"bad"'));
  assert.equal(payload.length, outputs.review.payload.length);
  const {result_delivery_receipt_cid: previous, ...receiptBody} = review.receipt;
  const receipt = seal({...receiptBody, delivered_sha256: hash(payload)}, 'result_delivery_receipt_cid');
  assert.notEqual(receipt.result_delivery_receipt_cid, previous);
  assert.throws(() => requireNativeJoinedDelivery({
    ...fixture, outputs: {...outputs, review: {...outputs.review, payload}},
    report: {...report, deliveries: [answer, {...review, receipt}]},
  }), {code: 'ERR_ASSERTION'});
});

test('Native JOIN delivery refuses unsupported availability or unconfirmed delivery', () => {
  const fixture = deliveryFixture();
  const {report} = fixture;
  const {run, deliveries: [delivery]} = report;
  for (const observation of [
    {run: {...run, result_available: true}},
    {run: {...run, result_availability: {answer: {...run.result_availability.answer, reason: 'retention_expired'}}}},
    {run: {...run, next_action: {...run.next_action, results: ['foreign']}}},
    {delivery_status: 'pending'},
    {deliveries: [{...delivery, status: 'pending'}]},
  ]) {
    assert.throws(() => requireNativeJoinedDelivery({...fixture, report: {...report, ...observation}}),
      {code: 'ERR_ASSERTION'});
  }
});

test('Native JOIN delivery refuses foreign originals and matching-size changes', () => {
  const fixture = deliveryFixture();
  const [delivery] = fixture.report.deliveries;
  const {result_delivery_receipt_cid: prior, ...oldReceipt} = delivery.receipt;
  assert(prior);
  const foreignReceipt = seal({...oldReceipt, result_artifact_cid: identity('same rows, different artifact')},
    'result_delivery_receipt_cid');
  const foreign = {...fixture.report, deliveries: [{...delivery, receipt: foreignReceipt}]};
  assert.throws(() => requireNativeJoinedDelivery({...fixture, report: foreign}), {code: 'ERR_ASSERTION'});
  const {payload, path} = fixture.outputs.answer;
  const changed = Buffer.from(payload.toString('utf8').replace('joined-1', 'joined-2'));
  assert.equal(changed.length, payload.length);
  const outputs = {answer: {path, payload: changed}};
  assert.throws(() => requireNativeJoinedDelivery({...fixture, outputs}), {code: 'ERR_ASSERTION'});
  const wrongRowsReceipt = seal({...oldReceipt, delivered_sha256: hash(changed)}, 'result_delivery_receipt_cid');
  const wrongRows = {...fixture.report, deliveries: [{...delivery, receipt: wrongRowsReceipt}]};
  assert.throws(() => requireNativeJoinedDelivery({...fixture, outputs, report: wrongRows}),
    {code: 'ERR_ASSERTION'});
  assert.throws(() => requireNativeJoinedDelivery({...fixture, policyCid: identity('source-free policy')}),
    {code: 'ERR_ASSERTION'});
});

async function controlledModelReply<Result>(t: TestContext,
  inspect: (socket: Socket, reply: ServerResponse) => Result | Promise<Result>) {
  const observed = Promise.withResolvers<{custody?: Result; error?: Error}>();
  const server = createServer(async (incoming, reply) => {
    try {
      const chunks = [];
      for await (const chunk of incoming) chunks.push(chunk);
      assert.equal(Buffer.concat(chunks).toString('utf8'), 'original Model input');
      const custody = await dropNativeDependentModelReply(incoming, reply, () => inspect(incoming.socket, reply));
      observed.resolve({custody});
    } catch (error) {
      observed.resolve({error: error as Error});
      reply.destroy();
    }
  });
  t.after(async () => {
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
  });
  const listening = once(server, 'listening');
  server.listen({host: '127.0.0.1', port: 0});
  await listening;
  const client = request({host: '127.0.0.1', port: (server.address() as AddressInfo).port, method: 'POST'});
  const clientOutcome = new Promise<{error?: NodeJS.ErrnoException; status?: number}>(resolve => {
    client.once('error', error => resolve({error}));
    client.once('response', received => {received.resume(); resolve({status: received.statusCode});});
  });
  client.end('original Model input');
  return {client, clientOutcome, observed: observed.promise};
}

test('the controlled Model reply drop owns the still-open original socket and emits no response headers',
  {timeout: 5000}, async t => {
    const custody = {aSettlement: identity('original committed A'), bEntry: identity('original entered B')};
    const actor = await controlledModelReply(t, (socket, reply) => {
      assert.strictEqual(reply.socket, socket);
      assert.equal(reply.headersSent, false);
      assert.equal(socket.destroyed, false);
      return custody;
    });
    assert.strictEqual((await actor.observed).custody, custody);
    assert.equal((await actor.clientOutcome).error?.code, 'ECONNRESET');
  });

test('a Model peer disconnect during the custody read cannot count as the controlled reply drop',
  {timeout: 5000}, async t => {
    const started = Promise.withResolvers<void>();
    const actor = await controlledModelReply(t, async socket => {
      const closed = once(socket, 'close');
      started.resolve();
      await closed;
      return {aSettlement: identity('already completed A')};
    });
    await started.promise;
    actor.client.destroy();
    const {error} = await actor.observed;
    assert.match(error!.message, /disconnected or started a reply before the controlled drop/u);
    assert.equal((await actor.clientOutcome).error?.code, 'ECONNRESET');
  });

test('a Model reply which already started cannot count as the controlled reply drop', {timeout: 5000}, async t => {
  const actor = await controlledModelReply(t, (_socket, reply) => {
    reply.writeHead(200);
    reply.flushHeaders();
    return {aSettlement: identity('already completed A')};
  });
  const {error} = await actor.observed;
  assert.match(error!.message, /disconnected or started a reply before the controlled drop/u);
  await actor.clientOutcome;
});

test('the controlled Model reply drop preserves the original custody failure', {timeout: 5000}, async t => {
  const original = new Error('original scoped custody refusal');
  const actor = await controlledModelReply(t, async () => {throw original;});
  assert.strictEqual((await actor.observed).error, original);
  await actor.clientOutcome;
});
