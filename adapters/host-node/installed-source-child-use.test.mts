import assert from 'node:assert/strict';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {createInstalledRowSourceAcquisition} from './installed-row-source-acquisition.mjs';

type AcquisitionPorts = Parameters<typeof createInstalledRowSourceAcquisition>[0];
type ReaderInput = Parameters<NonNullable<AcquisitionPorts['readPages']>>[0];
type OriginalWork = Readonly<{
  managedRun: object;
  requestIdentity: object;
  ledger: object;
  occurrence: Readonly<{stage: number; input: number; task: number; computeTask: number}>;
}>;

async function liveChildFixture(t: TestContext, current?: () => unknown, originalWork?: OriginalWork) {
  const preparedProgram = {}, preparedSource = {checkedSource: {}}, access = {};
  const occurrence = originalWork?.occurrence ?? {stage: 0, input: 0, task: 0};
  const originalRead = originalWork === undefined ? undefined : {};
  const owner = {checkedOwner: preparedProgram, effectful: false, access, occurrence,
    acquisition: {}, wholeInput: false, resource: 'records', originalRead, managedRun: originalWork?.managedRun};
  const grant = Object.freeze({scope: {}, grant: {}});
  const reader = Promise.withResolvers<ReaderInput>(), closeReader = Promise.withResolvers<void>();
  async function readPages(options: ReaderInput) {
    reader.resolve(options);
    await closeReader.promise;
  }
  let preparations = 0, currentReads = 0, grants = 0;
  let returnedRead = false;
  const {open, openCapture} = createInstalledRowSourceAcquisition({
    async prepare(input: Parameters<AcquisitionPorts['prepare']>[0]) {
      assert(originalWork);
      assert.equal(input.preparedProgram, preparedProgram);
      assert.equal(input.managedRun, originalWork.managedRun);
      assert.equal(input.requestIdentity, originalWork.requestIdentity);
      assert.equal(input.occurrence, originalWork.occurrence);
      preparations++;
      return preparedSource;
    },
    preparations: new WeakMap([[preparedSource, owner]]),
    ...(originalRead === undefined ? {} : {
      originalReader: {capacity: {}, prepare: {}, receiver: {}},
      captureCapacity: () => ({}),
      closeSourceRead(read: unknown) {
        assert.equal(read, originalRead);
        assert.equal(returnedRead, false);
        returnedRead = true;
        return {pending: false};
      },
    }),
    sourceAccess: access,
    async currentRead(original: unknown, originalAccess: unknown) {
      assert.equal(original, preparedSource);
      assert.equal(originalAccess, access);
      if (currentReads++ > 0) await current?.();
      return {action: 'dispatch'};
    },
    site: {issueReadGrant({operation}: {operation: string}) {
      assert.equal(operation, 'read');
      assert.equal(++grants, 1, 'reuse the root grant for each child');
      return grant;
    }},
    moon: {
      clientProgramRowSourceColumns: () => ['id'],
      clientProgramRowSourceRequestWire: () => ({$tag: 1, _0: '{}'}),
      clientProgramRowSourceBegin: () => ({$tag: 1, _0: undefined}),
      clientProgramRowSourceIsListing: () => false,
    },
    cid: () => 'sha256:' + '1'.repeat(64),
    resourceTransport: () => ({transferBytes: 0n, executionBytes: 0n}),
    limits: {maxPages: 2, maxPageBytes: 256, maxPageRows: 2, maxCaptureRows: 2},
    startInstalledRowRun(input: Parameters<AcquisitionPorts['startInstalledRowRun']>[0]) {
      assert.equal(input.ledger, originalWork?.ledger);
      assert.equal(input.originalRead, originalRead);
      return {run: {}, readProvider: ({options}: {options: ReaderInput}) => readPages(options),
        complete() {return {};}, closeAfterFailure() {}};
    },
    preparingSourceReads: new Set(),
    operationBindings: new Map([['records', 'read']]),
    text: (value: unknown) => typeof value === 'string' && value.length > 0,
    readPages,
  } as unknown as AcquisitionPorts);
  const opened = originalWork === undefined
    ? open({preparedProgram, preparedSource, occurrence} as Parameters<typeof open>[0])
    : openCapture({preparedProgram, ...originalWork, registry: {}, values: 'values'});
  t.after(async () => {
    closeReader.resolve();
    await opened;
    assert.equal(returnedRead, originalRead !== undefined);
  });
  const {authorizeReadChild, rowRun} = await Promise.race([
    reader.promise, opened.then(() => assert.fail('Original Reader did not open')),
  ]);
  assert(authorizeReadChild);
  assert(rowRun);
  assert.equal(rowRun.originalRead, originalRead);
  return {grant, requestId: rowRun.requestId, calls: () => currentReads - 1,
    preparations: () => preparations,
    async authorize(operation: string, ordinal: number) {
      const answer = await authorizeReadChild(operation, ordinal, undefined, undefined);
      assert(answer && typeof answer === 'object' && 'originalAuthorization' in answer && 'authorization' in answer);
      const authorization = answer.authorization;
      assert(authorization && typeof authorization === 'object' && 'useId' in authorization);
      return {originalAuthorization: answer.originalAuthorization, authorization};
    }};
}

test('opening a Site capture borrows the original Run, selected occurrence and ledger', async t => {
  const f = await liveChildFixture(t, undefined, {managedRun: {}, requestIdentity: {}, ledger: {},
    occurrence: {stage: 1, input: 2, task: 3, computeTask: 4}});
  const first = await f.authorize('read', 0);
  const second = await f.authorize('read', 1);
  assert.equal(f.preparations(), 1);
  assert.equal(first.originalAuthorization, f.grant);
  assert.equal(second.originalAuthorization, f.grant);
  assert.notEqual(first.authorization.useId, second.authorization.useId);
});

test('undeclared child authorization spends each ordinal once within its existing page budget', async t => {
  const f = await liveChildFixture(t);
  const first = await f.authorize('read', 0);
  assert.equal(first.originalAuthorization, f.grant);
  assert.equal(first.authorization.useId, `${f.requestId}-read-0`);
  await assert.rejects(f.authorize('read', 0), {code: 'InvalidInstalledSourceReadChild'});
  await assert.rejects(f.authorize('read', 2), {code: 'InvalidInstalledSourceReadChild'});
  assert.equal(f.calls(), 1);
  const second = await f.authorize('read', 1);
  assert.equal(second.originalAuthorization, f.grant);
  assert.equal(second.authorization.useId, `${f.requestId}-read-1`);
  await assert.rejects(f.authorize('read', 2), {code: 'InvalidInstalledSourceReadChild'});
  assert.equal(f.calls(), 2);
});

test('undeclared child authorization consumes its ordinal before reentrant or failed current checks', async t => {
  let f: Awaited<ReturnType<typeof liveChildFixture>>, entered = false;
  const original = new Error('OriginalCurrentRefusal');
  f = await liveChildFixture(t, async () => {
    if (entered) return;
    entered = true;
    await assert.rejects(f.authorize('read', 0), {code: 'InvalidInstalledSourceReadChild'});
    throw original;
  });
  await assert.rejects(f.authorize('read', 0), cause => cause === original);
  assert.equal(f.calls(), 1);
  await assert.rejects(f.authorize('read', 0), {code: 'InvalidInstalledSourceReadChild'});
  assert.equal((await f.authorize('read', 1)).originalAuthorization, f.grant);
  assert.equal(f.calls(), 2);
});
