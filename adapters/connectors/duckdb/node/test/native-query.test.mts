import test from 'node:test';
import {ledgerUsageFields} from '../../../../host-common/ledger-contract.generated.mjs';
import assert from 'node:assert/strict';
import { mkdir, mkdtemp, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {inspect} from 'node:util';
import { DuckDBInstance } from '@duckdb/node-api';
import { authorizeLocalDatabase } from '../session.mjs';
import type {NativeAcquisitionPort} from '../native-acquisition.mjs';
import type {PrepareQuery} from '../settled-query.mjs';
import { runNativeQuery } from '../native-acquisition.mjs';
import {fixtureSourceAccess} from '../../../../host-node/authorization-fixture.mjs';
import {acquisitionOutcome} from '../../../../host-common/acquisition-outcome.mjs';
import {installNodeClientDispatchOwner} from '../../../../host-node/client-dispatch-owner.mjs';
import {createInstalledHostShutdown} from '../../../../host-node/installed-host-cleanup.mjs';
import {runtimeCore} from '../../../../host-common/runtime-core.mjs';
import * as cancellationMoon from
  '../../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

type Prepare = PrepareQuery<NativeAcquisitionPort, object, object, [reject: boolean], object>;
type Verify = Parameters<Prepare>[0];
type Failure = Error & {code?: string; failures: {primary: Error; cleanup: Error}[]; cleanupPending?: boolean; cleanupHandle: {retry(): Promise<unknown>}};
type DispatchOptions = Parameters<typeof installNodeClientDispatchOwner>[0];
type SourceProfile = NonNullable<DispatchOptions['sourceProfile']>;
type OpenSource = NonNullable<SourceProfile['sources']>[number]['open'];
type Recovery = {close(): unknown; cleanup(): Promise<boolean>; cleanupPending(): boolean};

const root = fileURLToPath(new URL('../../../../..', import.meta.url));
const limits = { maxRows: 100, maxCells: 100, maxTransportBytes: 10000,
  maxSqlBytes: 1000, maxParameters: 10, maxColumns: 10,
  memoryBytes: 128 * 1024 * 1024, threads: 1 };

// A trusted bridge lifecycle double, not an ActQL verifier or an evidence
// constructor. Real MoonBit admission/issuer conformance is tested separately.
function factory(events: string[], mode: string, cancellation?: AbortController) {
  return (verify: Verify) => {
    const attempt = Object.freeze({});
    const observation = Object.freeze({});
    let readView: unknown;
    const owns = (view: unknown) => {
      if (readView === undefined) readView = view;
      assert.equal(view, readView);
      assert.equal(verify(attempt), false);
    };
    return {
      attempt,
      port: {
        metadataSql: () => 'SELECT table_type FROM information_schema.tables WHERE table_schema = ? AND table_name = ?',
        metadataParameters: () => ['main', 'records'].map(value => ({ type: { id: 'VARCHAR' as const }, value })),
        acceptMetadata(chunk: Parameters<NativeAcquisitionPort['acceptMetadata']>[0], view: unknown) { owns(view); assert.deepEqual(chunk.columns, [['BASE TABLE']]); },
        finishMetadata(_fields: Parameters<NativeAcquisitionPort['finishMetadata']>[0], view: unknown) { owns(view); },
        validationSql: () => 'SELECT amount, id FROM main.records',
        nativeSql: () => 'SELECT id FROM main.records WHERE id > 1',
        nativeParameters: () => [],
        beginReceipt(role: string, fields: Parameters<NativeAcquisitionPort['beginReceipt']>[1], view: unknown) {
          owns(view); events.push(`${role}-begin`);
          assert.deepEqual(fields.map(field => field.name), role === 'validation_scan' ? ['amount', 'id'] : ['id']);
        },
        acceptChunk(role: string, chunk: Parameters<NativeAcquisitionPort['acceptChunk']>[1], view: unknown) {
          owns(view);
          assert.equal(chunk.rowCount, role === 'validation_scan' ? 3 : 2);
        },
        finishReceipt(role: string, view: unknown) {
          owns(view); events.push(`${role}-finished`);
          if (mode === `cancel-${role}`) cancellation!.abort();
          return mode === `foreign-${role}` ? Object.freeze({ ...attempt }) : attempt;
        },
        abort() { events.push('port-abort'); },
      },
      complete() {
        assert.equal(verify(attempt), true);
        assert.equal(verify({ ...attempt }), false);
        events.push('complete');
        if (mode === 'completion-failure' || mode === 'completion-close-failure') throw new Error('capture rejected');
        if (mode === 'async-completion') return Promise.resolve(observation);
        return observation;
      },
      bindInput(value: unknown, fail: boolean) {
        assert.equal(value, observation);
        assert.equal(verify(attempt), true);
        if (fail) throw new Error('consumer rejected');
        return observation;
      },
      abort() { events.push('attempt-abort'); },
      close() {
        events.push('close');
        assert.equal(verify(attempt), false);
        if (mode === 'completion-close-failure' &&
            events.filter(event => event === 'close').length === 1) {
          throw new Error('issuer close failed');
        }
      },
    };
  };
}

test('native coordinator requires both exact settled receipts and revokes failed or released ownership', async t => {
  const base = join(root, '_build/duckdb-fixtures');
  await mkdir(base, { recursive: true });
  const directory = await mkdtemp(join(base, 'native-query-'));
  try {
    const path = join(directory, 'source.duckdb');
    const database = await DuckDBInstance.create(path);
    const connection = await database.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE); INSERT INTO records VALUES (3, 30), (1, NULL), (2, 20)');
    } finally { connection.closeSync(); database.closeSync(); }
    const grant = await authorizeLocalDatabase(path, fixtureSourceAccess);
    const events: string[] = [];
    let transferred = 0;
    const captured = await runNativeQuery(grant, factory(events, 'success'),
      {...limits, maxSourceRows: 3}, undefined, {
      started() { assert.deepEqual(events, []); },
      chargeTransfer(bytes) { transferred += bytes; assert(!events.includes('complete')); },
      settled(confirmed) {
        assert.equal(confirmed, true);
        assert(events.includes('native_result-finished'));
        assert(!events.includes('complete'));
      },
    });
    assert(transferred > 0);
    assert.deepEqual(events, ['validation_scan-begin', 'validation_scan-finished',
      'native_result-begin', 'native_result-finished', 'complete']);
    assert.throws(() => captured.bindInput(true), /consumer rejected/);
    assert.equal(captured.bindInput(false), captured.observation);
    captured.close(); captured.close();
    assert.throws(() => captured.bindInput(false), { code: 'IssuerClosed' });
    assert.equal(events.filter(event => event === 'close').length, 1);
    const sourceRefused: string[] = [];
    const sourceLimits = {...limits, maxSourceRows: 2};
    const prepareSourceRefusal = (verify: Verify) => {
      const same = factory(sourceRefused, 'success')(verify);
      return {...same, port: {...same.port,
        acceptMetadata(...args: Parameters<NativeAcquisitionPort['acceptMetadata']>) {
          sourceLimits.maxSourceRows = 3;
          return same.port.acceptMetadata(...args);
        },
        nativeSql() { assert.fail('Source overflow must precede native filtering'); },
      }};
    };
    await assert.rejects(runNativeQuery(grant, prepareSourceRefusal, sourceLimits), error => {
      assert.equal((error as Failure).code, 'SourceRows');
      assert.equal(acquisitionOutcome(error).outcome, 'stopped');
      return true;
    });
    assert.deepEqual(sourceRefused.slice(-2), ['attempt-abort', 'close']);
    assert(!sourceRefused.includes('native_result-begin'));
    assert(!sourceRefused.includes('complete'));
    for (const mode of ['foreign-validation_scan', 'foreign-native_result',
      'cancel-validation_scan', 'cancel-native_result', 'completion-failure', 'async-completion']) {
      const failed: string[] = [];
      const controller = new AbortController();
      await assert.rejects(runNativeQuery(grant, factory(failed, mode, controller), limits, controller.signal), error => {
        assert.equal(acquisitionOutcome(error).outcome, 'stopped',
          'a physically settled session must transfer its confirmed end');
        if (mode.startsWith('foreign-')) return (error as Failure).code === 'ForeignAcceptedAttempt';
        if (mode === 'async-completion') return (error as Failure).code === 'InvalidCaptureCompletion';
        if (mode === 'completion-failure') return /capture rejected/.test((error as Failure).message);
        return (error as Failure).code === 'Cancelled' || (error as Failure).name === 'AbortError';
      });
      assert.deepEqual(failed.slice(-2), ['attempt-abort', 'close']);
      if (mode.startsWith('foreign-') || mode.startsWith('cancel-')) assert(!failed.includes('complete'));
      if (mode === 'cancel-validation_scan') assert(!failed.includes('native_result-begin'));
    }
    const failed: string[] = [];
    let failure: (Error & {cause: {primaryFailure: Error}}) | undefined;
    await assert.rejects(runNativeQuery(grant,
      factory(failed, 'completion-close-failure'), limits), error => {
      failure = error as typeof failure;
      return true;
    });
    const ended = acquisitionOutcome(failure);
    assert.equal(ended.outcome, 'unknown');
    assert.equal((ended.recovery as Recovery).cleanupPending(), true);
    assert.match(failure!.cause.primaryFailure.message, /capture rejected/);
    await (ended.recovery as Recovery).close();
    assert.equal(await (ended.recovery as Recovery).cleanup(), true);
    assert.equal((ended.recovery as Recovery).cleanupPending(), false);
    assert.equal(failed.filter(event => event === 'close').length, 2);
    await (ended.recovery as Recovery).cleanup();
    assert.equal(failed.filter(event => event === 'close').length, 2);
    assert.equal(failed.filter(event => event === 'complete').length, 1);
    assert.equal(failed.filter(event => event === 'validation_scan-begin').length, 1);

    const dispatching = (open: (options: Parameters<OpenSource>[0]) => unknown) => {
      const ref = {runDefinitionCid: 'physical-source-cleanup'} as Parameters<ReturnType<typeof installNodeClientDispatchOwner>['operation']>[0];
      const preparedProgram = {};
      const preparedSource = {checkedSource: {sourceRef: 'fixture-source'}};
      const capacity = {}, ledger = {};
      const transferBytes = BigInt(limits.maxTransportBytes);
      const executionBytes = BigInt(limits.memoryBytes);
      const stopped: [unknown, string][] = [];
      let computes = 0;
      let cancellationRequested = false, revision = 1, physicalCloseConfirmed = false;
      let frame: {cancellationRequested: boolean; revision: number; physicalCloseConfirmed: boolean; runDefinition: {wire: string}} | undefined;
      const lookupRunDefinition = () => {
        if (frame === undefined || frame.revision !== revision ||
            frame.physicalCloseConfirmed !== physicalCloseConfirmed) {
          frame = Object.freeze({cancellationRequested, revision,
            physicalCloseConfirmed, runDefinition: {wire: 'definition'}});
        }
        return frame;
      };
      const access = {};
      const owner = installNodeClientDispatchOwner({
        moon: {clientProgramAcquisitionCount: () => 1,
          clientProgramRequiresAcquisitionResultPublication(actual: unknown) {
            assert.strictEqual(actual, preparedProgram);
            // Lifecycle-only fixture: acquisition never publishes a Result.
            return false;
          },
          clientProgramPrepareSingleCapturedLocalInstalledLedger(program: unknown, selected: unknown, transfer: bigint, execution: bigint) {
            assert.strictEqual(program, preparedProgram);
            assert.strictEqual(selected, capacity);
            assert.equal(transfer, transferBytes);
            assert.equal(execution, executionBytes);
            return ledger;
          },
          clientProgramMultiCapturedLedgerUsage(actual: unknown) {
            assert.strictEqual(actual, ledger);
            return ledgerUsageFields.map(() => 0n);
          }},
        control: {runDefinitionRunId: () => 'physical-source-cleanup',
          runCancellationConfirmed: runtimeCore(cancellationMoon).publicationControl.runCancellationConfirmed},
        journal: {reservePhysicalStart: () => true,
          lookupRunDefinition,
          lookupReconciliationState: () => undefined,
          markPhysicalClose(actualRef: unknown, outcome: string, original: unknown) {
            assert.strictEqual(original, lookupRunDefinition());
            stopped.push([actualRef, outcome]); physicalCloseConfirmed = true;
          }},
        store: {confirmCommittedIndex: async () => undefined},
        startRun: async () => ({kind: 'reserved', ref}),
        hostConnection: () => true, observed: () => {},
        planFor: () => ({runDefinition: {wire: 'definition'}}),
        sourceProfile: {sourceAccess: access,
          // This existing dispatch oracle checks lifecycle, not Core admission.
          // Bind its capacity/usage ports to this exact fixture before opening.
          ledgerCapacity(actual: unknown) {
            assert.strictEqual(actual, preparedSource);
            return {capacity, transferBytes, executionBytes};
          },
          admitsSource: (source: string) => source === 'fixture-source', async open(options: Parameters<OpenSource>[0]) {
          try { return await open(options); }
          catch (error) { options.reportAcquisitionFailure(error); throw error; }
        }},
        runPublished: async () => { computes++; assert.fail('Compute must not start'); },
        now: () => '2026-10-01T00:00:00.000Z', namespaceId: 'namespace-a',
      } as unknown as DispatchOptions);
      return {owner: {...owner, cancel(ref: Parameters<ReturnType<typeof installNodeClientDispatchOwner>['cancel']>[0]) {
        cancellationRequested = true;
        revision++;
        return owner.cancel(ref);
      }}, ref, stopped, computes: () => computes,
        async start() {
          assert.equal(await owner.start({preparedProgram, principalId: 'owner',
            connection: {}, requestId: 'source-cleanup'}, {},
          {ref, runDefinition: {wire: 'definition'}, dispatchReserved: false} as Parameters<typeof owner.start>[2],
          {preparedSourceAccess: access,
            preparedSource} as Parameters<typeof owner.start>[3]), 'started');
          return owner.operation(ref);
        }};
    };
    let opens = 0;
    const over = dispatching(({signal}) => {
      opens++;
      return runNativeQuery(grant, factory([], 'success'), {...limits, maxRows: 1}, signal);
    });
    await over.start();
    try {await over.owner.drain();} catch (cause) {
      throw new Error(inspect((cause as Failure).failures, {depth: 5}), {cause});
    }
    assert.deepEqual(over.stopped, [[over.ref, 'failed']]);
    assert.equal(opens, 1);
    assert.equal(over.computes(), 0);

    const originalClose = DuckDBInstance.prototype.closeSync;
    let allowClose = false, acquired = 0;
    const closeMock = t.mock.method(DuckDBInstance.prototype, 'closeSync', function (this: DuckDBInstance) {
      if (!allowClose) throw new Error('PhysicalCloseInjected');
      return originalClose.call(this);
    });
    const pending = dispatching(({signal}) => {
      acquired++;
      return runNativeQuery(grant, factory([], 'success'), {...limits, maxRows: 1}, signal);
    });
    const shutdownEvents: string[] = [];
    const shutdown = createInstalledHostShutdown({
      stop: () => { shutdownEvents.push('stop'); pending.owner.cancel(pending.ref); },
      drain: () => pending.owner.drain(),
      ...Object.fromEntries(['retire', 'checkpoint', 'journal', 'source', 'effect', 'store']
        .map(name => [name, () => { shutdownEvents.push(name); }])),
    } as Parameters<typeof createInstalledHostShutdown>[0]);
    try {
      await pending.start();
      assert.deepEqual(pending.stopped, []);
      let closeFailure: Failure | undefined;
      await assert.rejects(shutdown.close(), error => {
        closeFailure = error as Failure;
        return (error as Failure).code === 'ClientDispatchCleanupPending';
      });
      assert.deepEqual(shutdownEvents, ['stop']);
      assert.equal(closeFailure!.cleanupPending, true);
      allowClose = true;
      await closeFailure!.cleanupHandle.retry();
      assert.deepEqual(pending.stopped, [[pending.ref, 'cancelled']]);
      assert.deepEqual(shutdown.status().pending, []);
      await shutdown.close();
      assert.deepEqual(shutdownEvents,
        ['stop', 'retire', 'checkpoint', 'journal', 'source', 'effect', 'store']);
      assert.equal(acquired, 1);
      assert.equal(pending.computes(), 0);
    } finally { allowClose = true; await pending.owner.drain(); closeMock.mock.restore(); }

    let enter: () => void, release: () => void, reportFailure: (error: unknown) => void;
    const entered = new Promise<void>(resolve => { enter = resolve; });
    const gate = new Promise<void>(resolve => { release = resolve; });
    const failedAfterDeadline = new Promise(resolve => { reportFailure = resolve; });
    let delayedOpens = 0;
    const delayed = dispatching(async ({signal, reportAcquisitionFailure}) => {
      delayedOpens++;
      const prepare = (verify: Verify) => {
        const bridge = factory([], 'success')(verify);
        const finishMetadata = bridge.port.finishMetadata;
        bridge.port.finishMetadata = async (...args) => {
          finishMetadata(...args); enter!(); await gate;
        };
        return bridge;
      };
      try { return await runNativeQuery(grant, prepare, {...limits, cancelWaitMs: 0}, signal); }
      catch (error) {
        reportAcquisitionFailure(error);
        reportFailure!(error);
        throw error;
      }
    });
    const finishing = delayed.start();
    await entered;
    delayed.owner.cancel(delayed.ref);
    const deadlineFailure = await failedAfterDeadline;
    assert.equal(acquisitionOutcome(deadlineFailure).outcome, 'unknown');
    assert.equal((acquisitionOutcome(deadlineFailure).recovery as Recovery).cleanupPending(), true);
    assert.deepEqual(delayed.stopped, []);
    release!();
    await finishing;
    await delayed.owner.drain();
    assert.deepEqual(delayed.stopped, [[delayed.ref, 'cancelled']]);
    assert.equal(delayedOpens, 1);
    assert.equal(delayed.computes(), 0);

    let permitCaptureClose = false, successfulReads = 0, physicalCloses = 0;
    const postCapture = dispatching(async ({signal}) => {
      successfulReads++;
      const capture = await runNativeQuery(grant, factory([], 'success'), limits, signal);
      return {setup: {}, checkedSource: {},
        prepareSourceEvidenceOriginal: () => { throw new Error('PostAcquisitionEvidenceFailed'); },
        async close() {
          if (!permitCaptureClose) throw new Error('CaptureCloseInjected');
          capture.close(); physicalCloses++;
        },
      };
    });
    await postCapture.start();
    await assert.rejects(postCapture.owner.drain(), error => {
      assert.equal((error as Failure).failures[0].primary.message, 'PostAcquisitionEvidenceFailed');
      assert.equal((error as Failure).failures[0].cleanup.message, 'CaptureCloseInjected');
      return (error as Failure).code === 'ClientDispatchCleanupPending';
    });
    assert.deepEqual(postCapture.stopped, []);
    permitCaptureClose = true;
    await postCapture.owner.drain();
    assert.deepEqual(postCapture.stopped, [[postCapture.ref, 'failed']]);
    await postCapture.owner.drain();
    assert.equal(successfulReads, 1);
    assert.equal(physicalCloses, 1);
    assert.equal(postCapture.computes(), 0);
  } finally { await rm(directory, { recursive: true, force: true }); }
});
