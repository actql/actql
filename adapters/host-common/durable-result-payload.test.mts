import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import type {TestContext} from 'node:test';
import type {DurableResultPayloadError} from './durable-result-payload.mjs';
import type {SynchronousRuntimeData} from './runtime-result.mjs';
import {
  storeCompletedOutputPayload,
  storeCompletedResultPayload,
  storeCompletedResultPublicationPayload,
  retainCompletedResultPublicationPayload,
} from './durable-result-payload.mjs';
import {runtimeCore} from './runtime-core.mjs';
import {withNodeInferResult} from '../host-node/infer-result-custody.mjs';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';

type PayloadControl = Parameters<typeof storeCompletedResultPublicationPayload>[1];
type PublicationOptions = Parameters<typeof storeCompletedResultPublicationPayload>[5];
type PublicationControl = PublicationOptions['control'];
type FailureStatus = Readonly<{pending: boolean; errors: readonly unknown[]}>;
type RetriableFailure = Omit<DurableResultPayloadError, 'cleanupHandle'> & Readonly<{
  cleanupHandle: Readonly<{status(): FailureStatus; retry(): Promise<FailureStatus>}>;
}>;
type ExportHooks = Readonly<{
  output?: unknown;
  next?(index: number): SynchronousRuntimeData;
  tail?: string;
  schemaWire?: string;
  cid?: string;
  logicalCid?: string;
  schemaCid?: string;
  resultFields?: readonly string[];
  codecCid?: string;
  cancelled?(): SynchronousRuntimeData;
}>;

const runtimePath = '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
const moon = await import(runtimePath) as object;

const digest = (value: string) => `sha256:${createHash('sha256')
  .update(value).digest('hex')}`;
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const defaultSchemaWire =
  '{"answer":{"nullable":false,"type":"integer"}}';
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
async function fixture(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-public-payload-'));
  const physical = await openCombinedWorkspaceContent({
    directory,
    capacityBytes: 1024 * 1024,
    maxObjectBytes: 64 * 1024,
    maxObjects: 100,
    maxContractNodes: 1000,
    maxContractDepth: 64,
  });
  const writers: ReturnType<typeof physical.createPreparedObjectWriter>[] = [];
  const holdings = new Map<string, string>();
  function createPreparedObjectWriter(maxBytes: number) {
    const writer = physical.createPreparedObjectWriter(maxBytes);
    writers.push(writer);
    return writer;
  }
  t.after(async () => {
    // Node after hooks run in registration order. Retire the same Store owner
    // before deleting its directory; failed cleanup must retain that original.
    for (const holdingCid of holdings.values()) {
      const retired = await physical.retirePhysicalHolding(holdingCid);
      assert.equal(retired.cleanup.status().pending, false);
    }
    await physical.close();
    await rm(directory, {recursive: true, force: true});
  });
  return {
    storeAuthorityCid: physical.storeAuthorityCid,
    status: physical.status,
    assertNoReservations() {
      for (const writer of writers) assert.equal(writer.status().reservationHeld, false);
    },
    createPreparedObjectWriter,
    createObjectWriter(maxBytes: number) {
      const writer = createPreparedObjectWriter(maxBytes);
      return {...writer, async seal(expectedCid: string) {
        const sealed = await writer.seal(expectedCid);
        const holdingCid = digest('export ' + sealed.cid);
        try {
          await physical.commitPhysicalHolding({
            version: 'actql-local-physical-holding/0.1', namespace: 'content',
            holding_cid: holdingCid, manifest_cid: sealed.cid,
            objects: [{cid: sealed.cid, byte_count: sealed.bytes}],
          }, [sealed.prepared]);
        } catch (cause) {
          assert.equal(await sealed.prepared.release(), true);
          throw cause;
        }
        holdings.set(sealed.cid, holdingCid);
        return {cid: sealed.cid, bytes: sealed.bytes, created: sealed.created};
      }};
    },
    async putPreparedResultSchema(wire: string, semanticCid: string) {
      const writer = createPreparedObjectWriter(Buffer.byteLength(wire));
      try {
        await writer.append(wire);
        const {cid, bytes, created, prepared} = await writer.seal(semanticCid);
        return {physical: {cid, bytes, created}, semanticCid, created, prepared};
      } catch (cause) {
        await writer.cancel();
        throw cause;
      }
    },
    async consumeObject(identity: string, accept: (chunk: Uint8Array) => unknown) {
      const holdingCid = holdings.get(identity);
      assert(holdingCid);
      await physical.consumePhysicalHolding(holdingCid, 0, accept);
    },
  };
}

function exportFixture(parts: readonly string[], text: string, hooks: ExportHooks = {}) {
  let index = 0;
  return Object.freeze({
    payloadFailureAction: payloadProgress.payloadFailureAction,
    cleanupOwnerAction: payloadProgress.cleanupOwnerAction,
    begin(output: unknown, supplied: Parameters<PayloadControl['begin']>[1]) {
      assert.equal(output, hooks.output);
      assert.equal(supplied, limits);
      return {};
    },
    next() {
      hooks.next?.(index);
      return index < parts.length ? parts[index++] : undefined;
    },
    finish() { return hooks.tail ?? ''; },
    identity() {
      const resultSchemaWire = hooks.schemaWire ?? defaultSchemaWire;
      return Object.freeze({
        orderedRowsCid: hooks.cid ?? digest(text),
        logicalRelationCid: hooks.logicalCid ??
          digest(`{"sort":"relation","value":${text}}`),
        resultSchemaCid: hooks.schemaCid ?? digest(resultSchemaWire),
        resultSchemaWire,
        resultFields: hooks.resultFields ?? ['answer'],
        codecContractCid: hooks.codecCid ?? cid('d'),
        bytes: Buffer.byteLength(text),
        nodes: 7,
        rows: 2,
        schemaBytes: Buffer.byteLength(resultSchemaWire),
        schemaNodes: 8,
        schemaFields: 1,
      });
    },
    cancel() { hooks.cancelled?.(); },
  });
}

test('exact Result occurrence streams through the same bounded Store path',
  async t => {
    const store = await fixture(t);
    const host = {};
    const text = '[{"answer":1}]';
    const resultLimits = Object.freeze({
      maxResultFields: 10,
      maxResultMappingWork: 100,
      maxResultOrderWork: 100,
      maxResultWorkspaceEntries: 10,
      ...limits,
    });
    const control = {
      ...exportFixture([text], text, {}),
      beginResult(actualHost: object, result: number, supplied: Parameters<PayloadControl['beginResult']>[2]) {
        assert.equal(actualHost, host);
        assert.equal(result, 2);
        assert.equal(supplied, resultLimits);
        return {};
      },
    };
    const stored = await storeCompletedResultPayload(
      store, control, host, 2, resultLimits,
    );
    assert.equal(stored.physical.cid, digest(text));
    assert.equal(stored.orderedRows.orderedRowsCid, digest(text));
  });

test('aborted INFER publication holds its Result until Store cleanup acknowledges stop', async () => {
  const abort = new AbortController();
  const reason = new Error('publication stopped');
  const events: string[] = [];
  const handle = {};
  let closed = false, allowClose = false;
  const cleanup = Object.freeze({
    status: () => ({pending: !closed}),
    async retry() {
      if (allowClose) {
        closed = true;
        events.push('store closed');
      }
    },
  });
  const output = { ...exportFixture([], '[{"answer":1}]', {
    cancelled: () => {events.push('export cancelled');},
  }), beginResult() {return handle;}, issueResultEvidence() {return {derivation: {}, ordering: {}};}};
  const publication: PublicationOptions = {
    control: {
      issueResultArtifact() {return {};},
      admitCompletedResultSnapshot() {return {};},
      issueDurableResultBinding() {assert.fail('aborted Result must not be bound');},
    },
    runDefinition: {identity: cid('b')}, definition: {}, invocation: {}, retention: {}, evidenceContext: {},
    limits: {maxWireBytes: 4096, maxNodes: 100, maxDepth: 10},
  };
  const run = withNodeInferResult({
    binding: {}, result: 0, signal: abort.signal,
    moon: {
      clientProgramInferPublicationBegin: () => ({$tag: 1, _0: {}}),
      clientProgramInferPublicationAdvance: () => ({$tag: 1, _0: {_0: true}}),
      clientProgramInferPublicationSelection: () => ({}),
      clientProgramInferPublicationFinish: () => ({$tag: 1, _0: handle}),
      clientProgramInferPublicationStoreExport: () => ({$tag: 1, _0: handle}),
      clientProgramInferPublicationCancel() {events.push('INFER cancelled'); return true;},
      clientProgramInferPublicationRelease() {events.push('INFER released'); return true;},
    },
    consume: ({signal}) => retainCompletedResultPublicationPayload(output, handle, 0, {
      ...limits, maxResultFields: 10, maxResultMappingWork: 100,
      maxResultOrderWork: 100, maxResultWorkspaceEntries: 10,
    }, publication, async actual => {
      assert.equal(actual, handle);
      abort.abort(reason);
      assert.equal(signal?.reason, reason);
      await Promise.resolve();
      assert.deepEqual(events, []);
      throw Object.assign(reason, {cleanupPending: true, cleanupHandle: cleanup});
    }, signal),
  });
  let retained: Readonly<{status(): {pending: boolean}; retry(): Promise<boolean>}> | undefined;
  await assert.rejects(run, error => {
    const failure = error as {cleanupPending?: boolean; cleanupHandle?: typeof retained};
    retained = failure.cleanupHandle;
    return failure.cleanupPending === true;
  });
  assert.deepEqual(events, []);
  assert.ok(retained);
  await assert.rejects(retained.retry(), {code: 'ClientDispatchCleanupPending'});
  assert.equal(retained.status().pending, true);
  assert.deepEqual(events, []);
  allowClose = true;
  assert.equal(await retained.retry(), true);
  assert.equal(retained.status().pending, false);
  assert.equal(await retained.retry(), false);
  assert.deepEqual(events, ['store closed', 'export cancelled', 'INFER released']);
});

test('Result evidence is issued before its durable payload becomes visible',
  async t => {
    const store = await fixture(t);
    const host = {};
    const text = '[{"answer":1}]';
    const resultLimits = Object.freeze({
      maxResultFields: 10,
      maxResultMappingWork: 100,
      maxResultOrderWork: 100,
      maxResultWorkspaceEntries: 10,
      ...limits,
    });
    const evidenceContext = Object.freeze({context: true});
    const publicationLimits = Object.freeze({
      maxWireBytes: 4096, maxNodes: 100, maxDepth: 10,
    });
    const events: string[] = [];
    const evidence = Object.freeze({derivation: {}, ordering: {}});
    const artifact = Object.freeze({name: 'result_artifact'});
    const snapshot = Object.freeze({kind: 'captured-result-snapshot'});
    const durableBinding = Object.freeze({name: 'durable_result_binding'});
    const publicationControl = Object.freeze<PublicationControl>({
      issueResultArtifact(handle, invocation, retention, supplied) {
        assert.deepEqual(handle, {});
        assert.equal(invocation, 'invocation');
        assert.equal(retention, 'retention');
        assert.equal(supplied, publicationLimits);
        events.push('artifact');
        return artifact;
      },
      admitCompletedResultSnapshot(handle, supplied) {
        assert.deepEqual(handle, {});
        // Result rows and their wrapper use the original output envelope,
        // independently of small artifact/binding metadata contract bounds.
        assert.equal(supplied, resultLimits);
        events.push('snapshot');
        return snapshot;
      },
      issueDurableResultBinding(chain, physical, supplied) {
        assert.equal(chain.runDefinition, runDefinition);
        assert.equal(chain.definition, 'result-definition');
        assert.equal(chain.invocation, 'invocation');
        assert.equal(chain.artifact, artifact);
        assert.equal(chain.ordering, evidence.ordering);
        assert.equal(chain.retention, 'retention');
        assert.deepEqual(physical, {
          codecContractCid: cid('d'),
          resultFields: ['answer'],
          resultSchemaWire: defaultSchemaWire,
          materialGenerationCid: digest(text),
          storeAuthorityCid: store.storeAuthorityCid,
          rowCount: 2,
          byteCount: Buffer.byteLength(text),
          physicalSha256: digest(text).slice('sha256:'.length),
        });
        assert.equal(supplied, publicationLimits);
        events.push('binding');
        return durableBinding;
      },
    });
    const runDefinition = Object.freeze({identity: cid('b')});
    const publication = Object.freeze({
      control: publicationControl,
      runDefinition,
      definition: 'result-definition',
      evidenceContext,
      limits: publicationLimits,
      invocation: 'invocation',
      retention: 'retention',
    });
    const control = {
      ...exportFixture([text], text, {
        cancelled: () => events.push('cancel'),
      }),
      beginResult(actualHost: object, result: number, supplied: Parameters<PayloadControl['beginResult']>[2]) {
        assert.equal(actualHost, host);
        assert.equal(result, 0);
        assert.equal(supplied, resultLimits);
        return {};
      },
      issueResultEvidence(handle: Parameters<PayloadControl['issueResultEvidence']>[0], context: unknown, supplied: unknown) {
        assert.deepEqual(handle, {});
        assert.equal(context, evidenceContext);
        assert.equal(supplied, publicationLimits);
        events.push('evidence');
        return evidence;
      },
    };
    const stored = await storeCompletedResultPublicationPayload(
      store,
      control,
      host,
      0,
      resultLimits,
      publication,
    );
    assert.equal(stored.publication!.derivation, evidence.derivation);
    assert.equal(stored.publication!.ordering, evidence.ordering);
    assert.equal(stored.publication!.artifact, artifact);
    assert.equal(stored.publication!.snapshot, snapshot);
    assert.equal(stored.publication!.durableBinding, durableBinding);
    assert.equal(stored.schema!.semanticCid, digest(defaultSchemaWire));
    assert.equal(stored.physicalPrepared.cid, stored.physical.cid);
    assert.notEqual(stored.physicalPrepared, stored.prepared);
    assert.deepEqual(events,
      ['evidence', 'artifact', 'snapshot', 'binding', 'cancel']);
    assert.equal(stored.prepared!.status().pending, true);

    const failing = {
      ...control,
      issueResultEvidence() { throw new Error('evidence rejected'); },
    };
    await assert.rejects(
      storeCompletedResultPublicationPayload(
        store,
        failing,
        host,
        0,
        resultLimits,
        publication,
      ),
      error => (error as DurableResultPayloadError).code === 'DurableResultPayloadFailed' &&
        ((error as DurableResultPayloadError).primaryFailure as Error | undefined)?.message === 'evidence rejected',
    );
    assert.equal(store.status().objectCount, 2);
    assert.equal(store.status().storedBytes, Buffer.byteLength(text) + Buffer.byteLength(defaultSchemaWire));
    store.assertNoReservations();
    assert.equal(await stored.prepared!.release(), true);
    assert.equal(stored.prepared!.status().pending, false);
    assert.equal(store.status().objectCount, 0);
    assert.equal(store.status().storedBytes, 0);
  });

test('canonical batches stream to one durable object without whole-array input',
  async t => {
    const store = await fixture(t);
    const output = {};
    const text = '[{"a":1},{"a":"é😀"}]';
    const parts = ['[{"a":1}', ',{"a":"é', '😀"}'];
    let cancelled = 0;
    const result = await storeCompletedOutputPayload(
      store,
      exportFixture(parts, text, {
        output,
        tail: ']',
        cancelled: () => { cancelled++; },
      }),
      output,
      limits,
    );
    assert.deepEqual(result, {
      physical: {cid: digest(text), bytes: Buffer.byteLength(text),
        created: true},
      orderedRows: {orderedRowsCid: digest(text),
        logicalRelationCid:
          'sha256:5b3aeccd9ebf1cf22f64ef2357114e647d1daac6fbb7957e30a3e3043d7254d1',
        resultSchemaCid: digest(defaultSchemaWire),
        resultSchemaWire: defaultSchemaWire,
        resultFields: ['answer'],
        codecContractCid: cid('d'),
        bytes: Buffer.byteLength(text), nodes: 7, rows: 2,
        schemaBytes: Buffer.byteLength(defaultSchemaWire),
        schemaNodes: 8, schemaFields: 1},
    });
    assert.equal(cancelled, 1, 'the export receipt releases its source');
    const bytes: Buffer[] = [];
    await store.consumeObject(result.physical.cid,
      chunk => bytes.push(Buffer.from(chunk)));
    assert.equal(Buffer.concat(bytes).toString('utf8'), text);
    store.assertNoReservations();
  });

test('identity mismatch and cancellation cannot leave a sealed object',
  async t => {
    for (const mode of ['identity', 'cancel']) {
      const store = await fixture(t);
      const output = {};
      const text = '[{"a":1},{"a":2}]';
      const controller = new AbortController();
      let cancelled = 0;
      const control = exportFixture(['[{"a":1}', ',{"a":2}'], text, {
        output,
        tail: ']',
        cid: mode === 'identity' ? cid('f') : undefined,
        next: index => {
          if (mode === 'cancel' && index === 1) controller.abort();
        },
        cancelled: () => { cancelled++; },
      });
      await assert.rejects(
        storeCompletedOutputPayload(
          store, control, output, limits, controller.signal,
        ),
        mode === 'identity'
          ? error => (error as DurableResultPayloadError).code === 'DurableResultPayloadFailed' &&
            ((error as DurableResultPayloadError).primaryFailure as (Error & {code?: string}) | undefined)?.code ===
              'PublicationObjectIdentityMismatch'
          : error => (error as DurableResultPayloadError).code === 'DurableResultPayloadFailed' &&
            ((error as DurableResultPayloadError).primaryFailure as Error | undefined)?.name === 'AbortError',
      );
      assert.equal(cancelled, 1);
      assert.equal(store.status().storedBytes, 0);
      assert.equal(store.status().objectCount, 0);
      store.assertNoReservations();
    }
  });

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
