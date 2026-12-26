import type {TestContext} from 'node:test';
import type {CheckOutcome, ClientError as SdkFailure} from './index.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {connectInProcess} from './host-port.mjs';
import {connect, ClientError, explainCheckFailure, getCheckFailureInput, getCheckInput,
  explainCheckOutcome, resolveCheckLocation} from './index.mjs';

const fixture = JSON.parse(readFileSync(new URL(
  '../client-wire/fixtures/check-default-type.invalid.json', import.meta.url), 'utf8'));
const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'volatile', scopeRef: 'protocol-fixture', capabilities: [],
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024,
    maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096, maxRows: 10,
    maxBatchRows: 3, maxBatchRetainedValueBytes: 1024}};
const capture = async (promise: Promise<unknown>) => {
  try { await promise; assert.fail('Expected protocol rejection'); }
  catch (error) { assert.equal((error as SdkFailure).code, 'InvalidHostCheckOutcome'); return error as {-readonly [K in keyof SdkFailure]: SdkFailure[K]} & {kind?: string; severity?: string; problem?: string}; }
};
async function client(t: TestContext, reply: (body: Record<string, unknown>) => unknown) {
  const calls: {operation: string; body: Record<string, unknown>}[] = [];
  const value = await connectInProcess({mode: 'local', owner: 'local'}, {
    async perform(operation: string, body: Record<string, unknown>) {
      calls.push({operation, body});
      if (operation === 'connect') return profile;
      if (operation === 'check') return reply(body);
      if (operation !== 'close') assert.fail('Unexpected operation');
    },
  });
  t.after(() => value.close());
  return {value, calls};
}
const admittedHeader = () => ({version: fixture.version,
  reason_schema_cid: fixture.reason_schema_cid, outcome_schema_cid: fixture.outcome_schema_cid});

test('check protocol failures distinguish unknown outcomes from malformed known facts and pins', async t => {
  for (const [reply, kind, problem] of [
    [{...admittedHeader(), outcome: 'private-future-outcome', report: {verdict: 'verified'}},
      'uninterpretable', 'unknown_outcome'],
    [{...fixture, report: {...fixture.report, reasons: [{code: 'query_lexical_invalid', facts: {issue: 42}}]}},
      'protocol_failure', 'malformed_response'],
    [{...admittedHeader(), outcome: 'completed'}, 'protocol_failure', 'malformed_response'],
    [{...admittedHeader(), outcome: 'future', outcome_schema_cid: `sha256:${'0'.repeat(64)}`},
      'protocol_failure', 'contract_mismatch'],
    [{...admittedHeader(), outcome: 'future', reason_schema_cid: undefined},
      'protocol_failure', 'malformed_response'],
    [null, 'protocol_failure', 'malformed_response'],
  ]) {
    const {value, calls} = await client(t, () => reply);
    const error = await capture(value.check('SELECT 1 AS n', {kind: 'text', scope: 'bound_input', format: 'sql'}));
    const view = explainCheckFailure(error);
    assert.deepEqual({kind: view!.kind, problem: view!.problem}, {kind, problem},
      '[check-mutation:protocol-failure-kind]');
    assert.equal(calls.filter(call => call.operation === 'check').length, 1);
    for (const field of ['verdict', 'report', 'scope', 'contextRef', 'correlationRef', 'next', 'ref']) {
      assert.equal(Object.hasOwn(view!, field), false);
    }
    assert.equal(explainCheckOutcome(error), undefined);
    assert.equal(getCheckInput(error as unknown as CheckOutcome, 'source'), undefined);
    assert.equal(resolveCheckLocation(error as unknown as CheckOutcome, fixture.report.reasons[0].location), undefined);
  }
});

test('check accepts supported reason facts and rejects malformed facts at the SDK boundary', async t => {
  for (const [reason, changes] of [
    [{code: 'query_frame_invalid', facts: {issue: 'invalid_bounds'}},
      [undefined, {}, {issue: 'reversed_preceding'},
        {issue: 'invalid_bounds', requirement_index: 0}, {issue: 'expected_boolean'}]],
    [{code: 'operation_parameter_invalid', facts: {parameter: 'before', domain: 'positive_safe_integer'}},
      [undefined, {}, {parameter: 'before', domain: 'private_domain'},
        {parameter: 'before', domain: 'positive_safe_integer', requirement_index: 0},
        {parameter: 'before', domain: 'positive_safe_integer', value: 'private-value'}]],
    [{code: 'expression_type_mismatch', facts: {expected_type: 'number'}},
      [undefined, {}, {expected_type: 'private-field'},
        {expected_type: 'number', actual_value: 'secret'}, {expected_type: 'number', parameter: 'private'}]],
  ] as const) {
    const report = {...fixture.report, inputs: [fixture.report.inputs[0]],
      runnable: {verdict: 'no', reasons: [{code: reason.code}]}};
    let reply = {...fixture, report: {...report, reasons: [reason]}};
    const {value, calls} = await client(t, () => reply);
    const check = () => value.check('SELECT 1 AS n', {kind: 'text', scope: 'bound_input', format: 'sql'});
    const accepted = await check();
    assert.equal(accepted.outcome, 'completed');
    if (accepted.outcome === 'completed') assert.deepEqual(accepted.report.reasons, [reason]);
    for (const facts of changes) {
      reply = {...fixture, report: {...report, reasons: [{code: reason.code, facts}]}};
      const error = await capture(check());
      assert.equal(explainCheckFailure(error)?.problem, 'malformed_response');
    }
    assert.equal(calls.filter(call => call.operation === 'check').length, changes.length + 1);
  }
});

test('check rejects malformed Host requirements and text locations at the SDK boundary', async t => {
  for (const [name, input, requirementChanges] of [
    ['capacity-required', 'SELECT 1 AS n', [
      {supplier: 'caller'}, {schema_cid: `sha256:${'0'.repeat(64)}`}, {private_policy: 'private-setting'}]],
    ['numeric-profile-required', 'SELECT SUM(1) AS n', [
      {profile_cid: `sha256:${'0'.repeat(64)}`}, {supplier: 'caller'}, {contributors: 'private-values'}]],
  ] as const) {
    const original = JSON.parse(readFileSync(new URL(
      `../client-wire/fixtures/check-${name}.json`, import.meta.url), 'utf8'));
    let reply = original;
    const {value} = await client(t, () => reply);
    const check = () => value.check(input, {kind: 'text', scope: 'bound_input', format: 'sql'});
    const accepted = await check();
    assert.equal(accepted.outcome, 'completed');
    if (accepted.outcome === 'completed') {
      assert.deepEqual(accepted.report.requirements, original.report.requirements);
    }
    const [requirement] = original.report.requirements;
    const source = original.report.inputs[0];
    const location = {kind: 'text', document_id: 'source', revision: source.revision,
      precision: 'exact', start_byte: 0, end_byte: 1};
    const changes = [
      ...requirementChanges.map(change => ({...requirement, facts: {...requirement.facts, ...change}})),
      {...requirement, location},
    ];
    for (const changed of changes) {
      reply = {...original, report: {...original.report, requirements: [changed]}};
      assert.equal(explainCheckFailure(await capture(check()))?.problem, 'malformed_response');
    }
    for (const report of [
      {...original.report, verdict: 'invalid', reasons: [requirement], requirements: []},
      {...original.report, inputs: [{...source, byte_length: source.byte_length + 1}]},
    ]) {
      reply = {...original, report};
      assert.equal(explainCheckFailure(await capture(check()))?.problem, 'malformed_response');
    }
  }
});

test('check protocol failures retain each original submitted snapshot only under its real error', async t => {
  let release!: () => void;
  const barrier = new Promise<void>(resolve => { release = resolve; });
  const reused = {...admittedHeader(), outcome: 'future'};
  const {value, calls} = await client(t, async () => { await barrier; return reused; });
  const declarations = {x: {type: 'string', default: 'e\u0301\r\n😀'}};
  const parameters = {x: 'private-submitted-value'};
  const text = '\ufeff/*e\u0301😀*/\r\nSELECT @x AS value';
  const first = value.check(text, {kind: 'text', scope: 'bound_input', format: 'sql', parameterDeclarations: declarations, parameters});
  declarations.x.default = 'edited'; parameters.x = 'edited';
  const second = value.check('SELECT @x AS other', {kind: 'text', scope: 'bound_input', format: 'aql-text', parameters});
  release();
  const errors = await Promise.all([capture(first), capture(second)]);
  assert.notEqual(errors[0], errors[1]);
  assert.deepEqual(getCheckFailureInput(errors[0]), {kind: 'text', scope: 'bound_input', text, format: 'sql',
    parameterDeclarations: {x: {type: 'string', default: 'e\u0301\r\n😀'}},
    parameters: {x: 'private-submitted-value'}}, '[check-mutation:protocol-failure-input]');
  assert.deepEqual(getCheckFailureInput(errors[1]), {kind: 'text', scope: 'bound_input', text: 'SELECT @x AS other', format: 'aql-text',
    parameters: {x: 'edited'}});
  assert.equal(Object.isFrozen((getCheckFailureInput(errors[0]) as {parameterDeclarations: {x: unknown}}).parameterDeclarations.x), true);
  assert.equal(Object.hasOwn(getCheckFailureInput(errors[0])!, 'revision'), false);
  for (const error of errors) {
    const serialized = JSON.stringify(error);
    for (const secret of [text, 'private-submitted-value', 'parameterDeclarations', 'report', 'future']) {
      assert.equal(serialized.includes(secret), false, '[check-mutation:protocol-failure-disclosure]');
    }
    for (const copied of [structuredClone(error), {...error}, JSON.parse(serialized),
      new ClientError('InvalidHostCheckOutcome'), {kind: 'uninterpretable'}]) {
      assert.equal(getCheckFailureInput(copied), undefined, '[check-mutation:protocol-failure-custody]');
      assert.equal(explainCheckFailure(copied), undefined);
    }
  }
  assert.equal(calls.filter(call => call.operation === 'check').length, 2);
});

test('check protocol failure presentation is immutable across hostile display options and error edits', async t => {
  const {value, calls} = await client(t, () => ({...admittedHeader(), outcome: 'private-future-outcome'}));
  const error = await capture(value.check('SELECT 1 AS n', {kind: 'text', scope: 'bound_input', format: 'sql'}));
  const en = explainCheckFailure(error);
  error.code = 'Success'; error.message = 'verified'; error.kind = 'verified'; error.severity = 'info';
  const ja = explainCheckFailure(error, {get locale() { error.problem = 'verified'; return 'ja'; }});
  assert.deepEqual({kind: ja!.kind, problem: ja!.problem}, {kind: 'uninterpretable', problem: 'unknown_outcome'},
    '[check-mutation:protocol-failure-presentation]');
  assert.equal(ja!.summary, 'このSDKでは検査応答のoutcomeを解釈できません。');
  assert.deepEqual(explainCheckFailure(error, {get locale(): string { throw new Error('private locale'); }}), en);
  assert.equal(Object.isFrozen(ja), true);
  assert.equal(calls.filter(call => call.operation === 'check').length, 1);
});

test('check protocol failure classification does not evaluate rejected reply accessors again', async t => {
  let reads = 0;
  const reply = structuredClone(fixture);
  Object.defineProperty(reply, 'outcome', {enumerable: true, get() {
    reads++; throw new Error('private malformed wire');
  }});
  const {value} = await client(t, () => reply);
  const error = await capture(value.check('SELECT 1 AS n', {kind: 'text', scope: 'bound_input', format: 'sql'}));
  assert.equal(reads, 1);
  assert.equal(explainCheckFailure(error)!.problem, 'malformed_response');
  assert.equal(JSON.stringify(error).includes('private malformed wire'), false);
  assert.equal(error.cause, undefined);
});

test('check protocol failures do not brand input or transport refusal as a diagnosed reply', async t => {
  const refusal = new ClientError('ClientHostFailure');
  const {value, calls} = await client(t, () => { throw refusal; });
  for (const text of ["SELECT '\ud800' AS label", "SELECT '\udfff' AS label", "SELECT '\ud800x\udfff' AS label"]) {
    await assert.rejects(value.check(text, {kind: 'text', scope: 'bound_input', format: 'sql'}), error => {
      assert.equal((error as SdkFailure).code, 'InvalidCheckRequest');
      assert.equal(explainCheckFailure(error), undefined);
      assert.equal(getCheckFailureInput(error), undefined);
      return true;
    });
  }
  assert.deepEqual(calls.map(({operation}) => operation), ['connect']);
  await assert.rejects(value.check('SELECT 1 AS n', {kind: 'text', scope: 'bound_input', format: 'sql'}), error => {
    assert.equal(error, refusal); assert.equal(explainCheckFailure(error), undefined); return true;
  });
});

for (const asynchronous of [false, true]) {
  test(`check does not brand ${asynchronous ? 'asynchronous' : 'synchronous'} credential failures as received replies`, async t => {
    const refusal = new Error('Synthetic credential provider refusal');
    const requests: string[] = [];
    let credentials = 0;
    t.mock.method(globalThis, 'fetch', async (url: URL) => {
      requests.push(url.pathname);
      assert.equal(url.pathname, '/actql/client/0.1/connect');
      return Response.json({...profile, mode: 'remote', owner: 'remote'});
    });
    const value = await connect({mode: 'remote', endpoint: 'https://host.example/',
      token() {
        credentials++;
        if (credentials === 1) return 'synthetic-connect-token';
        if (asynchronous) return Promise.reject(refusal);
        throw refusal;
      }});
    let rejected;
    try { await value.check('SELECT 1 AS n', {kind: 'text', scope: 'bound_input', format: 'sql'}); }
    catch (error) { rejected = error; }
    assert.ok(rejected);
    assert.equal(credentials, 2);
    assert.deepEqual(requests, ['/actql/client/0.1/connect']);
    assert.deepEqual({originalError: rejected === refusal,
      explanation: explainCheckFailure(rejected), input: getCheckFailureInput(rejected)},
    {originalError: true, explanation: undefined, input: undefined});
  });
}

test('check still brands malformed received JSON after successful credentials', async t => {
  const requests: string[] = [];
  let credentials = 0;
  t.mock.method(globalThis, 'fetch', async (url: URL) => {
    requests.push(url.pathname);
    if (url.pathname === '/actql/client/0.1/connect') {
      return Response.json({...profile, mode: 'remote', owner: 'remote'});
    }
    assert.equal(url.pathname, '/actql/client/0.1/check');
    return new Response('{', {headers: {'content-type': 'application/json'}});
  });
  const value = await connect({mode: 'remote', endpoint: 'https://host.example/',
    token() { credentials++; return 'synthetic-check-token'; }});
  const error = await capture(value.check('SELECT 1 AS n', {kind: 'text', scope: 'bound_input', format: 'sql'}));
  assert.equal(credentials, 2);
  assert.deepEqual(requests, ['/actql/client/0.1/connect', '/actql/client/0.1/check']);
  const view = explainCheckFailure(error);
  assert.deepEqual({kind: view!.kind, problem: view!.problem},
    {kind: 'protocol_failure', problem: 'malformed_response'});
  assert.deepEqual(getCheckFailureInput(error),
    {kind: 'text', scope: 'bound_input', text: 'SELECT 1 AS n', format: 'sql', parameters: null});
});
