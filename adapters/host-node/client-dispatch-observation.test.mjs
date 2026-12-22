import {createClientDispatchCleanup,
  retainDispatchPreparationHost, releaseDispatchPreparationHost}
  from './client-dispatch-cleanup.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';

test('required dispatch preparation never skips a missing or legacy None borrow', () => {
  for (const mode of ['missing', 'legacy-none']) {
    const moon = mode === 'missing' ? {} : {
      clientProgramInstalledManagedPreparationBorrow: () => ({$tag: 1, _0: undefined}),
      clientProgramPreparationBorrowRead: () => assert.fail('No holder to read'),
      clientProgramPreparationBorrowReturn: () => assert.fail('No holder to return'),
    };
    assert.throws(() => retainDispatchPreparationHost({}, moon, {}, {}, {}, true),
      /PreparationHostCustodyUnavailable/u);
  }
});

test('required preparation borrow keeps exact originals and returns a foreign holder through the original helper', () => {
  const prepared = {}, request = {}, run = {}, holder = {};
  for (const foreign of [false, true]) {
    let returns = 0;
    const moon = {
      clientProgramInstalledManagedPreparationBorrow(actualRun, actualPrepared, actualRequest) {
        assert.strictEqual(this, moon); assert.strictEqual(actualRun, run);
        assert.strictEqual(actualPrepared, prepared); assert.strictEqual(actualRequest, request);
        return {$tag: 1, _0: holder};
      },
      clientProgramPreparationBorrowRead(actual) {assert.strictEqual(this, moon); assert.strictEqual(actual, holder);
        return foreign ? {} : prepared;},
      clientProgramPreparationBorrowReturn(actual) {assert.strictEqual(this, moon); assert.strictEqual(actual, holder);
        returns++; return {$tag: 1, _0: undefined};},
    };
    const entry = {};
    if (foreign) {
      assert.throws(() => retainDispatchPreparationHost(entry, moon, run, prepared, request, true), /ForeignPreparationHostCustody/u);
      assert.equal(returns, 1); assert.equal(entry.preparationHostBorrow, undefined);
    } else {
      retainDispatchPreparationHost(entry, moon, run, prepared, request, true);
      assert.strictEqual(entry.preparationHostBorrow, holder); assert.equal(returns, 0);
      releaseDispatchPreparationHost(entry); releaseDispatchPreparationHost(entry);
      assert.equal(returns, 1); assert.equal(entry.preparationHostBorrow, undefined);
    }
  }
});

test('Source stop refuses a replaced dispatch without using the prework stop observer', async () => {
  const ref = {runDefinitionCid: 'source-stop-original'};
  const keyOf = value => value.runDefinitionCid;
  let sourceStops = 0, preworkStops = 0;
  const entry = {ref, stopObservationPending: true,
    async observeSettledExecution() { assert.fail('No execution receipt was issued'); },
    async observeSourceStop(current) {
      assert.equal(current(), true);
      sourceStops++;
    },
    async observeStoppedBeforeWork() { preworkStops++; }};
  const entries = new Map([[keyOf(ref), {...entry}]]);
  const {settleCleanup} = createClientDispatchCleanup({entries, keyOf});
  await assert.rejects(settleCleanup(entry), {message: 'ClientRunStopCleanupOriginalUnavailable'});
  assert.equal(entry.stopObservationPending, true);
  assert.equal(sourceStops, 0);
  assert.equal(preworkStops, 0);
  entries.set(keyOf(ref), entry);
  await settleCleanup(entry);
  assert.equal(entry.stopObserved, true);
  assert.equal(sourceStops, 1);
  assert.equal(preworkStops, 0);
});

test('dispatch final usage observes the same ledger only after original preparation retirement', () => {
  const entries = new Map(), events = [], ledger = {retained: 7}, ref = {runDefinitionCid: 'original-retirement'};
  const keyOf = value => value.runDefinitionCid;
  const {retire} = createClientDispatchCleanup({entries, keyOf,
    diagnostic: (name, detail) => events.push({name, detail}),
    resourceUsage(value) {
      assert.equal(value, ledger); return {reservedRetentionBytes: String(value.retained)};
    }});
  let attempts = 0, allow = false;
  const entry = {ref, acquisitionLedger: ledger, settled: true, finishPending: true,
    retirePreparation() {attempts++; if (!allow) throw new Error('OriginalPreparationPending'); ledger.retained = 0;}};
  entries.set(ref.runDefinitionCid, entry);
  retire(entry); assert.equal(attempts, 0); assert.equal(events.length, 0);
  entry.finishPending = false; retire(entry);
  assert.equal(attempts, 1); assert.equal(entries.get(ref.runDefinitionCid), entry);
  assert.equal(events.length, 0, 'failed original retirement cannot publish final-zero usage');
  allow = true; retire(entry);
  assert.equal(attempts, 2); assert.equal(entries.has(ref.runDefinitionCid), false);
  assert.deepEqual(events, [{name: 'dispatch_cleanup_completed', detail: {ref,
    resourceUsage: {reservedRetentionBytes: '0'}}}]);
  retire(entry); assert.equal(events.length, 1, 'same original retirement reports once');
  for (const failureAt of ['usage', 'observer']) {
    const retained = new Map(), selected = {ref, acquisitionLedger: ledger, settled: true};
    retained.set(ref.runDefinitionCid, selected);
    const {retire: observeRetirement} = createClientDispatchCleanup({entries: retained, keyOf,
      diagnostic() {throw new Error('ObserverUnavailable');},
      resourceUsage() {
        if (failureAt === 'usage') throw new Error('ObservationUnavailable');
        return {reservedRetentionBytes: '0'};
      }});
    assert.doesNotThrow(() => observeRetirement(selected));
    assert.equal(retained.size, 0, 'optional diagnostic failure cannot resurrect original custody');
    assert.doesNotThrow(() => observeRetirement(selected));
  }
});
