import assert from 'node:assert/strict';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {createInstalledRowSourceAcquisition} from './installed-row-source-acquisition.mjs';

type AcquisitionPorts = Parameters<typeof createInstalledRowSourceAcquisition>[0];
type ReaderInput = Parameters<NonNullable<AcquisitionPorts['readPages']>>[0];

async function liveChildFixture(t: TestContext, current?: () => unknown) {
  const preparedProgram = {}, preparedSource = {checkedSource: {}}, access = {};
  const occurrence = {stage: 0, input: 0, task: 0};
  const owner = {checkedOwner: preparedProgram, effectful: false, access, occurrence,
    acquisition: {}, wholeInput: false, resource: 'records'};
  const grant = Object.freeze({scope: {}, grant: {}});
  const reader = Promise.withResolvers<ReaderInput>(), closeReader = Promise.withResolvers<void>();
  let currentReads = 0, grants = 0;
  const {open} = createInstalledRowSourceAcquisition({
    preparations: new WeakMap([[preparedSource, owner]]),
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
    startInstalledRowRun: () => ({
      run: {},
      complete() {return {};},
      closeAfterFailure() {},
    }),
    preparingSourceReads: new Set(),
    operationBindings: new Map([['records', 'read']]),
    text: (value: unknown) => typeof value === 'string' && value.length > 0,
    async readPages(options: ReaderInput) {
      reader.resolve(options);
      await closeReader.promise;
    },
  } as unknown as AcquisitionPorts);
  const opened = open({preparedProgram, preparedSource, occurrence} as Parameters<typeof open>[0]);
  t.after(async () => {closeReader.resolve(); await opened;});
  const {authorizeReadChild, rowRun} = await Promise.race([
    reader.promise, opened.then(() => assert.fail('Original Reader did not open')),
  ]);
  assert(authorizeReadChild);
  assert(rowRun);
  return {grant, requestId: rowRun.requestId, calls: () => currentReads - 1,
    async authorize(operation: string, ordinal: number) {
      const answer = await authorizeReadChild(operation, ordinal, undefined, undefined);
      assert(answer && typeof answer === 'object' && 'originalAuthorization' in answer && 'authorization' in answer);
      const authorization = answer.authorization;
      assert(authorization && typeof authorization === 'object' && 'useId' in authorization);
      return {originalAuthorization: answer.originalAuthorization, authorization};
    }};
}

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
