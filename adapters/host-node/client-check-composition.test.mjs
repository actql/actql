// Adapter-only checks: the common checker is a recording seam, not a second
// checker. Public Local/HTTP verdict expectations live in client-check.test.
import assert from 'node:assert/strict';
import test from 'node:test';
import {checkReasonSchemaCid, checkOutcomeSchemaCid} from '../../packages/client-wire/index.mjs';
import {installNodeClientCheck} from './client-check.mjs';
import {clientProgramCheckReportInputBinding} from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {sourceAliasPublication} from './source-alias-publication.mjs';

const environment = Object.freeze({});
const environmentCid = `sha256:${'1'.repeat(64)}`;
const aliases = ['A', 'B'].map(name => Object.freeze({name,
  sourceRef: `connector://fixture/${name}/r#v`,
  sourceViewContractCid: `sha256:${'2'.repeat(64)}`,
  schemaContractCid: `sha256:${'3'.repeat(64)}`}));
const request = (principalId = 'owner', text = 'SELECT 1 AS n') => ({
  principalId, kind: 'text', scope: 'bound_input', input: {text, format: 'sql'}, parameters: null});

function fixture(states = [], publication = aliases) {
  const calls = [], checked = [];
  const prepared = Object.freeze({});
  const moon = {
    clientProgramCheckReportInputBinding,
    clientProgramPreparePublicSourceEnvironment: () => prepared,
    clientProgramCheckResourceAliases: (owner, original, sources, authorized, candidates) => {
      assert.equal(owner, environment);
      assert.equal(original, prepared);
      assert.deepEqual(sources, []);
      const dispatched = states.filter(state => !state.noReadTuple && state.action === 'dispatch')
        .map(state => (publication[state.index] ?? aliases[state.index]).sourceRef);
      assert.deepEqual(authorized.map(access => access.sourceRef), dispatched);
      return candidates.flatMap((candidate, index) => dispatched.includes(candidate.sourceRef) ? [index] : []);
    },
    clientProgramCheckSourceNamespace: () => { throw Error('UnexpectedNamespaceObservation'); },
    clientProgramCheckSourceSelectorNamespace: () => { throw Error('UnexpectedSelectorObservation'); },
    clientProgramCheckingEnvironmentCid: value => {
      assert.equal(value, environment); return environmentCid;
    },
    clientProgramCheckCompilerIdentity: () => '{"compiler":"fixture"}',
    clientProgramCheckContextIdentity: value => {
      assert.equal(value, environment);
      return '{"host_policy_profile":{},"model_task_contract_cids":[],"profiles":{}}';
    },
    clientProgramCheckUnavailable: correlation_ref => JSON.stringify({
      version: 'actql-check-outcome/0.1', reason_schema_cid: checkReasonSchemaCid, outcome_schema_cid: checkOutcomeSchemaCid, outcome: 'unavailable',
      problem: {code: 'check_unavailable'}, correlation_ref}),
    clientProgramCheckSource: (...args) => {
      checked.push(args);
      return JSON.stringify({version: 'actql-check-outcome/0.1', reason_schema_cid: checkReasonSchemaCid, outcome_schema_cid: checkOutcomeSchemaCid,
        outcome: 'completed', report: {context_ref: args[6], inputs: [{document_id: 'source', revision: args[7], kind: 'text', byte_length: Buffer.byteLength(args[0])},
          ...(args[4] === undefined ? [] : [{document_id: 'parameter_declarations', revision: args[8], kind: 'structured', byte_length: Buffer.byteLength(args[4])}]),
          ...(args[5] === undefined ? [] : [{document_id: 'parameters', revision: args[9], kind: 'structured', byte_length: Buffer.byteLength(args[5])}])],
          requirements: [], scope: {kind: args[11]}, verdict: 'verified', reasons: [],
          runnable: {verdict: 'yes', reasons: []},
          coverage: {limits: [], unresolved: []}}});
    },
    clientProgramCheckProgram: () => assert.fail('Text fixture must not check a structured Program'),
  };
  const sourceAccesses = states.map(state => ({
    sourceRef: (publication[state.index] ?? aliases[state.index]).sourceRef,
    connection: `connection-${state.index}`, resource: state.noReadTuple ? undefined : `resource-${state.index}`,
    authorization: {authorize: async (boundary, tuple, options) => {
      calls.push(state.index);
      assert.equal(boundary, 'acquisition');
      assert.deepEqual(tuple, {connection: `connection-${state.index}`,
        resource: state.noReadTuple ? undefined : `resource-${state.index}`, operation: 'read'});
      assert.equal(options.subjectCid, environmentCid);
      if (state.action === 'throw') throw new Error('private owner failure');
      return {action: state.action};
    }},
  }));
  const check = installNodeClientCheck({moon, environment, sourceAccesses,
    publication: sourceAliasPublication(moon, environment, publication),
    contextKey: new Uint8Array(32).fill(7)});
  return {check, moon, calls, checked, visible: () =>
    JSON.parse(checked.at(-1)[3]).aliases};
}

test('composition: scope is selected before Source authorization and bound into context', async () => {
  const f = fixture([{index: 0, action: 'dispatch'}]);
  const template = {...request(), scope: 'template_only'};
  delete template.parameters;
  for (const parameters of [undefined, null, {}, {x: 1}]) {
    await assert.rejects(f.check({...template, parameters}), {code: 'InvalidCheckRequest'});
  }
  const omitted = request(); delete omitted.scope;
  await assert.rejects(f.check(omitted), {code: 'InvalidCheckRequest'});
  assert.equal(f.calls.length, 0);
  assert.equal(f.checked.length, 0);
  const unbound = await f.check(template);
  const bound = await f.check(request());
  assert.equal(unbound.report.scope.kind, 'template_only');
  assert.equal(bound.report.scope.kind, 'bound_input');
  assert.notEqual(unbound.report.context_ref, bound.report.context_ref);
  assert.equal(unbound.report.inputs[0].revision, bound.report.inputs[0].revision);
  assert.equal(f.checked[0][11], 'template_only');
  assert.equal(f.checked[1][11], 'bound_input');
});

test('composition: rejected producer replies retain the original attempt reference', async () => {
  for (const corrupt of [
    reply => { delete reply.outcome_schema_cid; },
    reply => { reply.outcome_schema_cid = `sha256:${'0'.repeat(64)}`; },
    reply => { reply.report.context_ref = 'private producer context'; reply.private = 'private producer data'; },
  ]) {
    const f = fixture();
    const produce = f.moon.clientProgramCheckSource;
    f.moon.clientProgramCheckSource = (...args) => {
      const reply = JSON.parse(produce(...args));
      corrupt(reply);
      return JSON.stringify(reply);
    };
    const first = await f.check(request());
    const reference = f.checked[0][10];
    assert.match(reference, /^corr:[0-9a-f]{32}$/u);
    assert.deepEqual(first, {version: 'actql-check-outcome/0.1',
      outcome: 'failed', correlation_ref: reference,
      problem: {code: 'check_internal'}, reason_schema_cid: checkReasonSchemaCid,
      outcome_schema_cid: checkOutcomeSchemaCid});
    assert.equal(Object.isFrozen(first), true);
    assert.equal(Object.isFrozen(first.problem), true);
    const second = await f.check(request());
    assert.equal(second.correlation_ref, f.checked[1][10]);
    assert.notEqual(second.correlation_ref, reference);
  }
});

test('composition: zero, one and two owners check source-free input once', async () => {
  for (const states of [[], [{index: 0, action: 'dispatch'}],
    [{index: 0, action: 'dispatch'}, {index: 1, action: 'dispatch'}]]) {
    const f = fixture(states);
    assert.equal((await f.check(request())).outcome, 'completed');
    assert.deepEqual(f.calls, states.map(state => state.index));
    assert.equal(f.checked.length, 1);
    assert.deepEqual(f.visible(), states.map(state => aliases[state.index]));
  }
});

test('composition: each source uses its own decision in either order', async () => {
  for (const action of ['deny', 'held', 'failed', undefined, 'throw']) {
    for (const reverse of [false, true]) {
      const states = [{index: 0, action: 'dispatch'}, {index: 1, action}];
      if (reverse) states.reverse();
      const f = fixture(states);
      const outcome = await f.check(request('owner', 'SELECT id FROM A'));
      assert.equal(outcome.outcome, 'completed');
      assert.deepEqual(f.visible(), [aliases[0]]);
      assert.deepEqual(f.calls, states.map(state => state.index));
      const absent = fixture(states, [aliases[0]]);
      assert.deepEqual(outcome, await absent.check(request('owner', 'SELECT id FROM A')));
    }
  }
});

test('composition: every declared view uses its own read decision', async () => {
  const third = {...aliases[0], name: 'C',
    sourceRef: 'connector://fixture/C/r#v'};
  const publication = [...aliases, third];
  const f = fixture([{index: 0, action: 'dispatch'},
    {index: 1, action: 'deny'}, {index: 2, action: 'dispatch'}], publication);
  assert.equal((await f.check(request())).outcome, 'completed');
  assert.deepEqual(f.calls, [0, 1, 2]);
  assert.deepEqual(f.visible(), [aliases[0], third]);
});

test('composition: unusable read owners hide only their own names', async () => {
  for (const states of [[{index: 0, action: 'throw'}],
    [{index: 0, action: 'throw'}, {index: 1, action: 'throw'}]]) {
    for (const publication of [[], aliases]) {
      const f = fixture(states, publication);
      assert.deepEqual(await f.check(request()), await fixture([], []).check(request()));
      assert.equal(f.checked.length, 1);
      assert.deepEqual(f.visible(), []);
      assert.deepEqual(f.calls, states.map(state => state.index));
    }
  }
  for (const states of [[{index: 0, action: 'deny'}, {index: 1, action: 'throw'}],
    [{index: 1, action: 'throw'}, {index: 0, action: 'held'}]]) {
    const f = fixture(states);
    assert.equal((await f.check(request())).outcome, 'completed');
    assert.deepEqual(f.visible(), []);
  }
});

test('composition: context follows current visibility, caller and exact input', async () => {
  const states = [{index: 1, action: 'deny'}, {index: 0, action: 'dispatch'}];
  const f = fixture(states);
  const initial = await f.check(request());
  assert.deepEqual(await f.check(request()), initial);
  const same = fixture([...states].reverse());
  assert.deepEqual(await same.check(request()), initial);
  states[1].action = 'deny';
  const hidden = await f.check(request());
  assert.notEqual(hidden.report.context_ref, initial.report.context_ref);
  states[0].action = 'dispatch';
  const otherSource = await f.check(request());
  assert.notEqual(otherSource.report.context_ref, initial.report.context_ref);
  assert.notEqual((await f.check(request('other'))).report.context_ref,
    otherSource.report.context_ref);
  assert.notEqual((await f.check(request('owner', 'SELECT 2 AS n'))).report.context_ref,
    otherSource.report.context_ref);
  assert.deepEqual(f.visible(), [aliases[1]]);
});

test('composition: abort propagates without consulting later owners or checking', async () => {
  const f = fixture([{index: 0, action: 'dispatch'}]);
  const controller = new AbortController(); controller.abort();
  await assert.rejects(f.check({...request(), signal: controller.signal}),
    {name: 'AbortError'});
  assert.deepEqual(f.calls, []);
  assert.deepEqual(f.checked, []);
});


test('composition: missing read tuples and failed read owners preserve checking', async () => {
  const absentTuple = {index: 0, action: 'throw', noReadTuple: true};
  const none = fixture([absentTuple]);
  assert.equal((await none.check(request())).outcome, 'completed');
  assert.deepEqual(none.calls, []);
  assert.deepEqual(none.visible(), []);
  const failedOwner = fixture([absentTuple, {index: 1, action: 'throw'}]);
  assert.deepEqual(await failedOwner.check(request()), await none.check(request()));
  assert.deepEqual(failedOwner.calls, [1]);
  assert.deepEqual(failedOwner.visible(), []);
});

// Fixed HMAC vectors derived independently with Python's JSON serialization
// and hmac/sha256, the fixture's 32 bytes of 0x07, and literal context fields.
// No product canonicalizer or returned context is used to build expectations.
// The preimages include both registered reason and outcome schema CIDs.
// These vectors use the current registered schema pins and independently fixed
// preimages in scripts/fixtures/check-domain-carrier-identities.json.
test('composition: exact Unicode source and received-input fallback have fixed references',
  async () => {
    const texts = ["SELECT 'caf\u00e9' AS label", "SELECT 'cafe\u0301' AS label"];
    const vectors = [{parameterDeclarations: undefined, refs: [
      'ctx:95cb359c2818b0c86b57d53288bbf5677bac7e1d7a5171ea0af2a84747932bd5',
      'ctx:56c586f57e8c6d01d210398248f7d88627abd9ce43a62635c36c9af5fd003179',
    ]}, {parameterDeclarations: {'\u00e9': {type: 'string'}, 'e\u0301': {type: 'string'}},
      refs: [
        'ctx:9f4ff806ddeb6d5ff8faa178634b0fb201b3a2c9964495b310c920490c7c1cf9',
        'ctx:7b387a40f50186e88b1d1e5fbc238da663832f9e2a5ac20836cb5ad9289061e4',
      ]}];
    const f = fixture([], []);
    for (const {parameterDeclarations, refs} of vectors) {
      for (const [index, text] of texts.entries()) {
        const input = {text, format: 'sql',
          ...(parameterDeclarations === undefined ? {} : {parameterDeclarations})};
        const call = {principalId: 'owner', kind: 'text', scope: 'bound_input', input, parameters: null};
        const outcome = await f.check(call);
        assert.equal(outcome.report.context_ref, refs[index], '[check-mutation:context-schema-vector]');
        assert.deepEqual(await f.check(call), outcome);
        assert.equal(f.checked.at(-1)[0], text, 'checker receives the authored spelling');
      }
    }
  });

// This records the bridge binding only; real Program verdicts are public tests.
test('composition: Program contexts bind original Unicode keys and supplied null', async () => {
  const f = fixture();
  f.moon.clientProgramCheckProgram = (body, _environment, _visible, parameters,
    context_ref, revision, suppliedRevision) => JSON.stringify({
    version: 'actql-check-outcome/0.1', reason_schema_cid: checkReasonSchemaCid,
    outcome_schema_cid: checkOutcomeSchemaCid, outcome: 'completed', report: {
      context_ref, scope: {kind: 'bound_input'}, verdict: 'verified', reasons: [], requirements: [],
      runnable: {verdict: 'yes', reasons: []},
      inputs: [{document_id: 'program', kind: 'structured', revision, byte_length: Buffer.byteLength(body)},
        ...(parameters === undefined ? [] : [{document_id: 'parameters', kind: 'structured',
          revision: suppliedRevision, byte_length: Buffer.byteLength(parameters)}])],
      coverage: {limits: [], unresolved: []}}});
  const request = (input, parameters = null) => ({kind: 'program', scope: 'bound_input', principalId: 'owner', input, parameters});
  const composed = await f.check(request({'é': null}));
  const original = await f.check(request({'e\u0301': null}));
  assert.notEqual(original.report.context_ref, composed.report.context_ref);
  assert.notEqual(original.report.inputs[0].revision, composed.report.inputs[0].revision);
  const first = await f.check(request({}, {'é': null}));
  const second = await f.check(request({}, {'e\u0301': null}));
  assert.notEqual(first.report.context_ref, second.report.context_ref);
  assert.notEqual(first.report.inputs[1].revision, second.report.inputs[1].revision);
  assert.notEqual((await f.check(request({}))).report.context_ref,
    (await f.check(request({}, {x: null}))).report.context_ref);
  assert.deepEqual(await f.check(request({'e\u0301': null})), original);
});
