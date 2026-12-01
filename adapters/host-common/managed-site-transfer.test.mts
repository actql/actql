import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {
  beginExecutionSiteTeardown,
  createInProcessExecutionSite,
  executionSiteCandidate,
  executionSiteStatus,
  installExecutionSites,
  prepareExecutionSitePolicy,
  revokeExecutionSite,
} from './execution-sites.mjs';
import {createManagedSiteTransferCoordinator} from
  './managed-site-transfer.mjs';
import {createExecutionSiteControlFixture} from
  './execution-site-control.fixture.mjs';
import {createManagedMemoryTransferProvider, managedMemoryTransferContract} from
  '../store-local/managed-memory-transfer.mjs';
import {registerManagedMemoryInput} from
  '../store-local/managed-memory-representations.mjs';
import type {ManagedFailure} from './managed-failure.mjs';
import type {ExecutionAuthorizationError} from './authorization-gate.mjs';

type TransferCore = Parameters<typeof createManagedSiteTransferCoordinator>[1];
type SitePolicyOptions = NonNullable<Parameters<typeof prepareExecutionSitePolicy>[0]>;
type Provider = NonNullable<SitePolicyOptions['transferProvider']>;
type CopyOptions = NonNullable<Parameters<Provider['copy']>[0]>;
type SiteInput = NonNullable<Parameters<typeof executionSiteCandidate>[0]>['inputs'][number];
type TransferEvent = readonly [string, ...(number | bigint | boolean)[]];
type AuthorizationFixture = typeof import('../host-node/authorization-fixture.mjs');
type Authorization = Awaited<ReturnType<AuthorizationFixture['fixtureAuthorization']>>;
type Decide = NonNullable<NonNullable<Parameters<AuthorizationFixture['fixtureAuthorization']>[1]>['decide']>;
type TestDecide = (view: Parameters<Decide>[0]) => ReturnType<Decide>;
type AuthorizationFailure = ExecutionAuthorizationError & {
  authorization: Awaited<ReturnType<Authorization['authorize']>>;
};

// Only the selected authorization cases need this fixture's release builder.
// Pure cleanup cases must not import it and start an unrelated Common build.
let accountEntry: AuthorizationFixture['accountEntry'];
let fixtureAuthorization: AuthorizationFixture['fixtureAuthorization'];
let sqliteDeferral: AuthorizationFixture['sqliteDeferral'];
async function loadAuthorizationFixture() {
  ({accountEntry, fixtureAuthorization, sqliteDeferral} = await import(
    '../host-node/authorization-fixture.mjs'));
}

const estimate = Object.freeze({
  transferBytes: 4096n,
  retainedBytes: 16384n,
  executionBytes: 64n,
});
const siteControl = createExecutionSiteControlFixture();

const site = (key: string) => createInProcessExecutionSite({
  key,
  generation: 1,
  runtimeRevision: 'transfer-test-runtime/1',
});

type Transfer = ReturnType<TransferCore['transferBegin']> & {
  attempt: number;
  sourceTask: number;
  transferred: bigint;
  settled: boolean;
  completed: boolean;
  released: boolean;
  reservationOpen: boolean;
  cleanupPending: boolean;
};
type Progress = ReturnType<TransferCore['transferProgressBegin']> & {
  transfer: Transfer;
  sourceAccessStopped: boolean;
  sourceSiteSettled: boolean;
  destinationPresent: boolean;
  destinationVerified: boolean;
  destinationReclaimed: boolean;
  destinationHoldingAcquired: boolean;
  destinationHoldingReleased: boolean;
  destinationSiteSettled: boolean;
  destinationCleanupReleased: boolean;
};
type Receipt = ReturnType<TransferCore['transferComplete']> & {transfer: Transfer; retained: bigint};

// Protocol test double for Coordinator lifecycle mechanics only. The real
// MoonBit ledger and common completion authority are exercised by the standard
// two-Site Host test; this object cannot issue a product task completion.
function coreFor(input: object | readonly object[], logicalMaterial: object | readonly object[],
  events: TransferEvent[] = []): TransferCore {
  let attempt = 0;
  const inputs = Array.isArray(input) ? input : [input];
  const materials = Array.isArray(logicalMaterial)
    ? logicalMaterial : [logicalMaterial];
  return Object.freeze({
    managedInputMatches(value: unknown, material: object) {
      return inputs.some((candidate, index) =>
        value === candidate && material === materials[index]);
    },
    transferBegin(_setup: object, sourceTask: number, transfer: bigint, retained: bigint, execution: bigint) {
      events.push(['begin', sourceTask, transfer, retained, execution]);
      return {
        attempt: ++attempt,
        sourceTask,
        transferred: 0n,
        settled: false,
        completed: false,
        released: false,
        reservationOpen: true,
        cleanupPending: false,
      } as Transfer;
    },
    transferCharge(_setup: object, transfer: Transfer, bytes: bigint) {
      transfer.transferred += bytes;
      events.push(['charge', bytes]);
    },
    transferSettle(_setup: object, transfer: Transfer, confirmed: boolean) {
      events.push(['settle', confirmed]);
      if (confirmed) transfer.settled = true;
      else transfer.cleanupPending = true;
    },
    transferComplete(_setup: object, transfer: Transfer, retained: bigint) {
      assert.equal(transfer.settled, true);
      events.push(['complete', retained]);
      transfer.completed = true;
      transfer.reservationOpen = false;
      return {transfer, retained} as Receipt;
    },
    transferReceipt(receipt: Receipt) {
      return [receipt.transfer.sourceTask, receipt.transfer.attempt,
        receipt.transfer.transferred, receipt.retained, 1];
    },
    transferReceiptMatches(receipt: Receipt, transfer: Transfer, source: number, bytes: bigint, retained: bigint) {
      return receipt.transfer === transfer && !transfer.released &&
        transfer.completed && receipt.transfer.sourceTask === source &&
        receipt.transfer.transferred === bytes && receipt.retained === retained;
    },
    transferAbort(_setup: object, transfer: Transfer, confirmed: boolean) {
      assert.equal(confirmed, true);
      transfer.settled = true;
      transfer.reservationOpen = false;
      events.push(['abort']);
    },
    transferRelease(_setup: object, receipt: Receipt) {
      receipt.transfer.released = true;
      events.push(['release', receipt.transfer.attempt]);
    },
    transferProgressBegin(transfer: Transfer) {
      return {
        transfer,
        sourceAccessStopped: false,
        sourceSiteSettled: false,
        destinationPresent: false,
        destinationVerified: false,
        destinationReclaimed: false,
        destinationHoldingAcquired: false,
        destinationHoldingReleased: false,
        destinationSiteSettled: false,
        destinationCleanupReleased: false,
      } as Progress;
    },
    transferRecordSourceStop(progress: Progress) {
      progress.sourceAccessStopped = true;
      return true;
    },
    transferRecordSourceSiteSettlement(progress: Progress) {
      if (!progress.sourceAccessStopped) return false;
      progress.sourceSiteSettled = true;
      return true;
    },
    transferRecordDestinationCreated(progress: Progress) {
      if (progress.destinationPresent || progress.destinationReclaimed) {
        return false;
      }
      progress.destinationPresent = true;
      return true;
    },
    transferRecordDestinationAdmission(
      progress: Progress, value: Parameters<TransferCore['transferRecordDestinationAdmission']>[1],
    ) {
      const admitted = progress.destinationPresent &&
        value.distinctMaterial && value.distinctGeneration &&
        Number.isSafeInteger(value.rows) && value.rows >= 0 &&
        Number.isSafeInteger(value.batches) && value.batches >= 0 &&
        Number.isSafeInteger(value.maxBatchRows) && value.maxBatchRows > 0 &&
        Number.isSafeInteger(value.maxBatchBytes) && value.maxBatchBytes > 0 &&
        typeof value.transferredBytes === 'bigint' &&
        value.transferredBytes >= 0n &&
        value.transferredBytes <= value.transferLimit &&
        typeof value.retainedBytes === 'bigint' &&
        value.retainedBytes >= 0n &&
        value.retainedBytes <= value.retentionLimit;
      if (admitted) progress.destinationVerified = true;
      return admitted;
    },
    transferRecordDestinationHolding(progress: Progress) {
      if (!progress.destinationVerified) return false;
      progress.destinationHoldingAcquired = true;
      return true;
    },
    transferRecordDestinationReclaimed(progress: Progress) {
      progress.destinationReclaimed = true;
      return true;
    },
    transferRecordDestinationSiteSettlement(progress: Progress) {
      if (progress.destinationPresent &&
          !progress.destinationReclaimed &&
          !progress.destinationHoldingAcquired) return false;
      progress.destinationSiteSettled = true;
      return true;
    },
    transferRecordDestinationCleanupRelease(progress: Progress) {
      if (!progress.destinationSiteSettled) return false;
      progress.destinationCleanupReleased = true;
      return true;
    },
    transferRecordSiteHoldingRelease(progress: Progress) {
      if (!progress.destinationHoldingAcquired ||
          !progress.destinationReclaimed ||
          (progress.transfer.completed ? !progress.transfer.released :
            progress.transfer.reservationOpen)) return false;
      progress.destinationHoldingReleased = true;
      return true;
    },
    transferCommitAction(progress: Progress) {
      const transfer = progress.transfer;
      if (transfer.released) throw new Error('NotReady');
      if (transfer.completed) return 12;
      if (!progress.sourceAccessStopped) return 0;
      if (!progress.sourceSiteSettled) return 2;
      if (!progress.destinationVerified) throw new Error('NotReady');
      if (!transfer.settled) return 3;
      if (!progress.destinationHoldingAcquired ||
          progress.destinationHoldingReleased) return 4;
      if (!progress.destinationSiteSettled) return 5;
      if (!progress.destinationCleanupReleased) return 6;
      return 7;
    },
    transferCleanupAction(progress: Progress) {
      const transfer = progress.transfer;
      const destinationReclaimed = !progress.destinationPresent ||
        progress.destinationReclaimed;
      const siteHoldingReleased = !progress.destinationHoldingAcquired ||
        progress.destinationHoldingReleased;
      if (!progress.sourceAccessStopped) {
        if (!transfer.completed && transfer.reservationOpen &&
            !transfer.cleanupPending) {
          return 1;
        }
        if (destinationReclaimed && !progress.destinationSiteSettled) return 5;
        if (destinationReclaimed &&
            !progress.destinationCleanupReleased) return 6;
        return 0;
      }
      if (!progress.sourceSiteSettled) return 2;
      if (!destinationReclaimed) return 8;
      if (!progress.destinationSiteSettled) return 5;
      if (!progress.destinationCleanupReleased) return 6;
      if (transfer.completed) {
        if (!transfer.released) return 10;
        if (!siteHoldingReleased) return 11;
        return 12;
      }
      if (transfer.reservationOpen) return 9;
      if (!siteHoldingReleased) return 11;
      return 12;
    },
  });
}

function setup(provider: Provider | (Omit<Provider, 'contract'> & {contract?: undefined}),
  sourceSite = site('source'), destinationSite = site('destination'), control = siteControl) {
  const contribution = Object.freeze({
    registration: Object.freeze({}),
    managedSelectionKey: 'consumer',
  });
  const installation = installExecutionSites(prepareExecutionSitePolicy({
    sites: sourceSite === destinationSite
      ? [sourceSite] : [sourceSite, destinationSite],
    placements: new Map([['consumer', [destinationSite]]]),
    transferProvider: provider.contract ? provider : Object.freeze({
      contract: managedMemoryTransferContract,
      ...provider,
    }),
  }), [contribution], control);
  return {sourceSite, destinationSite, contribution, installation};
}

function candidateFor(
  context: ReturnType<typeof setup>, sourceMaterial: object, logicalMaterial: object,
  generation = {}, sourceTask = 1,
  transferMode?: SiteInput['transferMode'],
) {
  const occurrence = Object.freeze({
    task: sourceTask,
    material: logicalMaterial,
    site: context.sourceSite,
    siteMaterial: sourceMaterial,
    materialGeneration: generation,
    transferMode,
  });
  const candidate = executionSiteCandidate({
    installation: context.installation,
    contribution: context.contribution,
    site: context.destinationSite,
    task: sourceTask + 1,
    registration: context.contribution.registration,
    inputs: [occurrence],
    durationMilliseconds: 1n,
    acceptsSiteTransfer: true,
  });
  assert(candidate);
  assert.equal(candidate.excluded, undefined);
  return {candidate, occurrence};
}

test('explicit same-Site preservation copy creates a new material generation', async () => {
  const input = {}, logicalMaterial = {}, sourceMaterial = {};
  const source = registerManagedMemoryInput(
    sourceMaterial,
    value => value === input,
    () => true,
    Object.freeze({
      async read(_file, emit) {
        await emit('{"id":1}');
        await emit('{"id":1}');
      },
    }),
    () => {},
    estimate,
  );
  const sameSite = site('same-site');
  const context = setup(createManagedMemoryTransferProvider({
    maxBatchRows: 1,
    maxBatchBytes: 64,
  }), sameSite, sameSite);
  const {candidate} = candidateFor(
    context,
    sourceMaterial,
    logicalMaterial,
    {},
    1,
    'preserve-to-independent-material',
  );
  assert.equal(candidate.transfers.length, 1);
  const coordinator = createManagedSiteTransferCoordinator(
    {}, coreFor(input, logicalMaterial), context.installation,
  );
  const result = await coordinator.resolve(candidate, [input]);
  assert.notEqual(result.materials[0], sourceMaterial);
  assert.equal(result.records[0].sourceSite.key, 'same-site');
  assert.equal(result.records[0].destinationSite.key, 'same-site');
  assert.equal(result.records[0].rows, 2);
  await coordinator.close();
  await source.close();
  beginExecutionSiteTeardown(sameSite);
  assert.equal(executionSiteStatus(sameSite).teardownComplete, true);
});

test('cache shares only the exact source occurrence, not a physical handle', async () => {
  const firstInput = {}, secondInput = {};
  const firstLogical = {}, secondLogical = {}, sourceMaterial = {};
  const source = registerManagedMemoryInput(
    sourceMaterial,
    value => value === firstInput || value === secondInput,
    () => true,
    Object.freeze({
      async read(_file, emit) { await emit('{"id":1}'); },
    }),
    () => {},
    estimate,
  );
  const context = setup(createManagedMemoryTransferProvider({
    maxBatchRows: 2,
    maxBatchBytes: 64,
  }));
  const first = candidateFor(
    context, sourceMaterial, firstLogical, {}, 1,
  );
  const second = candidateFor(
    context, sourceMaterial, secondLogical, {}, 2,
  );
  const events: TransferEvent[] = [];
  const coordinator = createManagedSiteTransferCoordinator(
    {}, coreFor(
      [firstInput, secondInput], [firstLogical, secondLogical], events,
    ), context.installation,
  );
  const firstResult = await coordinator.resolve(
    first.candidate, [firstInput],
  );
  const secondResult = await coordinator.resolve(
    second.candidate, [secondInput],
  );
  assert.notEqual(firstResult.materials[0], secondResult.materials[0]);
  assert.notEqual(firstResult.records[0].transferAttempt,
    secondResult.records[0].transferAttempt);
  assert.equal(firstResult.records[0].sourceTask, 1);
  assert.equal(secondResult.records[0].sourceTask, 2);
  assert.equal(events.filter(([name]) => name === 'begin').length, 2);
  await coordinator.releaseSource(first.occurrence);
  assert.deepEqual(events.filter(([name]) => name === 'release')
    .map(([, attempt]) => attempt), [1]);
  const secondAgain = await coordinator.resolve(
    second.candidate, [secondInput],
  );
  assert.equal(secondAgain.materials[0], secondResult.materials[0],
    'releasing one occurrence must not close another occurrence on the same physical source');
  assert.equal(events.filter(([name]) => name === 'begin').length, 2);
  await coordinator.close();
  assert.deepEqual(events.filter(([name]) => name === 'release')
    .map(([, attempt]) => attempt), [1, 2]);
  await source.close();
});

test('delayed source stop retains its exact pin but not destination cleanup', async () => {
  const input = {}, logicalMaterial = {}, sourceMaterial = {};
  let stopped = false;
  const nativeCleanup = Object.freeze({
    status: () => Object.freeze({pending: !stopped}),
    async retry() { stopped = true; return this.status(); },
  });
  const source = registerManagedMemoryInput(
    sourceMaterial,
    value => value === input,
    () => true,
    Object.freeze({
      async read() {
        throw Object.assign(new Error('source still stopping'), {
          cleanupPending: true,
          cleanupHandle: nativeCleanup,
        });
      },
    }),
    () => {},
    estimate,
  );
  const provider = createManagedMemoryTransferProvider({
    maxBatchRows: 2,
    maxBatchBytes: 64,
  });
  const context = setup(provider);
  const {candidate} = candidateFor(
    context, sourceMaterial, logicalMaterial,
  );
  const events: TransferEvent[] = [];
  const coordinator = createManagedSiteTransferCoordinator(
    {}, coreFor(input, logicalMaterial, events), context.installation,
  );
  let failure: ManagedFailure | undefined;
  try { await coordinator.resolve(candidate, [input]); }
  catch (error) { failure = error as ManagedFailure; }
  assert(failure);
  assert.equal(failure.cleanupPending, true);
  assert.equal(source.status().readers, 1);
  assert.equal(executionSiteStatus(context.sourceSite).activeTransfers, 1);
  assert.equal(executionSiteStatus(context.destinationSite).activeTransfers, 0);
  assert.equal(beginExecutionSiteTeardown(context.sourceSite).teardownComplete,
    false);
  assert.equal(beginExecutionSiteTeardown(
    context.destinationSite).teardownComplete, true);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.equal(source.status().readers, 0);
  assert.equal(beginExecutionSiteTeardown(
    context.sourceSite).teardownComplete, true);
  assert.deepEqual(events.filter(([name]) => name === 'abort'), [['abort']]);
  await source.close();
});

test('Transfer authorization rejects forced loss without releasing an active source', async () => {
  for (const lost of ['sourceSite', 'destinationSite'] as const) {
    const input = {}, logicalMaterial = {}, sourceMaterial = {};
    let context: ReturnType<typeof setup>, sourcePending = true, retries = 0;
    const cleanupHandle = Object.freeze({
      status: () => Object.freeze({pending: sourcePending}),
      async retry() {
        retries++;
        sourcePending = false;
        return this.status();
      },
    });
    const provider = Object.freeze({
      estimate: () => estimate,
      async copy({authorize}: CopyOptions) {
        assert.equal(authorize!(input), true);
        revokeExecutionSite(context[lost]);
        assert.equal(authorize!(input), false);
        throw Object.assign(new Error('TransferAuthorizationRejected'), {
          code: 'TransferAuthorizationRejected',
          cleanupPending: true,
          cleanupHandle,
        });
      },
    });
    context = setup(provider);
    const {candidate} = candidateFor(
      context, sourceMaterial, logicalMaterial,
    );
    const events: TransferEvent[] = [];
    const coordinator = createManagedSiteTransferCoordinator(
      {}, coreFor(input, logicalMaterial, events), context.installation,
    );
    let failure: ManagedFailure | undefined;
    try { await coordinator.resolve(candidate, [input]); }
    catch (error) { failure = error as ManagedFailure; }
    assert.equal(failure?.code, 'TransferAuthorizationRejected');
    assert.equal(events.some(([name]) => name === 'complete'), false);
    assert.equal(failure.cleanupPending, true);
    assert.equal(executionSiteStatus(context.sourceSite).activeTransfers, 1);
    assert.equal(events.some(([name]) => name === 'abort'), false);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(retries, 1);
    assert.equal(executionSiteStatus(context.sourceSite).activeTransfers, 0);
    assert.equal(executionSiteStatus(context.destinationSite).activeTransfers, 0);
    assert.deepEqual(events.filter(([name]) => name === 'abort'), [['abort']]);
  }
});

test('Transfer commit independently rejects forced loss after provider access', async () => {
  for (const lost of ['sourceSite', 'destinationSite'] as const) {
    const input = {}, logicalMaterial = {}, sourceMaterial = {};
    let context: ReturnType<typeof setup>, closed = false;
    const provider = Object.freeze({
      estimate: () => estimate,
      async copy({authorize}: CopyOptions) {
        assert.equal(authorize!(input), true);
        revokeExecutionSite(context[lost]);
        return Object.freeze({
          material: {},
          generation: {},
          rows: 1,
          batches: 1,
          maxBatchRows: 1,
          maxBatchBytes: 64,
          bytes: 0n,
          retainedBytes: 8n,
          status: () => Object.freeze({released: closed}),
          async close() { closed = true; },
        });
      },
    });
    context = setup(provider);
    const {candidate} = candidateFor(
      context, sourceMaterial, logicalMaterial,
    );
    const events: TransferEvent[] = [];
    const coordinator = createManagedSiteTransferCoordinator(
      {}, coreFor(input, logicalMaterial, events), context.installation,
    );
    let failure: ManagedFailure | undefined;
    try { await coordinator.resolve(candidate, [input]); }
    catch (error) { failure = error as ManagedFailure; }
    assert.equal(failure?.code, 'ExecutionSiteTransferCommitRejected');
    assert.equal(events.some(([name]) => name === 'complete'), false);
    assert.equal(executionSiteStatus(context.destinationSite).holdings, 0);
    assert.equal(failure.cleanupPending, true);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(closed, true);
    assert.equal(executionSiteStatus(context.sourceSite).activeTransfers, 0);
    assert.equal(executionSiteStatus(context.destinationSite).activeTransfers, 0);
    assert.equal(executionSiteStatus(context.destinationSite).holdings, 0);
    assert.deepEqual(events.filter(([name]) => name === 'abort'), [['abort']]);
  }
});

test('Transfer authorization permits graceful teardown of admitted Sites', async () => {
  for (const stopped of ['sourceSite', 'destinationSite'] as const) {
    const input = {}, logicalMaterial = {}, sourceMaterial = {};
    let context: ReturnType<typeof setup>, closed = false;
    const provider = Object.freeze({
      estimate: () => estimate,
      async copy({authorize}: CopyOptions) {
        assert.equal(authorize!(input), true);
        beginExecutionSiteTeardown(context[stopped]);
        assert.equal(authorize!(input), true);
        return Object.freeze({
          material: {},
          generation: {},
          rows: 1,
          batches: 1,
          maxBatchRows: 1,
          maxBatchBytes: 64,
          bytes: 0n,
          retainedBytes: 8n,
          status: () => Object.freeze({released: closed}),
          async close() { closed = true; },
        });
      },
    });
    context = setup(provider);
    const {candidate} = candidateFor(
      context, sourceMaterial, logicalMaterial,
    );
    const events: TransferEvent[] = [];
    const coordinator = createManagedSiteTransferCoordinator(
      {}, coreFor(input, logicalMaterial, events), context.installation,
    );
    const result = await coordinator.resolve(candidate, [input]);
    assert.equal(result.records.length, 1);
    assert.equal(events.filter(([name]) => name === 'complete').length, 1);
    await coordinator.close();
    assert.equal(closed, true);
    assert.equal(executionSiteStatus(context.sourceSite).activeTransfers, 0);
    assert.equal(executionSiteStatus(context.destinationSite).activeTransfers, 0);
  }
});

test('forced loss during the adopted memory copy cannot publish a Transfer', async () => {
  for (const lost of ['sourceSite', 'destinationSite'] as const) {
    const input = {}, logicalMaterial = {}, sourceMaterial = {};
    let context: ReturnType<typeof setup>;
    const source = registerManagedMemoryInput(
      sourceMaterial,
      value => value === input,
      () => true,
      Object.freeze({
        async read(_file, emit) {
          await emit('{"id":1}');
          revokeExecutionSite(context[lost]);
        },
      }),
      () => {},
      estimate,
    );
    context = setup(createManagedMemoryTransferProvider({
      maxBatchRows: 1,
      maxBatchBytes: 64,
    }));
    const {candidate} = candidateFor(
      context, sourceMaterial, logicalMaterial,
    );
    const events: TransferEvent[] = [];
    const coordinator = createManagedSiteTransferCoordinator(
      {}, coreFor(input, logicalMaterial, events), context.installation,
    );
    let failure: ManagedFailure | undefined;
    try { await coordinator.resolve(candidate, [input]); }
    catch (error) { failure = error as ManagedFailure; }
    assert.equal(failure?.code, 'ManagedInputUnavailable');
    assert.equal(events.some(([name]) => name === 'complete'), false);
    assert.equal(executionSiteStatus(context.destinationSite).holdings, 0);
    assert.equal(executionSiteStatus(context.sourceSite).activeTransfers, 0);
    assert.equal(executionSiteStatus(context.destinationSite).activeTransfers, 0);
    assert.equal(executionSiteStatus(context.destinationSite).holdings, 0);
    assert.deepEqual(events.filter(([name]) => name === 'abort'), [['abort']]);
    await source.close();
  }
});

test('graceful teardown permits admitted Transfer and committed copy survives source loss', async () => {
  const input = {}, logicalMaterial = {}, sourceMaterial = {};
  let context: ReturnType<typeof setup>;
  const source = registerManagedMemoryInput(
    sourceMaterial,
    value => value === input,
    () => true,
    Object.freeze({
      async read(_file, emit) {
        await emit('{"id":1}');
        beginExecutionSiteTeardown(context.sourceSite);
      },
    }),
    () => {},
    estimate,
  );
  context = setup(createManagedMemoryTransferProvider({
    maxBatchRows: 1,
    maxBatchBytes: 64,
  }));
  const {candidate} = candidateFor(
    context, sourceMaterial, logicalMaterial,
  );
  const events: TransferEvent[] = [];
  const coordinator = createManagedSiteTransferCoordinator(
    {}, coreFor(input, logicalMaterial, events), context.installation,
  );
  const first = await coordinator.resolve(candidate, [input]);
  assert.equal(first.records.length, 1);
  assert.equal(events.filter(([name]) => name === 'complete').length, 1);
  revokeExecutionSite(context.sourceSite);
  const second = await coordinator.resolve(candidate, [input]);
  assert.equal(second.materials[0], first.materials[0]);
  assert.equal(second.records[0].transferAttempt,
    first.records[0].transferAttempt);
  await coordinator.close();
  assert.equal(executionSiteStatus(context.destinationSite).holdings, 0);
  await source.close();
});

test('destination-generation failure does not invalidate a trusted source', async () => {
  const input = {}, logicalMaterial = {}, sourceMaterial = {};
  let copies = 0;
  const provider = Object.freeze({
    estimate: () => estimate,
    async copy() {
      copies++;
      throw Object.assign(new Error('destination failed'), {
        code: 'DestinationGenerationFailed',
      });
    },
  });
  const context = setup(provider);
  const {candidate} = candidateFor(
    context, sourceMaterial, logicalMaterial,
  );
  const events: TransferEvent[] = [];
  const coordinator = createManagedSiteTransferCoordinator(
    {}, coreFor(input, logicalMaterial, events), context.installation,
  );
  await assert.rejects(coordinator.resolve(candidate, [input]), {
    code: 'DestinationGenerationFailed',
  });
  assert.equal(copies, 1);
  assert.equal(executionSiteStatus(context.sourceSite).activeTransfers, 0);
  assert.equal(executionSiteStatus(context.destinationSite).activeTransfers, 0);
  assert.deepEqual(events.filter(([name]) => name === 'abort'), [['abort']]);
});

test('a Transfer cannot relabel the source material or generation', async () => {
  for (const reuse of ['material', 'generation']) {
    const input = {}, logicalMaterial = {}, sourceMaterial = {};
    const sourceGeneration = {};
    const provider = Object.freeze({
      estimate: () => estimate,
      async copy() {
        return Object.freeze({
          material: reuse === 'material' ? sourceMaterial : {},
          generation: reuse === 'generation' ? sourceGeneration : {},
          rows: 0,
          batches: 0,
          maxBatchRows: 1,
          maxBatchBytes: 64,
          bytes: 0n,
          retainedBytes: 0n,
          status: () => Object.freeze({released: false}),
          close() {},
        });
      },
    });
    const context = setup(provider);
    const {candidate} = candidateFor(
      context, sourceMaterial, logicalMaterial, sourceGeneration,
    );
    const events: TransferEvent[] = [];
    const coordinator = createManagedSiteTransferCoordinator(
      {}, coreFor(input, logicalMaterial, events), context.installation,
    );
    let failure: ManagedFailure | undefined;
    try { await coordinator.resolve(candidate, [input]); }
    catch (error) { failure = error as ManagedFailure; }
    assert.equal(failure?.code, 'InvalidTransferDestination');
    assert.equal(failure.cleanupPending, true);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.deepEqual(events.filter(([name]) => name === 'abort'), [['abort']]);
    assert.equal(beginExecutionSiteTeardown(
      context.sourceSite).teardownComplete, true);
    assert.equal(beginExecutionSiteTeardown(
      context.destinationSite).teardownComplete, true);
  }
});

test('failure after Transfer commit releases the receipt instead of aborting it', async () => {
  const input = {}, logicalMaterial = {}, sourceMaterial = {};
  let closes = 0;
  const provider = Object.freeze({
    estimate: () => estimate,
    async copy({authorize, charge}: CopyOptions) {
      assert.equal(authorize!(input), true);
      charge!(3n);
      return Object.freeze({
        material: {},
        generation: {},
        rows: 1,
        batches: 1,
        maxBatchRows: 1,
        maxBatchBytes: 64,
        bytes: 3n,
        retainedBytes: 8n,
        status: () => Object.freeze({released: closes === 1}),
        async close() { closes++; },
      });
    },
  });
  const context = setup(provider);
  const {candidate} = candidateFor(
    context, sourceMaterial, logicalMaterial,
  );
  const events: TransferEvent[] = [];
  const base = coreFor(input, logicalMaterial, events);
  const core = Object.freeze({
    ...base,
    transferReceipt() { throw new Error('receipt transport failed'); },
  });
  const coordinator = createManagedSiteTransferCoordinator(
    {}, core, context.installation,
  );
  let failure: ManagedFailure | undefined;
  try { await coordinator.resolve(candidate, [input]); }
  catch (error) { failure = error as ManagedFailure; }
  assert(failure);
  assert.equal(failure.cleanupPending, true);
  assert.equal(beginExecutionSiteTeardown(
    context.sourceSite).teardownComplete, true);
  assert.equal(beginExecutionSiteTeardown(
    context.destinationSite).teardownComplete, false,
  );
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.equal(closes, 1);
  assert.equal(executionSiteStatus(context.destinationSite).teardownComplete,
    true);
  assert.equal(events.filter(([name]) => name === 'release').length, 1);
  assert.equal(events.filter(([name]) => name === 'abort').length, 0);
});

test('one-sided destination cleanup retries without retaining the source Site', async () => {
  const input = {}, logicalMaterial = {}, sourceMaterial = {};
  let closes = 0, cleanupRetries = 0, cleanupPending = true;
  const destinationMaterial = {};
  const cleanupHandle = Object.freeze({
    status: () => Object.freeze({pending: cleanupPending}),
    async retry() {
      cleanupRetries++;
      cleanupPending = false;
      return this.status();
    },
  });
  const provider = Object.freeze({
    estimate: () => estimate,
    async copy({authorize, charge}: CopyOptions) {
      assert.equal(authorize!(input), true);
      charge!(3n);
      return Object.freeze({
        material: destinationMaterial,
        generation: {},
        rows: 1,
        batches: 1,
        maxBatchRows: 1,
        maxBatchBytes: 64,
        bytes: 3n,
        retainedBytes: 8n,
        status: () => Object.freeze({released: !cleanupPending}),
        async close() {
          closes++;
          throw Object.assign(new Error('destination cleanup failed'), {
            cleanupPending: true,
            cleanupHandle,
          });
        },
      });
    },
  });
  const context = setup(provider);
  const {candidate} = candidateFor(
    context, sourceMaterial, logicalMaterial,
  );
  const events: TransferEvent[] = [];
  const coordinator = createManagedSiteTransferCoordinator(
    {}, coreFor(input, logicalMaterial, events), context.installation,
  );
  const first = await coordinator.resolve(candidate, [input]);
  const second = await coordinator.resolve(candidate, [input]);
  assert.equal(first.materials[0], destinationMaterial);
  assert.equal(second.materials[0], destinationMaterial);
  assert.equal(first.records[0].transferAttempt,
    second.records[0].transferAttempt,
    'a completed destination generation may be shared');
  assert.equal(events.filter(([name]) => name === 'begin').length, 1);
  assert.equal(beginExecutionSiteTeardown(context.sourceSite).teardownComplete,
    true, 'the Transfer source pin ended when copying stopped');
  assert.equal(beginExecutionSiteTeardown(
    context.destinationSite).teardownComplete, false);
  let failure: ManagedFailure | undefined;
  try { await coordinator.close(); }
  catch (error) { failure = error as ManagedFailure; }
  assert(failure);
  assert.equal(failure.cleanupPending, true);
  assert.equal(executionSiteStatus(context.sourceSite).teardownComplete, true);
  assert.equal(executionSiteStatus(context.destinationSite).teardownComplete,
    false);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.equal(closes, 1,
    'cleanup recovery must not guess that close itself is retryable');
  assert.equal(cleanupRetries, 1);
  assert.equal(executionSiteStatus(context.destinationSite).teardownComplete,
    true);
  assert.equal(events.filter(([name]) => name === 'release').length, 1);
});

for (const release of ['close', 'releaseSource']) {
  test(`Transfer ${release} keeps initial diagnostics and a bounded retry tail until its original destination stops`, async () => {
    const input = {}, logical = {}, sourceMaterial = {}, destinationMaterial = {};
    const original = Object.freeze(Object.assign(new Error('original destination close failure'), {
      cleanupPending: true,
      cleanupHandle: Object.freeze({
        status: () => Object.freeze({pending}),
        async retry() {
          retries++;
          if (!allow) throw new Error('original pending destination retry ' + retries);
          pending = false;
          return this.status();
        },
      }),
    }));
    let pending = true, allow = false, retries = 0, closes = 0;
    const provider = Object.freeze({estimate: () => estimate, async copy({authorize, charge}: CopyOptions) {
      assert.equal(authorize!(input), true); charge!(3n);
      return Object.freeze({material: destinationMaterial, generation: {}, rows: 1, batches: 1,
        maxBatchRows: 1, maxBatchBytes: 64, bytes: 3n, retainedBytes: 8n,
        status: () => Object.freeze({released: !pending}),
        async close() {closes++; throw original;}});
    }});
    const context = setup(provider), {candidate, occurrence} = candidateFor(context, sourceMaterial, logical);
    const events: TransferEvent[] = [], coordinator = createManagedSiteTransferCoordinator({}, coreFor(input, logical, events), context.installation);
    await coordinator.resolve(candidate, [input]);
    let failure: ManagedFailure | undefined;
    try {await (release === 'close' ? coordinator.close() : coordinator.releaseSource(occurrence));}
    catch (error) {failure = error as ManagedFailure;}
    assert(failure);
    const initial = failure.cleanupHandle.status();
    assert.deepEqual(initial.errors, [original]);
    for (let index = 0; index < 4; index++) {
      const status = await failure.cleanupHandle.retry();
      assert.equal(status.pending, true); assert.equal(pending, true);
      assert.deepEqual(status.errors, index === 0 ? [original, original] : [original, original, original]);
      assert.deepEqual(initial.errors, [original]);
      assert.equal(closes, 1);
      assert.equal(executionSiteStatus(context.destinationSite).teardownComplete, false);
      assert.equal(events.filter(([name]) => name === 'release').length, 0);
    }
    allow = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(closes, 1); assert.equal(retries, 5);
    assert.equal(events.filter(([name]) => name === 'release').length, 1);
    assert.equal(beginExecutionSiteTeardown(context.destinationSite).teardownComplete, true);
  });
}

test('destination cleanup without an explicit recovery handle is never retried', async () => {
  const input = {}, logicalMaterial = {}, sourceMaterial = {};
  let closes = 0;
  const provider = Object.freeze({
    estimate: () => estimate,
    async copy({authorize}: CopyOptions) {
      assert.equal(authorize!(input), true);
      return Object.freeze({
        material: {},
        generation: {},
        rows: 1,
        batches: 1,
        maxBatchRows: 1,
        maxBatchBytes: 64,
        bytes: 0n,
        retainedBytes: 8n,
        status: () => Object.freeze({released: false}),
        close() {
          closes++;
          throw new Error('no retry contract');
        },
      });
    },
  });
  const context = setup(provider);
  const {candidate} = candidateFor(
    context, sourceMaterial, logicalMaterial,
  );
  const coordinator = createManagedSiteTransferCoordinator(
    {}, coreFor(input, logicalMaterial), context.installation,
  );
  await coordinator.resolve(candidate, [input]);
  let failure: ManagedFailure | undefined;
  try { await coordinator.close(); }
  catch (error) { failure = error as ManagedFailure; }
  assert(failure);
  assert.equal(failure.cleanupPending, true);
  assert.equal((await failure.cleanupHandle.retry()).pending, true);
  assert.equal((await failure.cleanupHandle.retry()).pending, true);
  assert.equal(closes, 1);
  assert.equal(beginExecutionSiteTeardown(
    context.sourceSite).teardownComplete, true);
  assert.equal(beginExecutionSiteTeardown(
    context.destinationSite).teardownComplete, false);
});

// Transfer boundary: the Host gate decides the recipient Site before any
// copy, run-ledger transfer or Site transfer operation starts.
async function transferUnderAuthorization(authorization: Authorization) {
  const input = {}, logicalMaterial = {}, sourceMaterial = {};
  const source = registerManagedMemoryInput(
    sourceMaterial,
    value => value === input,
    () => true,
    Object.freeze({async read(_file, emit) { await emit('{"id":1}'); }}),
    () => {},
    estimate,
  );
  const provider = createManagedMemoryTransferProvider({
    maxBatchRows: 1,
    maxBatchBytes: 64,
  });
  let copies = 0;
  const context = setup(Object.freeze({
    ...provider,
    copy(options: CopyOptions) { copies++; return provider.copy(options); },
  }));
  const {candidate} = candidateFor(context, sourceMaterial, logicalMaterial);
  const events: TransferEvent[] = [];
  const coordinator = createManagedSiteTransferCoordinator(
    {}, coreFor(input, logicalMaterial, events), context.installation,
    {authorization, subjectCid: transferSubjectCid},
  );
  let error: AuthorizationFailure | undefined;
  try { await coordinator.resolve(candidate, [input]); }
  catch (reason) { error = reason as AuthorizationFailure; }
  await coordinator.close();
  await source.close();
  return {
    copies,
    begins: events.filter(event => event[0] === 'begin').length,
    error,
  };
}

const transferSubjectCid = `sha256:${'5'.repeat(64)}`;
const transferEntries = (outcome: Parameters<AuthorizationFixture['accountEntry']>[1]) => [accountEntry('recipient', outcome, {
  connection: 'destination', operation: 'write',
})];

test('transfer to a protected recipient needs a dispatch decision first',
  async () => {
    await loadAuthorizationFixture();
    let hostCalls = 0;
    const counting = (decide: TestDecide): TestDecide => view => {
      hostCalls++; return decide(view);
    };
    const permit: TestDecide = view => ({decision: 'permit', subject: view.subject,
      authority: 'reviewer'});
    const allowed = await fixtureAuthorization(transferEntries('allow'), {
      protectedSites: ['destination'],
      decide: counting(permit), answeringAuthorities: ['reviewer'],
    });
    const allow = await transferUnderAuthorization(allowed);
    assert.equal(allow.error, undefined);
    assert.equal(allow.copies, 1);
    assert.equal(allow.begins, 1);
    assert.equal(hostCalls, 0);
    assert.equal(allowed.counters().checkpointsPersisted, 0);

    const refusalCases: readonly (readonly [string, ReturnType<typeof transferEntries>, TestDecide | undefined, string])[] = [
      ['explicit deny', transferEntries('deny'), undefined,
        'ExecutionAuthorizationDenied'],
      ['no-match deny', [], undefined, 'ExecutionAuthorizationDenied'],
      ['reject', transferEntries('delegate'), view => ({decision: 'reject',
        subject: view.subject, authority: 'reviewer'}),
      'ExecutionAuthorizationDenied'],
      ['throw', transferEntries('delegate'), () => {
        throw new Error('DecisionServiceDown');
      }, 'ExecutionAuthorizationDecisionFailed'],
      ['defer without journal', transferEntries('delegate'), view => ({
        decision: 'defer', subject: view.subject,
      }), 'ExecutionAuthorizationDeferralUnsupported'],
    ];
    for (const [label, entries, decide, code] of refusalCases) {
      const before: number = hostCalls;
      const gate = await fixtureAuthorization(entries, {
        protectedSites: ['destination'],
        decide: decide === undefined ? undefined : counting(decide),
        answeringAuthorities: ['reviewer'],
      });
      const refused = await transferUnderAuthorization(gate);
      assert.equal(refused.error?.code, code, label);
      assert.equal(refused.copies, 0, label);
      assert.equal(refused.begins, 0, label);
      assert.equal(hostCalls - before, decide === undefined ? 0 : 1, label);
    }

    const delegated = await fixtureAuthorization(transferEntries('delegate'), {
      protectedSites: ['destination'],
      decide: counting(permit), answeringAuthorities: ['reviewer'],
    });
    const before = hostCalls;
    const permitted = await transferUnderAuthorization(delegated);
    assert.equal(permitted.error, undefined);
    assert.equal(permitted.copies, 1);
    assert.equal(hostCalls - before, 1);
  });

test('a deferred transfer decision persists its Checkpoint and copies nothing',
  async t => {
    await loadAuthorizationFixture();
    const root = await mkdtemp(join(tmpdir(), 'actql-transfer-deferral-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const deferral = await sqliteDeferral(root);
    t.after(() => deferral.journal.close());
    const gate = await fixtureAuthorization(transferEntries('delegate'), {
      protectedSites: ['destination'],
      decide: view => ({decision: 'defer', subject: view.subject}),
      answeringAuthorities: ['reviewer'],
      deferral,
    });
    const waiting = await transferUnderAuthorization(gate);
    assert.equal(waiting.error?.code, 'ExecutionAuthorizationWaiting');
    assert.equal(waiting.copies, 0);
    assert.equal(waiting.begins, 0);
    const [pending] = deferral.journal.listPending();
    assert.equal(pending.kind, 'data_egress');
    assert.equal(pending.checkpointCid,
      waiting.error!.authorization.checkpoint!.checkpointCid);
    // The egress Checkpoint requires the transfer's sealed subject artifact;
    // the exact decision subject is a separate stored binding.
    assert.match(waiting.error!.authorization.subjectCid!,
      /^sha256:[0-9a-f]{64}$/);
    assert.equal(pending.requiredArtifact.cid,
      waiting.error!.authorization.subjectCid!);
    assert.equal(pending.decisionSubjectCid,
      waiting.error!.authorization.checkpoint!.decisionSubjectCid);
  });

test('in-process transfer between unprotected Sites is covered', async () => {
  await loadAuthorizationFixture();
  let hostCalls = 0;
  // An account with no matching entry: any evaluation would deny.
  const gate = await fixtureAuthorization([], {
    decide: () => { hostCalls++; }, answeringAuthorities: ['reviewer'],
  });
  const covered = await transferUnderAuthorization(gate);
  assert.equal(covered.error, undefined);
  assert.equal(covered.copies, 1);
  assert.equal(gate.counters().evaluations, 0);
  assert.equal(gate.counters().coveredOperations, 1);
  assert.equal(hostCalls, 0);
});

for (const releaseFails of [false, true]) {
  test(`completion refusal releases the Site holding${releaseFails ? ' after a failed release' : ' acquired before the receipt'}`, async () => {
    const input = {}, logicalMaterial = {}, sourceMaterial = {};
    let closed = false;
    let releaseCalls = 0;
    const releaseFailure = new Error('Site holding release failed');
    const control = {
      ...siteControl,
      releaseHolding(value: Parameters<typeof siteControl.releaseHolding>[0]) {
        releaseCalls++;
        if (releaseFails && releaseCalls === 1) throw releaseFailure;
        return siteControl.releaseHolding(value);
      },
    };
    const context = setup({
      estimate: () => estimate,
      async copy() {
        return {
          material: {}, generation: {}, rows: 1, batches: 1,
          maxBatchRows: 1, maxBatchBytes: 64, bytes: 0n, retainedBytes: 8n,
          status: () => ({released: closed}),
          async close() { closed = true; },
        };
      },
    }, undefined, undefined, control);
    const {candidate} = candidateFor(context, sourceMaterial, logicalMaterial);
    const events: TransferEvent[] = [];
    const failure = Object.assign(new Error('source output revoked'), {code: 'MissingOutput'});
    const core = {
      ...coreFor(input, logicalMaterial, events),
      transferComplete() { throw failure; },
    };
    const coordinator = createManagedSiteTransferCoordinator({}, core, context.installation);
    const error = await coordinator.resolve(candidate, [input]).catch((value: unknown) => value) as ManagedFailure;
    assert.equal(error.primaryFailure, failure);
    assert.equal(error.cleanupPending, true);
    assert.equal(executionSiteStatus(context.destinationSite).holdings, 1);
    beginExecutionSiteTeardown(context.destinationSite);
    assert.equal(executionSiteStatus(context.destinationSite).teardownComplete, false);
    if (releaseFails) {
      const pending = await error.cleanupHandle.retry();
      assert.equal(pending.pending, true);
      assert(pending.errors.includes(releaseFailure));
      assert.equal(executionSiteStatus(context.destinationSite).holdings, 1);
      assert.equal(executionSiteStatus(context.destinationSite).teardownComplete, false);
    }
    assert.equal((await error.cleanupHandle.retry()).pending, false);
    assert.equal(closed, true);
    assert.equal(events.filter(([name]) => name === 'abort').length, 1);
    assert.equal(events.some(([name]) => name === 'release'), false);
    assert.equal(executionSiteStatus(context.sourceSite).activeTransfers, 0);
    assert.equal(executionSiteStatus(context.destinationSite).activeTransfers, 0);
    assert.equal(executionSiteStatus(context.destinationSite).holdings, 0);
    assert.equal(executionSiteStatus(context.destinationSite).heldBytes, 0n);
    assert.equal(executionSiteStatus(context.destinationSite).cleanupResponsibilities, 0);
    assert.equal(executionSiteStatus(context.destinationSite).reservedRetentionBytes, 0n);
    assert.equal(executionSiteStatus(context.destinationSite).reservedExecutionBytes, 0n);
    assert.equal(executionSiteStatus(context.destinationSite).teardownComplete, true);
    assert.equal((await error.cleanupHandle.retry()).pending, false);
    assert.equal(events.filter(([name]) => name === 'abort').length, 1);
    assert.equal(releaseCalls, releaseFails ? 2 : 1);
  });
}
