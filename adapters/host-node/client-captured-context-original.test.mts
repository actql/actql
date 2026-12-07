import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { parse, type AnyNode, type FunctionExpression, type Identifier } from 'acorn';
import { createCapturedPublicationControls } from '../host-common/runtime-captured-publication-control.mjs';
import { createPublicationValidationControls } from '../host-common/runtime-publication-validation-control.mjs';
type Method = Omit<FunctionExpression, 'params'> & {
    params: Identifier[];
};
type FixtureResult = Readonly<{
    $tag: number;
    _0: unknown;
}>;
type CaptureBindings = Parameters<typeof createCapturedPublicationControls>[0];
const originalLimits = {maxWireBytes: 2000003, maxNodes: 300007, maxDepth: 73};
const metadataLimits = {maxWireBytes: 11, maxNodes: 13, maxDepth: 17};
const ok = (value: unknown) => ({$tag: 1, _0: value});
const identity = <Value,>(value: Value) => value;

function liveCapture(vector: readonly number[] = Object.values(originalLimits), onBegin?: () => void) {
    const original = {}, contract = {}, calls: string[] = [];
    const preview = {}, ownedPreview = {};
    const captured = Object.freeze({name: 'captured_run', identity: 'original-cid',
        identityField: 'captured_run_cid', wire: 'original-wire'});
    const retained = new WeakMap<object, unknown>();
    const moon = {
        strategyPublicationEvidenceWorkspace: identity,
        strategyBeginEffectfulCapturedRun(...args: Parameters<CaptureBindings['strategyBeginEffectfulCapturedRun']>) {
            assert(args.includes(ownedPreview)); return ok(original);
        },
        strategyBeginOriginalEffectFreeCapturedRun(
            prepare: Parameters<CaptureBindings['strategyBeginOriginalEffectFreeCapturedRun']>[0],
        ) {
            const build = (count: number, at: (index: number) => unknown) =>
                Array.from({length: count}, (_, index) => at(index));
            return prepare(() => {onBegin?.(); return original;}, build, build, build, build, build);
        },
        strategyCapturedRunPreparationLimits(value: unknown): unknown {
            assert.equal(value, original); calls.push('limits'); return ok(vector);
        },
        strategyCapturedRunAdvance(value: unknown, quantum: number): FixtureResult {
            assert.equal(value, original); assert.equal(quantum, 256); calls.push('advance'); return ok(true);
        },
        strategyCapturedRunFinishRetained(value: unknown) {
            assert.equal(value, original); calls.push('finishRetained'); return ok(contract);
        },
        strategyCapturedRunFinish(value: unknown) {
            assert.equal(value, original); calls.push('finish'); return ok(contract);
        },
        strategyCapturedRunCancel(value: unknown) {
            assert.equal(value, original); calls.push('cancel');
        },
    };
    const controls = createCapturedPublicationControls(moon as unknown as CaptureBindings, {
        capturedComputationPreparations: retained, computationPreviewTokens: new WeakMap([[preview, ownedPreview]]),
        token: identity, evidenceToken: identity, snapshotToken: identity, sourceAdvanceToken: identity,
        contentCaptures: () => [],
        buildContentCaptures: build => build(0, () => assert.fail('No Content generations')),
        effectSourceToken: identity, localEffectSourceToken: identity, captureContractLimits: identity,
        inspect(value, limits) {
            assert.equal(value, contract); assert.deepEqual(limits, originalLimits);
            assert(Object.isFrozen(limits)); calls.push('inspect'); return captured;
        },
        inspectSnapshot: () => assert.fail('No snapshot construction'),
        inspectPreparedEffectCapturedRun: () => assert.fail('No dependent Effect'),
    });
    const chain = {runDefinition: {}, invocation: {}, definitions: [], artifacts: [], manifest: {}, receipt: {}};
    const evidence = {snapshots: [], authoringContext: {}, pendingSourceStateAdvances: [], modelEvidence: []};
    const issue = (signal?: AbortSignal) =>
        controls.effectFreeCaptureControls.issueEffectFreeCapturedRun(chain, evidence, metadataLimits, signal);
    const issueEffectful = () => controls.effectfulCaptureControls.issueEffectfulCapturedRun(
        chain, {...evidence, effectSources: [], localEffectSources: []}, preview, [], metadataLimits,
    );
    return {issue, issueEffectful, original, captured, calls, retained, moon,
        capturedPreparationLimits: controls.capturedPreparationLimits};
}

test('captured finish consumes required original preparation envelope, retaining the same nominal owner', async () => {
    const h = liveCapture();
    assert.equal(await h.issue(), h.captured);
    assert.deepEqual(h.calls, ['limits', 'advance', 'finishRetained', 'inspect']);
    assert.equal(h.retained.get(h.captured), h.original);
});
test('non-retained captured finish uses the same required projection without a second executor', async () => {
    const h = liveCapture();
    assert.equal(await h.issueEffectful(), h.captured);
    assert.deepEqual(h.calls, ['limits', 'advance', 'finish', 'inspect']);
    assert.equal(h.retained.has(h.captured), false);
});
test('missing, malformed and unrepresentable original envelope cancels exactly the existing preparation', async () => {
    for (const vector of [undefined, [], [1, 2], [1, 2, 3, 4], [1, -1, 2], [1, 2, 2147483648], [1, 2, NaN]]) {
        const h = liveCapture(vector);
        if (vector === undefined)
            h.moon.strategyCapturedRunPreparationLimits = () => undefined;
        await assert.rejects(h.issue(), TypeError);
        assert.equal(h.calls.filter(x => x === 'cancel').length, 1);
        assert.equal(h.calls.includes('advance'), false);
    }
});
test('captured advance failure and abort preserve cancellation and do not retain a false completed original', async () => {
    const h = liveCapture(), failure = new Error('original failure');
    h.moon.strategyCapturedRunAdvance = () => ({ $tag: 0, _0: failure });
    await assert.rejects(h.issue(), {code: 'MoonBitHostFailure', cause: failure});
    assert.equal(h.calls.at(-1), 'cancel');
    assert.equal(h.retained.has(h.captured), false);
    const controller = new AbortController(), reason = new Error('original cancellation');
    const aborted = liveCapture(undefined, () => controller.abort(reason));
    await assert.rejects(aborted.issue(controller.signal), error => error === reason);
    assert.equal(aborted.calls.at(-1), 'cancel');
    assert.equal(aborted.calls.includes('advance'), false);
});
test('captured projection requires the actual boxed Option array ABI and rejects unboxed lookalikes', async () => {
    for (const value of [{ $tag: 0 }, [2000003, 300007, 73], { _0: [2000003, 300007, 73] }]) {
        const h = liveCapture();
        h.moon.strategyCapturedRunPreparationLimits = () => value;
        await assert.rejects(h.issue(), TypeError);
        assert.equal(h.calls.includes('advance'), false);
        assert.equal(h.calls.at(-1), 'cancel');
    }
});
test('ordinary captured issuance requires the Node original-owned entry, never the explicit low-level budget entry', async () => {
    let starts = 0;
    const h = liveCapture(undefined, () => {starts++;});
    assert.equal(await h.issue(), h.captured);
    assert.equal(starts, 1);
    assert.equal(h.retained.get(h.captured), h.original);
});
type ValidationBindings = Parameters<typeof createPublicationValidationControls>[0];

async function liveValidation() {
    const h = liveCapture();
    const captured = await h.issue();
    h.calls.length = 0;
    const next = {}, events: unknown[][] = [];
    const build = (count: number, at: (index: number) => unknown) =>
        Array.from({length: count}, (_, index) => at(index));
    const inspectExtent = (...args: unknown[]) => {
        assert.deepEqual(args.slice(-4), [2000003, 300007, 73, 300008]);
        return next;
    };
    const bindings = {
        strategyPublicationEvidenceWorkspace(nodes: number) {
            events.push(['workspace', nodes]);
            return nodes + 1;
        },
        strategyBeginEffectFreeChainCheckRetained(original: unknown,
            prepare: Parameters<ValidationBindings['strategyBeginEffectFreeChainCheckRetained']>[1]) {
            assert.equal(original, h.original);
            events.push(['chain']);
            return prepare(inspectExtent, build);
        },
        strategyEffectFreeChainCheckAdvance(preparation: unknown, quantum: number) {
            assert.equal(preparation, next);
            assert.equal(quantum, 256);
            return 1;
        },
        strategyEffectFreeChainCheckFinish(preparation: unknown) {
            assert.equal(preparation, next);
            return true;
        },
        strategyEffectFreeChainCheckCancel(preparation: unknown) {
            assert.equal(preparation, next);
        },
    };
    const validation = createPublicationValidationControls(bindings as unknown as ValidationBindings, {
        capturedComputationPreparations: h.retained, capturedPreparationLimits: h.capturedPreparationLimits,
        recoveredEffectCaptures: new WeakMap(), computationPreviewTokens: new WeakMap(),
        token: identity, issuanceLimits: identity,
    });
    return {validation, captured, events, calls: h.calls};
}

test('retained chain verification uses the completed original extent', async () => {
    const {validation, captured, events, calls} = await liveValidation();
    const limits = {...metadataLimits};
    assert.equal(await validation.effectFreeChainValid({}, {}, [], [], {}, {}, captured, limits), true);
    assert.deepEqual(events, [['chain'], ['workspace', 300007]]);
    assert.deepEqual(calls, ['limits']);
    assert.deepEqual(limits, metadataLimits);
});

test('retained commit verification uses the completed original extent', async () => {
    const name = 'runtime-publication-validation-control.mjs';
    const validationSource = readFileSync(process.env.CAPTURE_RELAY_SOURCE_ROOT ? `${process.env.CAPTURE_RELAY_SOURCE_ROOT}/adapters/host-common/${name}` : new URL('../host-common/' + name, import.meta.url), 'utf8');
    const validationAst = parse(validationSource, { ecmaVersion: 'latest', sourceType: 'module' });
    for (const methodName of ['effectFreeCommitValid']) {
        let method!: Method;
        function find(n: AnyNode) { if (!n || typeof n !== 'object')
            return; if (n.type === 'Property' && (n.key as Identifier)?.name === methodName)
            method = n.value as Method; for (const x of Object.values(n)) {
            if (Array.isArray(x))
                x.forEach(find);
            else if (x && typeof x === 'object')
                find(x);
        } }
        find(validationAst);
        assert(method);
        const captured = {}, original = {}, next = {}, metadata = { maxWireBytes: 11, maxNodes: 13, maxDepth: 17 }, derived = { maxWireBytes: 2000003, maxNodes: 300007, maxDepth: 73 }, seen: unknown[][] = [];
        const originals = new WeakMap([[captured, original]]);
        const verifyOriginalExtent = (owner: unknown, ...args: unknown[]) => {
            assert.equal(owner, original);
            assert.deepEqual(args.slice(-4), [2000003, 300007, 73, 300008]);
            return next;
        };
        const verifyRetainedExtent = (owner: unknown, prepare: (
            start: (...args: unknown[]) => unknown,
            build: (count: number, at: (index: number) => unknown) => unknown,
        ) => unknown) => prepare((...args) => verifyOriginalExtent(owner, ...args),
            (count, at) => Array.from({length: count}, (_, index) => at(index)));
        const moon = {
            strategyPublicationEvidenceWorkspace(n: number) { seen.push(['workspace', n]); return n + 1; },
            strategyBeginEffectFreeChainCheckRetained: verifyRetainedExtent,
            strategyBeginEffectFreeCommitCheckRetained: verifyRetainedExtent,
        };
        const fn = new Function('issuanceLimits', 'capturedComputationPreparations', 'capturedPreparationLimits', 'token', 'moon', 'finishPublicationValidation', `return async function(${method.params.map(p => p.name).join(',')})${validationSource.slice(method.body.start, method.body.end)}`)(() => { }, originals, (owner: unknown) => { assert.equal(owner, original); seen.push(['original']); return derived; }, (x: unknown) => x, moon, async (p: unknown) => { assert.equal(p, next); return true; });
        const args = [{}, {}, [], [], [], [], [], [], {}, {}, captured, {}, {}, {}, metadata];
        assert.equal(await fn(...args), true);
        assert.deepEqual(seen, [['original'], ['workspace', 300007]]);
        assert.deepEqual(metadata, { maxWireBytes: 11, maxNodes: 13, maxDepth: 17 });
    }
});
