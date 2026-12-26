import assert from 'node:assert/strict';
import {createClientDispatchCleanup} from './client-dispatch-cleanup.mjs';
import test from 'node:test';
import * as core from '../host-common/ledger-usage.mjs';

function dispatchCleanup(values: readonly bigint[]) {
  const setup = {}, entry = {ref: {runDefinitionCid: 'original'}, pendingSetup: setup};
  const calls: string[] = [];
  const unusedJournalPort = () => assert.fail('no request journal operation in this component');
  const moon = {strategyHostStop(actual: unknown) {assert.equal(actual, setup); calls.push('stop');},
    strategyHostCloseOutputs(actual: unknown) {assert.equal(actual, setup); calls.push('outputs');},
    strategyHostUsage(actual: unknown) {assert.equal(actual, setup); calls.push('usage'); return values;}};
  const {settleCleanup} = createClientDispatchCleanup({
    moon: {...moon, strategyHostRun() {assert.fail('no isolated preparation in this component');},
      clientProgramIssueControlledUnpublishedRunState() {assert.fail('no terminal state in this component');},
      clientRequestAdmitRecord: unusedJournalPort, clientRequestAuthorityScopeCid: unusedJournalPort,
      clientRequestCallerId: unusedJournalPort, clientRequestScopeCid: unusedJournalPort,
      clientRequestIntentCid: unusedJournalPort, clientRequestProgramCid: unusedJournalPort,
      clientRequestParametersCid: unusedJournalPort, clientRequestInputCid: unusedJournalPort,
      clientRunControlObservation: unusedJournalPort},
    control: {runDefinitionRunId() {assert.fail('no run definition in this component');},
      admit() {assert.fail('no run definition admission in this component');}},
    now() {assert.fail('no terminal timestamp in this component');},
    entries: new Map(),
    keyOf: (ref: typeof entry.ref) => ref.runDefinitionCid,
    journal: {markPreDispatchFailure() {assert.fail('no dispatch failure in this component');},
      lookupRunDefinition() {assert.fail('no run lookup in this component');},
      publishRunState() {assert.fail('no terminal publication in this component');}},
    async observeStop() {assert.fail('no physical stop observation in this component');},
    resourceUsage() {assert.fail('no diagnostic usage in this component');},
    diagnostic() {assert.fail('no cleanup observer in this component');},
  });
  return {entry, calls, cleanup: () => settleCleanup(entry)};
}

test('actual dispatch cleanup retains zero-byte reserved attempts and holdings', async () => {
  for (const index of [2, 3]) {
    const values = Array(13).fill(0n); values[index] = 1n;
    const f = dispatchCleanup(values);
    await assert.rejects(f.cleanup(), {message: 'ClientDispatchCleanupPending'});
    assert(f.entry.pendingSetup);
    values[index] = 0n;
    await f.cleanup();
    assert.equal(f.entry.pendingSetup, undefined);
  }
});

test('actual dispatch cleanup ignores only the original spent counters', async () => {
  const f = dispatchCleanup([7n, 3n, 0n, 0n, 0n, 0n, 83n, 0n, 0n, 0n, 0n, 0n, 211n]);
  await f.cleanup();
  assert.equal(f.entry.pendingSetup, undefined);
  assert.deepEqual(f.calls, ['stop', 'outputs', 'usage']);
});
