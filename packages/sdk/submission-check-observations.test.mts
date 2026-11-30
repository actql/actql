import test, {type TestContext} from 'node:test';
import assert from 'node:assert/strict';
import * as sdk from './index.mjs';
import {checkReasonSchemaCid, checkOutcomeSchemaCid, validCheckOutcome,
  type ClientHostOperation, type WireClientBodyByOperation} from '@actql/client-wire';
import {submissionEpoch, originalSubmission, submissionAttempt} from './submission-fixture.mjs';

type Phase = 'not_accepted' | 'preparation_failed';
type Submit = WireClientBodyByOperation['submit-intent'];
type Lookup = WireClientBodyByOperation['lookup-submission'];
type Refusal = Pick<Submit, 'submissionRef' | 'intentCid'> & {
  kind: Phase; problem: {code: string; classification: string}; checkObservation?: unknown;
};
type ReportReason = {code: string; location?: unknown; facts?: unknown};
type ReportRequirement = ReportReason & {facts: {admission: {contract_schema_cid: string} & Record<string, unknown>}
  & Record<string, unknown>};
type Completed = Extract<sdk.CheckOutcome, {outcome: 'completed'}>;

function completed(value: sdk.CheckOutcome | undefined): Completed {
  assert.ok(value?.outcome === 'completed');
  return value;
}
function originalText(value: sdk.CheckOutcome, revision?: string) {
  const input = sdk.getCheckInput(value, 'source', revision);
  return input?.kind === 'text' ? input.text : undefined;
}
function publicProblem(value: unknown) {
  const explanation = sdk.explainSubmission(value);
  assert.ok(explanation && 'problem' in explanation);
  return explanation.problem;
}

import type {EmbeddedLocalOptions} from './host-port.mjs';
import type {RuntimeHostPort} from './internal/transport.mjs';

const connectSynchronous: (options: EmbeddedLocalOptions, port: RuntimeHostPort) =>
  ReturnType<typeof sdk.connectInProcess> = (options, port) =>
  Reflect.apply(sdk.connectInProcess, undefined, [options, port]);

const revision = 'rev:' + '4'.repeat(64);
const text = '/*😀*/\r\nSELECT';
const original = originalSubmission('syntax-original');
const location = {kind: 'text', document_id: 'source', revision,
  start_byte: 16, end_byte: 16, precision: 'exact'} as const;
const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'durable', scopeRef: 'submission-checks', capabilities: [], submissionEpoch,
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 2, maxBatchRetainedValueBytes: 2048}};
function observation(verdict = 'invalid') {
  const reasons: ReportReason[] = verdict === 'invalid'
    ? [{code: 'query_syntax_invalid', location: {...location}}] : [];
  const requirements: ReportRequirement[] = [];
  const limits: {code: string}[] = [];
  return {version: 'actql-check-outcome/0.1', reason_schema_cid: checkReasonSchemaCid,
    outcome_schema_cid: checkOutcomeSchemaCid, outcome: 'completed', report: {
      context_ref: 'ctx:original', scope: {kind: 'bound_input'}, verdict,
      runnable: verdict === 'verified' ? {verdict: 'yes', reasons: []} :
        {verdict: 'no', reasons: [{code: 'query_syntax_invalid'}]},
      inputs: [{document_id: 'source', kind: 'text', revision, byte_length: verdict === 'verified' ? 13 : 16}],
      reasons, requirements, coverage: {limits, unresolved: []}}};
}
type FixtureOptions = {phase?: Phase; change?: (checked: ReturnType<typeof observation>) => void; verified?: boolean};
async function fixture(t: TestContext, {phase = 'not_accepted', change = () => {}, verified = false}: FixtureOptions = {}) {
  const calls: ClientHostOperation[] = [];
  const client = await connectSynchronous({mode: 'local', owner: 'local'}, {perform(operation, body) {
    calls.push(operation);
    if (operation === 'connect') return profile;
    if ((operation as string) === 'close') return;
    assert.equal(operation, 'submit-intent');
    const submitted = body as Submit;
    const checked = observation(verified ? 'verified' : 'invalid'); change(checked);
    return submissionAttempt(submitted, {kind: phase, submissionRef: submitted.submissionRef, intentCid: submitted.intentCid,
      problem: {code: verified ? 'ClientProgramRejected' : 'ClientProgramInvalidInput',
        classification: verified ? 'operation_failed' : 'invalid_input'}, checkObservation: checked});
  }});
  t.after(() => client.close());
  let error;
  try {await client.startSource(verified ? 'SELECT 1 AS n' : text, {format: 'sql', submissionRef: original});}
  catch (cause) {error = cause;}
  assert.ok(error instanceof sdk.ClientError);
  return {error, calls};
}
for (const phase of ['not_accepted', 'preparation_failed'] as const) {
  test(`submission check binds original UTF-8 syntax bytes without changing ${phase}`, async t => {
    const {error, calls} = await fixture(t, {phase});
    assert.equal(sdk.getSubmissionOutcome(error)?.kind, phase, '[check-mutation:submission-check-phase]');
    const observed = sdk.getSubmissionCheckObservation(error);
    assert.match(error.message, /getSubmissionCheckObservation/);
    assert.match(error.message, /formatCheckOutcome/);
    assert.match(error.message, /ClientProgramInvalidInput/);
    assert.equal(error.message.includes(text), false, 'the passive pointer does not serialize original Source');
    assert.deepEqual(observed, observation(), '[check-mutation:submission-check-observation]');
    const checked = completed(observed);
    assert.equal(originalText(checked, revision), text);
    assert.deepEqual(sdk.resolveCheckTextRange(checked, location)?.range,
      {start: {line: 1, character: 6}, end: {line: 1, character: 6}},
      '[check-mutation:submission-check-position]');
    const originalInput = sdk.getCheckInput(checked, 'source');
    assert.ok(originalInput?.kind === 'text');
    assert.equal(sdk.resolveCheckTextRange(checked, location,
      {...originalInput, text: 'SELECT 1'}), undefined);
    assert.equal(sdk.getCheckInput(structuredClone(checked), 'source'), undefined);
    assert.equal(sdk.getSubmissionCheckObservation(structuredClone(error)), undefined);
    assert.equal(Object.hasOwn(sdk.getSubmissionOutcome(error)!, 'checkObservation'), false);
    assert.deepEqual(calls, ['connect', 'submit-intent']);
  });
}
for (const [name, change] of [
  ['wrong original byte length', checked => {checked.report.inputs[0].byte_length = 17;}],
  ['split UTF-8 scalar', checked => {checked.report.reasons[0].location = {...location, start_byte: 3, end_byte: 4};}],
] satisfies readonly [string, NonNullable<FixtureOptions['change']>][]) {
  test(`submission check refuses ${name} without acquiring report custody`, async t => {
    const {error} = await fixture(t, {change});
    assert.equal(error.code, 'SubmissionUnknown', '[check-mutation:submission-check-binding]');
    assert.equal(sdk.getSubmissionOutcome(error), undefined);
    assert.equal(typeof sdk.getSubmissionCheckObservation, 'function');
    assert.equal(sdk.getSubmissionCheckObservation(error), undefined);
    assert.deepEqual(sdk.getSubmissionInput(error)?.input, {text, format: 'sql'});
  });
}
test('verified checking does not convert accepted preparation failure into execution success', async t => {
  const {error} = await fixture(t, {phase: 'preparation_failed', verified: true});
  assert.equal(sdk.getSubmissionOutcome(error)?.kind, 'preparation_failed', '[check-mutation:submission-check-phase]');
  assert.equal(completed(sdk.getSubmissionCheckObservation(error)).report.verdict, 'verified');
  assert.equal(sdk.explainSubmission(error)?.observation, 'preparation_failed');
});

test('reused submission replies preserve each owned source observation', async t => {
  const shared = observation();
  let call = 0;
  const client = await connectSynchronous({mode: 'local', owner: 'local'}, {perform(operation, body) {
    if (operation === 'connect') return profile;
    if ((operation as string) === 'close') return;
    assert.equal(operation, 'submit-intent');
    const submitted = body as Submit;
    if (++call === 2) {
      shared.report.inputs[0] = {document_id: 'source', kind: 'text',
        revision: 'rev:' + '5'.repeat(64), byte_length: 6};
      shared.report.reasons[0].location = {...location, revision: 'rev:' + '5'.repeat(64),
        start_byte: 6, end_byte: 6};
    }
    return submissionAttempt(submitted, {kind: 'not_accepted', submissionRef: submitted.submissionRef, intentCid: submitted.intentCid,
      problem: {code: 'ClientProgramInvalidInput', classification: 'invalid_input'}, checkObservation: shared});
  }});
  t.after(() => client.close());
  const errors: unknown[] = [];
  for (const [source, nonce] of [[text, 'first-source'], ['SELECT', 'second-source']]) {
    try {await client.startSource(source, {format: 'sql', submissionRef: originalSubmission(nonce)});}
    catch (error) {errors.push(error);}
  }
  assert.equal(errors.length, 2);
  const first = completed(sdk.getSubmissionCheckObservation(errors[0]));
  const second = completed(sdk.getSubmissionCheckObservation(errors[1]));
  assert.notEqual(first, second);
  assert.equal(originalText(first), text,
    '[check-mutation:submission-check-reuse]');
  assert.equal(originalText(second), 'SELECT');
  assert.deepEqual(sdk.resolveCheckTextRange(first, first.report.reasons[0].location)?.range,
    {start: {line: 1, character: 6}, end: {line: 1, character: 6}});
  assert.equal(Object.isFrozen(shared), false);
});

for (const phase of ['not_accepted', 'preparation_failed'] as const) {
  test(`missing submission requirements bind pre-await declarations without changing ${phase}`, async t => {
    const source = 'SELECT @x AS n';
    const declarations = {x: {type: 'number'}};
    const declarationRevision = 'rev:' + '6'.repeat(64);
    const requirement = {code: 'parameter_value_required', facts: {
      parameter: 'x', expected_type: 'number', admission: {
        kind: 'parameter_declaration',
        contract_schema_cid: 'sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1',
        contract: {nullable: false, type: 'number'},
        constraints: [{kind: 'numeric', path: [], integer: false}], supplier: 'caller'}},
      location: {kind: 'structured', document_id: 'parameter_declarations',
        revision: declarationRevision, pointer: '/x'} as const};
    const report = {version: 'actql-check-outcome/0.1', reason_schema_cid: checkReasonSchemaCid,
      outcome_schema_cid: checkOutcomeSchemaCid, outcome: 'completed', report: {
        context_ref: 'ctx:missing-original', scope: {kind: 'bound_input'}, verdict: 'undetermined',
        runnable: {verdict: 'no', reasons: [{code: 'bound_values_missing'}, {code: 'parameter_value_required'}]},
        // Independently counted ASCII JSON and source byte lengths.
        inputs: [{document_id: 'source', kind: 'text', revision, byte_length: 14},
          {document_id: 'parameter_declarations', kind: 'structured',
            revision: declarationRevision, byte_length: 23}],
        reasons: [], requirements: [requirement],
        coverage: {limits: [{code: 'bound_values_missing'}], unresolved: []}}};
    let entered!: (request: Submit) => void, release!: (outcome: Refusal) => void;
    const dispatched = new Promise<Submit>(resolve => {entered = resolve;});
    const response = new Promise<Refusal>(resolve => {release = resolve;});
    const client = await connectSynchronous({mode: 'local', owner: 'local'}, {perform(operation, body) {
      if (operation === 'connect') return profile;
      if ((operation as string) === 'close') return;
      assert.equal(operation, 'submit-intent');
      const submitted = body as Submit;
      entered(submitted);
      return response.then(outcome => submissionAttempt(submitted, outcome));
    }});
    t.after(() => client.close());
    const pending = client.startSource(source, {format: 'sql', parameterDeclarations: declarations,
      submissionRef: originalSubmission(`missing-${phase}`)});
    const request = await dispatched;
    declarations.x.type = 'string';
    release({kind: phase, submissionRef: request.submissionRef, intentCid: request.intentCid,
      problem: {code: 'ClientProgramNeedsInputs', classification: 'requirements'}, checkObservation: report});
    let error;
    try {await pending;} catch (cause) {error = cause;}
    assert.equal(sdk.getSubmissionOutcome(error)?.kind, phase, '[check-mutation:submission-missing-phase]');
    const observed = sdk.getSubmissionCheckObservation(error);
    const verdict = observed?.outcome === 'completed' ? observed.report.verdict : undefined;
    assert.equal(verdict, 'undetermined', '[check-mutation:submission-missing-verdict]');
    const checked = completed(observed);
    assert.deepEqual(checked.report.requirements, [requirement], '[check-mutation:submission-missing-requirement]');
    const owned = sdk.getCheckInput(checked, 'parameter_declarations');
    assert.ok(owned?.kind === 'structured');
    assert.deepEqual(owned.value, {x: {type: 'number'}}, '[check-mutation:submission-missing-custody]');
    const resolved = sdk.resolveCheckLocation(checked, requirement.location);
    assert.ok(resolved?.kind === 'structured' && resolved.input.kind === 'structured');
    assert.equal(resolved.input, owned);
    assert.equal(resolved.pointer, '/x');
    assert.equal((resolved.input.value as {x: {type: string}}).x.type, 'number');
    assert.equal(sdk.resolveCheckLocation(checked, {...requirement.location, revision}), undefined);
    assert.equal(sdk.getCheckInput(structuredClone(checked), 'parameter_declarations'), undefined);
    assert.deepEqual(sdk.getCheckParameterAdmission(checked, 'x'), requirement.facts.admission);
    assert.equal(sdk.getCheckRequirementFrontier(checked)?.requirements.length, 1);
    assert.equal(sdk.equalCheckRequirementFrontiers(checked, structuredClone(checked)), undefined);
    assert.equal(declarations.x.type, 'string');
  });
}

for (const phase of ['not_accepted', 'preparation_failed'] as const) {
  test(`submission requirements reject the old admission pin without acquiring ${phase} facts`, async t => {
    let currentPinVerified = false;
    const {error, calls} = await fixture(t, {phase, change(checked) {
      checked.report.verdict = 'undetermined';
      checked.report.runnable = {verdict: 'no',
        reasons: [{code: 'bound_values_missing'}, {code: 'parameter_value_required'}]};
      checked.report.reasons = [];
      checked.report.coverage.limits = [{code: 'bound_values_missing'}];
      checked.report.requirements = [{code: 'parameter_value_required', facts: {
        parameter: 'x', expected_type: 'number', admission: {
          kind: 'parameter_declaration',
          contract_schema_cid: 'sha256:02859499357530af0ae58e4f2958d1c8fa48f957b86b0a2976dad43bed99b551',
          contract: {nullable: false, type: 'number'},
          constraints: [{kind: 'numeric', path: [], integer: false}], supplier: 'caller'}}}];
      assert.equal(validCheckOutcome(checked), false);
      const current = structuredClone(checked);
      current.report.requirements[0].facts.admission.contract_schema_cid =
        'sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1';
      assert.equal(validCheckOutcome(current), true, 'Only the reviewed admission pin differs');
      currentPinVerified = true;
    }});
    assert.equal(currentPinVerified, true, 'The current-pin positive control must complete outside transport error handling');
    assert.equal(error.code, 'SubmissionUnknown');
    assert.equal(sdk.getSubmissionOutcome(error), undefined);
    assert.equal(sdk.getSubmissionCheckObservation(error), undefined);
    const input = sdk.getSubmissionInput(error)?.input;
    assert.ok(input && typeof input === 'object' && 'text' in input);
    assert.equal(input.text, text);
    assert.deepEqual(calls, ['connect', 'submit-intent']);
  });
}

for(const phase of ['not_accepted','preparation_failed'] as const) {
  test(`compatible work code public display and reference lookup preserve ${phase}`,async t=>{
    const calls: ClientHostOperation[] = [], problem={code:'ClientProgramRuntimeFragmentWorkLimit',classification:'operation_failed'};
    let saved: Refusal | undefined;
    const port: RuntimeHostPort = {perform(operation, body) {
      calls.push(operation);
      if(operation==='connect')return profile;
      if ((operation as string) === 'close') return;
      if(operation==='lookup-submission')return structuredClone(saved);
      assert.equal(operation,'submit-intent');
      const submitted = body as Submit;
      saved={kind:phase,submissionRef:submitted.submissionRef,intentCid:submitted.intentCid,problem};
      return submissionAttempt(submitted,saved);
    }};
    const first=await connectSynchronous({mode:'local',owner:'local'},port);
    t.after(()=>first.close());
    let error;try{await first.startSource('SELECT 1 AS n',{format:'sql',submissionRef:original});}catch(cause){error=cause;}
    assert.ok(error instanceof sdk.ClientError);
    assert.equal(error.code,phase==='not_accepted'?'SubmissionNotAccepted':'SubmissionPreparationFailed');
    assert.equal(error.message,`${error.code}: phase=${phase}; problem=${problem.code}`);
    assert.equal(sdk.getSubmissionCheckObservation(error),undefined);
    assert.deepEqual(publicProblem(error),problem);
    for(const format of ['text','html','json'] as const) {
      assert.match(sdk.formatSubmission(error,{format})!,/ClientProgramRuntimeFragmentWorkLimit/);
    }
    const second=await connectSynchronous({mode:'local',owner:'local'},port);
    t.after(()=>second.close());
    assert.ok(saved);
    const observed=await second.lookupSubmission(saved.submissionRef);
    assert.deepEqual(observed,saved);
    assert.deepEqual(calls,['connect','submit-intent','connect','lookup-submission']);
  });
}

for (const [problemCode, classification, source, reason] of [
  ['ClientProgramTimestampPatternInvalid', 'invalid_input',
    "SELECT PARSE_TIMESTAMP('%Y-%m-%d', '2026-01-02') AS x", 'query_expression_invalid'],
  ['ClientProgramAggregateOrderRequired', 'invalid_input',
    "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL SELECT 2 AS n, 'b' AS s, 20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) SELECT STRING_AGG(s, ',') AS x FROM t", 'query_syntax_invalid'],
  ['ClientProgramOrderUnresolved', 'operation_failed',
    "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL SELECT 2 AS n, 'b' AS s, 20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) SELECT ARRAY_AGG(n ORDER BY n) AS x FROM t", 'program_invalid'],
]) {
  test(`SQL cause ${problemCode} stays public with its original report phase and retained identity`, async t => {
    // Explicit Host wire ports qualify the public SDK binding/presentation,
    // not a new Common parser, Host admission or durable Saved execution.
    for (const phase of ['not_accepted', 'preparation_failed'] as const) {
      const calls: ClientHostOperation[] = [], problem = {code: problemCode, classification};
      const reference = originalSubmission(`${problemCode}-${phase}`);
      let saved: Refusal | undefined;
      const checked = observation();
      checked.report.inputs[0].byte_length = new TextEncoder().encode(source).byteLength;
      checked.report.reasons = [{code: reason,
        ...(reason === 'query_expression_invalid' ? {facts: {issue: 'invalid_arguments'}} : {})}];
      checked.report.runnable.reasons = [{code: reason}];
      assert.equal(validCheckOutcome(checked), true);
      const port: RuntimeHostPort = {perform(operation, body) {
        calls.push(operation);
        if (operation === 'connect') return profile;
        if ((operation as string) === 'close') return;
        if (operation === 'lookup-submission') {
          assert.deepEqual((body as Lookup).submissionRef, reference);
          return structuredClone(saved);
        }
        assert.equal(operation, 'submit-intent');
        const submitted = body as Submit;
        assert.deepEqual(submitted.submissionRef, reference);
        assert.equal((submitted.input as {text: string}).text, source);
        saved = {kind: phase, submissionRef: submitted.submissionRef, intentCid: submitted.intentCid, problem};
        return submissionAttempt(submitted, {...saved,
          ...(phase === 'not_accepted' ? {checkObservation: checked} : {})});
      }};
      const first = await connectSynchronous({mode: 'local', owner: 'local'}, port);
      t.after(() => first.close());
      const pending = first.startSource(source, {format: 'sql', submissionRef: reference});
      assert.deepEqual(sdk.getSubmissionInput(pending)?.submissionRef, reference);
      let error: sdk.ClientError | undefined;
      await assert.rejects(pending, cause => {
        assert.ok(cause instanceof sdk.ClientError);
        error = cause;
        return cause.code === (phase === 'not_accepted' ? 'SubmissionNotAccepted' : 'SubmissionPreparationFailed');
      });
      assert.ok(error);
      assert.deepEqual(sdk.getSubmissionOutcome(error), saved);
      assert.deepEqual(publicProblem(error), problem);
      assert.equal(error.message.includes(`problem=${problemCode}`), true);
      for (const format of ['text', 'html', 'json'] as const) {
        assert.equal(sdk.formatSubmission(error, {format})?.includes(problemCode), true);
      }
      if (phase === 'not_accepted') {
        const report = sdk.getSubmissionCheckObservation(error);
        assert.deepEqual(report, checked);
        assert.equal(originalText(completed(report), revision), source);
      } else assert.equal(sdk.getSubmissionCheckObservation(error), undefined);
      assert.equal(sdk.getSubmissionOutcome({...error}), undefined);
      const second = await connectSynchronous({mode: 'local', owner: 'local'}, port);
      t.after(() => second.close());
      const retained = await second.lookupSubmission(reference);
      assert.deepEqual(retained, saved); assert.ok(retained);
      assert.equal((retained as {checkObservation?: unknown}).checkObservation, undefined);
      assert.deepEqual(calls, ['connect', 'submit-intent', 'connect', 'lookup-submission']);
    }
  });
}
