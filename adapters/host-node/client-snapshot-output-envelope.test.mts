import test from 'node:test';
import assert from 'node:assert/strict';
import { createCapturedPublicationControls } from '../host-common/runtime-captured-publication-control.mjs';
type SnapshotPorts = Partial<Readonly<{
    strategyHostOutputSnapshotBegin(...args: unknown[]): unknown;
    strategyHostOutputSnapshotAdvance(value: unknown, quantum: number): unknown;
    strategyHostOutputSnapshotFinish(value: unknown): unknown;
    strategyHostOutputSnapshotCancel(value: unknown): void;
}>>;
type Snapshot = (handle: object, limits: unknown, signal?: AbortSignal) => Promise<unknown>;
const ok = (value: unknown) => ({ $tag: 1, _0: value });
type CaptureBindings = Parameters<typeof createCapturedPublicationControls>[0];
type CapturePorts = Parameters<typeof createCapturedPublicationControls>[1];
const identity = <Value,>(value: Value) => value;

function liveSnapshot(moon: SnapshotPorts): Snapshot {
    const {snapshotControls} = createCapturedPublicationControls({
        ...moon, strategyPublicationWorkQuantum: () => 4096,
    } as CaptureBindings, {
        capturedComputationPreparations: new WeakMap(), computationPreviewTokens: new WeakMap(),
        token: identity, evidenceToken: identity, snapshotToken: identity, sourceAdvanceToken: identity,
        contentCaptures: () => [],
        buildContentCaptures: () => assert.fail('No Content captures'),
        effectSourceToken: identity, localEffectSourceToken: identity, captureContractLimits: identity,
        inspect: () => assert.fail('No computation capture'),
        inspectSnapshot: value => value as ReturnType<CapturePorts['inspectSnapshot']>,
        inspectPreparedEffectCapturedRun: () => assert.fail('No Effect capture'),
    });
    type Limits = Parameters<typeof snapshotControls.admitCompletedResultSnapshot>[1];
    return (handle, limits, signal) => snapshotControls.admitCompletedResultSnapshot(handle, limits as Limits, signal);
}

const policy = () => ({ maxWireBytes: 101, maxWireNodes: 103, maxWireDepth: 107, maxNodes: 109, maxDepth: 113, maxLogicalWireBytes: 2000003, maxLogicalWireNodes: 300007, maxLogicalWireDepth: 73 });
test('snapshot writer uses distinct original logical byte/node/depth fields, not payload or contract bounds', async () => {
    const handle = {}, prep = {}, result = {}, calls: unknown[][] = [];
    const run = liveSnapshot({ strategyHostOutputSnapshotBegin(...args) { calls.push(args); return ok(prep); }, strategyHostOutputSnapshotAdvance(value, q) { assert.equal(value, prep); assert.equal(q, 4096); return ok(true); }, strategyHostOutputSnapshotFinish(value) { assert.equal(value, prep); return ok(result); }, strategyHostOutputSnapshotCancel() { assert.fail('unexpected cancel'); } });
    assert.equal(await run(handle, policy()), result);
    assert.deepEqual(calls, [[handle, 2000003, 300007, 73]]);
});
test('snapshot policy rejects missing, negative and unrepresentable dimensions before Core', async () => {
    const run = liveSnapshot({ strategyHostOutputSnapshotBegin() { assert.fail('invalid policy reached Core'); } });
    for (const bad of [null, {}, { maxLogicalWireBytes: 1, maxLogicalWireNodes: -1, maxLogicalWireDepth: 1 }, { maxLogicalWireBytes: 2147483648, maxLogicalWireNodes: 1, maxLogicalWireDepth: 1 }])
        await assert.rejects(run({}, bad), TypeError);
});
test('snapshot encoding refusal retains the existing exact cancellation path', async () => {
    const prep = {}, issue = new Error('original encoding refusal');
    let cancels = 0;
    const run = liveSnapshot({
        strategyHostOutputSnapshotBegin() { return ok(prep); },
        strategyHostOutputSnapshotAdvance() { return { $tag: 0, _0: issue }; },
        strategyHostOutputSnapshotCancel(value) { assert.equal(value, prep); cancels++; },
    });
    await assert.rejects(run({}, policy()), {code: 'MoonBitHostFailure', cause: issue});
    assert.equal(cancels, 1);
});
test('snapshot abort before begin does not manufacture a preparation or cleanup acknowledgement', async () => {
    let starts = 0;
    const run = liveSnapshot({ strategyHostOutputSnapshotBegin() { starts++; } });
    const controller = new AbortController(), reason = new Error('original cancellation');
    controller.abort(reason);
    await assert.rejects(run({}, policy(), controller.signal), error => error === reason);
    assert.equal(starts, 0);
});
