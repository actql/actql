import test from 'node:test';
import assert from 'node:assert/strict';
import { createCapturedPublicationControls } from '../host-common/runtime-captured-publication-control.mjs';
import { createPublicationValidationControls } from '../host-common/runtime-publication-validation-control.mjs';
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
        strategyPublicationWorkQuantum: () => 4096,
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
            assert.equal(value, original); assert.equal(quantum, 4096); calls.push('advance'); return ok(true);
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
    function advance(preparation: unknown, quantum: number) {
        assert.equal(preparation, next);
        assert.equal(quantum, 4096);
        return 1;
    }
    function finish(preparation: unknown) {
        assert.equal(preparation, next);
        return true;
    }
    function cancel(preparation: unknown) {
        assert.equal(preparation, next);
    }
    const bindings = {
        strategyPublicationWorkQuantum: () => 4096,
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
        strategyBeginEffectFreeCommitCheckRetained(original: unknown,
            prepare: Parameters<ValidationBindings['strategyBeginEffectFreeCommitCheckRetained']>[1]) {
            assert.equal(original, h.original);
            events.push(['commit']);
            return prepare(inspectExtent, build);
        },
        strategyEffectFreeChainCheckAdvance: advance,
        strategyEffectFreeChainCheckFinish: finish,
        strategyEffectFreeChainCheckCancel: cancel,
        strategyEffectFreeCommitCheckAdvance: advance,
        strategyEffectFreeCommitCheckFinish: finish,
        strategyEffectFreeCommitCheckCancel: cancel,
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
    const {validation, captured, events, calls} = await liveValidation();
    const limits = {...metadataLimits};
    assert.equal(await validation.effectFreeCommitValid(
        {}, {}, [], [], [], [], [], [], {}, {}, captured, {}, {}, {}, limits), true);
    assert.deepEqual(events, [['commit'], ['workspace', 300007]]);
    assert.deepEqual(calls, ['limits']);
    assert.deepEqual(limits, metadataLimits);
});
