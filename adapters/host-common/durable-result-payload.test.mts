import assert from 'node:assert/strict';
import test from 'node:test';
import type {DurableResultPayloadError} from './durable-result-payload.mjs';
import {
  storeCompletedOutputPayload,
  storeCompletedResultPublicationPayload,
} from './durable-result-payload.mjs';
import {runtimeCore} from './runtime-core.mjs';

type PayloadControl = Parameters<typeof storeCompletedResultPublicationPayload>[1];
type FailureStatus = Readonly<{pending: boolean; errors: readonly unknown[]}>;
type RetriableFailure = Omit<DurableResultPayloadError, 'cleanupHandle'> & Readonly<{
  cleanupHandle: Readonly<{status(): FailureStatus; retry(): Promise<FailureStatus>}>;
}>;

const runtimePath = '../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js';
const moon = await import(runtimePath) as object;
const limits = Object.freeze({
  maxRows: 10,
  maxValueNodes: 100,
  maxValueTextBytes: 4096,
  maxValueDepth: 10,
  maxValueWork: 8192,
  maxWireBytes: 4096,
  maxWireNodes: 100,
  maxWireDepth: 10,
  maxColumns: 10,
  maxOrderWork: 100,
  maxLogicalWireBytes: 8192,
  maxLogicalWireNodes: 103,
  maxLogicalWireDepth: 12,
  maxSchemaFields: 10,
  maxSchemaBytes: 4096,
  maxSchemaNodes: 100,
  maxSchemaDepth: 10,
  maxBatchBytes: 32,
});
const payloadProgress = runtimeCore(moon).outputExportControl as Pick<PayloadControl, 'payloadFailureAction' | 'cleanupOwnerAction'>;

test('immutable and primitive failures retain every cleanup owner', async () => {
  const primaries = [
    Object.freeze(new Error('frozen')),
    Object.seal(new Error('sealed')),
    null,
    false,
    'failure',
  ];
  for (const primary of primaries) {
    let reservationHeld = true;
    let writerCancels = 0;
    let exportCancels = 0;
    const writerFailure = new Error('writer cancel failed');
    const exportFailure = new Error('export cancel failed');
    const writer = Object.freeze({
      append() { throw new Error('unexpected append'); },
      seal() { throw new Error('unexpected seal'); },
      status: () => Object.freeze({reservationHeld}),
      async cancel() {
        writerCancels++;
        if (writerCancels === 1) throw writerFailure;
        reservationHeld = false;
        return true;
      },
    });
    const store = Object.freeze({
      createObjectWriter() { return writer; },
    });
    const control = Object.freeze({
      payloadFailureAction: payloadProgress.payloadFailureAction,
      cleanupOwnerAction: payloadProgress.cleanupOwnerAction,
      begin() { return {}; },
      next() { throw primary; },
      finish() { throw new Error('unexpected finish'); },
      identity() { throw new Error('unexpected identity'); },
      cancel() {
        exportCancels++;
        if (exportCancels === 1) throw exportFailure;
      },
    });
    let failure: RetriableFailure | undefined;
    try {
      await storeCompletedOutputPayload(store, control, {}, limits);
      assert.fail('payload export must fail');
    } catch (error) {
      failure = error as RetriableFailure;
    }
    assert.equal(failure!.code, 'DurableResultPayloadFailed');
    assert.equal(failure!.primaryFailure, primary);
    assert.equal(failure!.cause, primary);
    assert.equal(failure!.cleanupPending, true);
    assert.deepEqual(failure!.cleanupErrors, [writerFailure, exportFailure]);
    assert.equal(failure!.cleanupHandle.status().pending, true);
    const retried = await failure!.cleanupHandle.retry();
    assert.equal(retried.pending, false);
    assert.equal(failure!.cleanupPending, false);
    assert.equal(reservationHeld, false);
    assert.equal(writerCancels, 2);
    assert.equal(exportCancels, 2);
    await failure!.cleanupHandle.retry();
    assert.equal(writerCancels, 2);
    assert.equal(exportCancels, 2);
  }
});

test('payload retries retain independent initial errors and bounded first/latest retry diagnostics', async () => {
  const primary = Object.freeze(new Error('original payload failure'));
  const writerFailure = Object.freeze(new Error('initial writer cleanup failure'));
  const exportFailure = Object.freeze(new Error('initial export cleanup failure'));
  const retries = [undefined, Object.freeze(new Error('first retry failure')), 'primitive retry failure', null];
  let held = true, allow = false, writerCalls = 0, exportCalls = 0, nextCalls = 0;
  const writer = Object.freeze({
    append() {assert.fail('No payload after original export refusal');},
    seal() {assert.fail('No payload after original export refusal');},
    status: () => Object.freeze({reservationHeld: held}),
    async cancel() {
      writerCalls++;
      if (writerCalls === 1) throw writerFailure;
      if (!allow) throw retries[writerCalls - 2];
      held = false;
    },
  });
  const control = Object.freeze({
    payloadFailureAction: payloadProgress.payloadFailureAction,
    cleanupOwnerAction: payloadProgress.cleanupOwnerAction,
    begin() {return {};},
    next() {nextCalls++; throw primary;},
    finish() {assert.fail('Original export did not finish');},
    identity() {assert.fail('Original export did not finish');},
    cancel() {if (++exportCalls === 1) throw exportFailure;},
  });
  let failure: RetriableFailure | undefined;
  try {await storeCompletedOutputPayload({createObjectWriter: () => writer}, control, {}, limits);}
  catch (error) {failure = error as RetriableFailure;}
  assert.equal(failure!.primaryFailure, primary);
  const original = failure!.cleanupHandle.status();
  assert.deepEqual(original.errors, [writerFailure, exportFailure]);
  const snapshots: FailureStatus[] = [];
  for (let index = 0; index < retries.length; index++) {
    const status = await failure!.cleanupHandle.retry(); snapshots.push(status);
    assert.equal(status.pending, true); assert.equal(held, true);
    const tail = index === 0 ? [retries[0]] : [retries[0], retries[index]];
    assert.deepEqual(status.errors, [writerFailure, exportFailure, ...tail]);
    assert.deepEqual(original.errors, [writerFailure, exportFailure]);
    for (let old = 0; old < snapshots.length; old++) {
      assert.deepEqual(snapshots[old].errors, [writerFailure, exportFailure,
        ...(old === 0 ? [retries[0]] : [retries[0], retries[old]])]);
    }
  }
  allow = true;
  assert.equal((await failure!.cleanupHandle.retry()).pending, false);
  assert.equal(held, false); assert.equal(nextCalls, 1); assert.equal(exportCalls, 2);
  assert.equal(failure!.primaryFailure, primary);
  assert.deepEqual(failure!.cleanupErrors, [writerFailure, exportFailure, retries[0], retries.at(-1)]);
});
