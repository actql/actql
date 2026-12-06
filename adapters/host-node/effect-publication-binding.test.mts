import test from 'node:test';
import assert from 'node:assert/strict';
import {createEffectPreparationControls} from '../host-common/runtime-effect-preparation-control.mjs';

const limits = {maxWireBytes: 16384, maxNodes: 1024, maxDepth: 20};
const bounds = Object.values(limits);
type Moon = Parameters<typeof createEffectPreparationControls>[0];
type Ports = Parameters<typeof createEffectPreparationControls>[1];
type TokenMaps = Partial<Pick<Ports,
    'inferInvocationTokens' | 'compiledRunTokens' | 'serializationGenerationTokens'>>;

function unwrap(value: unknown) {
    assert.ok(value !== null && typeof value === 'object' && 'raw' in value);
    return value.raw;
}

function controls(moon: Partial<Moon>, maps: TokenMaps = {}) {
    return createEffectPreparationControls(moon as Moon, {
        admissionToken: unwrap,
        token: unwrap,
        evidenceToken: unwrap,
        inspectAdmission: raw => ({kind: 'run-publication-admission' as const, raw}),
        inspect: raw => ({raw, name: 'fixture', identity: 'fixture', identityField: 'cid', wire: '{}'}),
        inspectEvidence: raw => ({raw, name: 'fixture', identity: 'fixture', wire: '{}'}),
        issuanceLimits(actual) {
            assert.strictEqual(actual, limits);
            return actual;
        },
        captureContractLimits(actual) {
            assert.strictEqual(actual, limits);
            return actual;
        },
        localEffectDependencyTokens: new WeakMap(),
        inferInvocationTokens: new WeakMap(),
        compiledRunTokens: new WeakMap(),
        serializationGenerationTokens: new WeakMap(),
        inspectAcquiredEffectEvidence: () => assert.fail('Unexpected Source Unit projection'),
        ...maps,
    });
}
const ok = (value: unknown) => ({ $tag: 1, _0: value });
const tuple = (observation: unknown, invocation: unknown) => ({ _0: observation, _1: invocation });
function originals() {
    const values = Array.from({length: 9}, (_, index) => ({index}));
    const [parent, prepared, request, plan, host, compilation, admission, definition, original] = values;
    const inputs = [parent, prepared, request, plan, host, compilation] as const;
    return {parent, prepared, request, plan, host, admission, definition, original,
        args: [...inputs, {raw: admission}, definition] as const,
        coreArgs: [...inputs, admission, definition] as const};
}
test('original Allow and early Values tuple are inspected without a second admission or issuer', () => {
    const allowed = {}, definition = {}, admission = {}, receipt = {}, observation = {}, invocation = {};
    let admits = 0, issues = 0;
    const preparation = controls({
        clientProgramAllowedEffectRunAdmission(value) { assert.equal(value, allowed); admits++; return admission; },
        clientProgramIssueEffectSourceFreeInvocationOriginal(...args) {
            assert.deepEqual(args, ['compiled', 'policy', ...bounds]);
            issues++;
            return ok(receipt);
        },
        clientProgramEffectSourceFreeInvocationOriginalInvocation(value) { assert.equal(value, receipt); return invocation; },
        clientProgramEffectSourceFreeInvocationOriginalObservation(value) { assert.equal(value, receipt); return observation; },
    });
    const admitted = preparation.originalCheckedClientEffectPublication(allowed, definition, limits);
    assert.equal(unwrap(admitted.admission), admission);
    assert.equal(unwrap(admitted.runDefinition), definition);
    const issued = preparation.issueCheckedClientEffectSourceFreeInvocationOriginal('compiled', 'policy', limits);
    assert.equal(issued.original, receipt);
    assert.equal(issued.owner, invocation);
    assert.equal(unwrap(issued.observation), observation);
    assert.equal(unwrap(issued.invocation), invocation);
    assert.equal(admits, 1);
    assert.equal(issues, 1);
});
test('late Values binding consumes its exact early receipt once at the closed port', () => {
    const o = originals(), runDefinition = { raw: o.definition };
    let calls = 0;
    const {bindCheckedInstalledEffectSourceFreeInvocation: bind} = controls({
        clientProgramBindInstalledEffectSourceFreeInvocation(...args) {
            assert.deepEqual(args, [o.parent, o.prepared, o.request, o.plan, o.host,
                o.admission, o.definition, o.original]);
            calls++;
            return ok(undefined);
        },
    });
    bind(o.parent, o.prepared, o.request, o.plan, o.host, {raw: o.admission}, runDefinition, o.original);
    assert.equal(calls, 1);
});
test('single Source forwards actual managed host and original source only once', () => {
    const o = originals(), captured = {}, observation = {}, invocation = {};
    const source = { sourceEvidenceWire: 'evidence', inputLogicalWire: 'logical', sourceRef: 'source',
        sourceContractCid: 'contract', authorityScopeCid: 'scope', dataPolicyCid: 'policy',
        captureStartedAt: 'start', captureCompletedAt: 'end' };
    let calls = 0;
    const {issueCheckedInstalledEffectCapturedInvocation: issue} = controls({
        clientProgramIssueInstalledEffectCapturedInvocation(...args) {
            assert.deepEqual(args, [...o.coreArgs, captured,
                ...Object.values(source), ...bounds]);
            calls++;
            return ok(tuple(observation, invocation));
        },
    });
    const result = issue(...o.args, captured, source, limits);
    assert.equal(result.owner, invocation);
    assert.equal(unwrap(result.observation), observation);
    assert.equal(calls, 1);
});
test('plural Source forwards physical occurrences separately at one closed issuer', () => {
    const o = originals();
    const captured = [{source: 0}, {source: 1}], identities = [{id: 0}, {id: 1}];
    const requirements = [{requirement: 0}, {requirement: 1}];
    const sources = captured.map((value, index) => ({ sourceEvidenceWire: `e${index}`,
        captured: { capture: { source: () => value }, identity: identities[index],
            requirement: requirements[index], logicalInput: `l${index}` } }));
    const context = { authorityScopeCid: 'scope', dataPolicyCid: 'policy', captureStartedAt: 'start', captureCompletedAt: 'end' };
    let calls = 0;
    const {issueCheckedInstalledEffectMultiCapturedInvocation: issue} = controls({
        strategyRunEvidenceJson(value) {
            assert.ok(typeof value === 'string');
            return value;
        },
        clientProgramIssueInstalledEffectMultiCapturedInvocation(...args) {
            assert.deepEqual(args, [...o.coreArgs, captured,
                identities, requirements, ['e0', 'e1'], ['l0', 'l1'], ...Object.values(context), ...bounds]);
            calls++;
            return ok(tuple({}, {}));
        },
    });
    issue(...o.args, sources, context, limits);
    assert.equal(calls, 1);
});
test('Direct Source preserves actual inputs and typed evidence without wire re-admission', () => {
    const o = originals(), captured = {}, identity = {}, input = {}, evidence = {}, invocation = {}, publication = {};
    let calls = 0;
    const context = { authorityScopeCid: 'scope', dataPolicyCid: 'policy', captureStartedAt: 'start', captureCompletedAt: 'end' };
    const {issueCheckedOriginalEffectDirectSourcesInvocation: issue} = controls({
        clientProgramIssueOriginalEffectDirectSourcesInvocation(...args) {
            assert.deepEqual(args, [...o.coreArgs, [captured], [identity],
                [evidence], [input], ...Object.values(context), ...bounds]);
            calls++;
            return ok(publication);
        },
        clientProgramEffectDirectSourcesPublicationInvocation: value => { assert.equal(value, publication); return invocation; },
        clientProgramEffectDirectSourcesPublicationObservation: () => ({}),
    });
    const result = issue(...o.args, [{ captured: { capture: { source: () => captured }, identity, logicalInput: input } }], [{ raw: evidence, get wire(): never { return assert.fail('typed original never emits a replacement wire'); } }], context, limits);
    assert.equal(result.owner, invocation);
    assert.equal(result.sourcePublication, publication);
    assert.equal(calls, 1);
});
test('Model uses only its opaque original binding and rejects foreign issued DATA before Core', () => {
    const o = originals(), issued = { binding: {} }, compiled = {}, invocation = {}, infer = new WeakMap([[issued, { compiled }]]);
    let calls = 0;
    const {bindCheckedInstalledEffectModelInvocation: bind} = controls({
        clientProgramBindInstalledEffectModelInvocation(...args) {
            assert.deepEqual(args, [...o.coreArgs, compiled, issued.binding]);
            calls++;
            return ok(tuple({}, invocation));
        },
    }, {inferInvocationTokens: infer});
    assert.equal(bind(...o.args, issued).owner, invocation);
    assert.throws(() => bind(...o.args, { binding: issued.binding }), /Foreign Effect Infer Invocation/);
    assert.equal(calls, 1);
});
test('Content forwards original compiled generation and rejects foreign copies before Core', () => {
    const o = originals(), compiled = {}, generation = {}, rawCompiled = {}, rawGeneration = {}, invocation = {};
    const maps = {compiledRunTokens: new WeakMap([[compiled, rawCompiled]]),
        serializationGenerationTokens: new WeakMap([[generation, rawGeneration]])};
    let calls = 0;
    const {issueCheckedInstalledEffectContentInvocation: issue} = controls({
        clientProgramIssueInstalledEffectContentInvocation(...args) {
            assert.deepEqual(args, [...o.coreArgs,
                rawCompiled, rawGeneration, ...bounds]);
            calls++;
            return ok(tuple({}, invocation));
        },
    }, maps);
    assert.equal(issue(...o.args, compiled, generation, limits).owner, invocation);
    assert.throws(() => issue(...o.args, compiled, {}, limits), /Foreign Client Content generation/);
    assert.equal(calls, 1);
});
test('closed binding preserves original Core refusal without fallback or reissue', () => {
    const o = originals(), primary = new Error('original Core refusal');
    let calls = 0;
    const {bindCheckedInstalledEffectSourceFreeInvocation: bind} = controls({
        clientProgramBindInstalledEffectSourceFreeInvocation() { calls++; throw primary; },
    });
    assert.throws(() => bind(o.parent, o.prepared, o.request, o.plan, o.host, { raw: o.admission }, { raw: o.definition }, o.original), value => value === primary);
    assert.equal(calls, 1);
});
