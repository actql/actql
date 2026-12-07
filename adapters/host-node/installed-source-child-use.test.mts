import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {types as nodeTypes} from 'node:util';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {parse} from 'acorn';
import {createInstalledRowSourceAcquisition} from './installed-row-source-acquisition.mjs';

// Execute the actual shared callback with explicit current/Site ports. These
// controls issue no authority, perform no transport and establish no funding.
const source = readFileSync(new URL('./installed-row-source-acquisition.mjs', import.meta.url), 'utf8');
const syntax = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
const owner = syntax.body.map(node => node.type === 'ExportNamedDeclaration' ? node.declaration : node)
  .find(node => node?.type === 'FunctionDeclaration' && node.id?.name === 'createInstalledRowSourceAcquisition');
assert(owner);
type Span = {type: string; start: number; end: number};
type Property = {type?: string; key?: {name?: string}; value?: Span};
const callbacks: Span[] = [];
function visit(node: unknown) {
  if (!node || typeof node !== 'object') return;
  const property = node as Property;
  if (property.type === 'Property' && property.key?.name === 'authorizeReadChild' &&
      property.value?.type === 'ArrowFunctionExpression') callbacks.push(property.value);
  for (const value of Object.values(node)) {
    if (Array.isArray(value)) value.forEach(visit);
    else if (value && typeof value === 'object') visit(value);
  }
}
visit(owner);
assert.equal(callbacks.length, 1);
const callback = source.slice(callbacks[0].start, callbacks[0].end);

function fixture(current?: () => unknown) {
  const grant = Object.freeze({scope: {}, grant: {}});
  let calls = 0;
  const ports = {readerDemand: undefined, owner: {resource: 'records'}, operation: 'read',
    nodeTypes, fail: (code: string) => {throw Object.assign(new Error(code), {code});},
    currentRead: async () => {calls++;if (current) await current();},
    prepared: {}, access: {}, signal: undefined,
    site: {issueReadGrant() {assert.fail('No child-specific grant in this control');}},
    granted: {}, grant, limits: {maxPages: 2}, runInvocationCid: 'original-run',
    dispatchRequestCid: 'original-request', nonce: 'original', directReadIdentity: undefined,
    text: (value: unknown) => typeof value === 'string' && value.length > 0};
  const authorize = Function(...Object.keys(ports),
    'let readChildIndex=0,rootReadUses=0,propertyOccurrences=0;' +
    'const readChildUses=new Map(),readChildOriginals=new WeakMap();return ' + callback + ';')
    (...Object.values(ports)) as (operation: string, ordinal: number) => Promise<{
      originalAuthorization: typeof grant; authorization: {useId: string};
    }>;
  return {authorize, grant, calls: () => calls};
}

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
    async currentRead(original, originalAccess) {
      assert.equal(original, preparedSource);
      assert.equal(originalAccess, access);
      if (currentReads++ > 0) await current?.();
      return {action: 'dispatch'};
    },
    site: {issueReadGrant({operation}) {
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
    async readPages(options) {
      reader.resolve(options);
      await closeReader.promise;
    },
  } as AcquisitionPorts);
  const opened = open({preparedProgram, preparedSource, occurrence} as Parameters<typeof open>[0]);
  t.after(async () => {closeReader.resolve(); await opened;});
  const {authorizeReadChild, rowRun} = await Promise.race([
    reader.promise, opened.then(() => assert.fail('Original Reader did not open')),
  ]);
  assert(authorizeReadChild);
  assert(rowRun);
  return {grant, requestId: rowRun.requestId, calls: () => currentReads - 1,
    authorize: (operation: string, ordinal: number) => authorizeReadChild(operation, ordinal, undefined, undefined)};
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

test('undeclared child authorization consumes its ordinal before reentrant or failed current checks', async () => {
  let f: ReturnType<typeof fixture>, entered = false;
  const original = new Error('OriginalCurrentRefusal');
  f = fixture(async () => {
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
