import assert from 'node:assert/strict';
import type {ChildProcess} from 'node:child_process';

type ResidentProcess = {
  child: Pick<ChildProcess, 'kill'>;
  exited: Promise<[number | null, NodeJS.Signals | null]>;
};

// The irreconcilable-allocation fixture deliberately retains durable debt.
// Recreate only its owned observer process abruptly: graceful close cannot
// acknowledge that debt, and process death is never a resource cleanup ACK.
export async function crashResidentReconciliationObserver(site: ResidentProcess) {
  assert.equal(site.child.kill('SIGKILL'), true,
    'the original reconciliation observer must still be live');
  const [code, signal] = await site.exited;
  assert.equal(code, null);
  assert.equal(signal, 'SIGKILL');
}

// These are process-exit observations only. The original controls still own
// their graceful shutdown; a stalled control remains watchdog failure.
export async function stopConcurrentResidentControls(left: ResidentProcess, right: ResidentProcess, residentPhase: (phase: string) => void) {
  residentPhase('concurrent-controls-stop-enter');
  left.child.kill('SIGTERM');
  right.child.kill('SIGTERM');
  await Promise.all([
    left.exited.then(() => residentPhase('concurrent-left-exit-return')),
    right.exited.then(() => residentPhase('concurrent-right-exit-return')),
  ]);
  residentPhase('concurrent-controls-stop-return');
}

// Attribute existing preparation work separately from fixture and execution time.
// These closed phase labels contain no paths, case values or private failure data.
export function timedResidentPreparation<Value>(phase: string, prepare: () => Value) {
  const started = performance.now(); let succeeded = false;
  try { const original = prepare(); succeeded = true; return original; }
  finally {
    try {
      console.error('ACTQL_NATIVE_CI_PHASE ' + JSON.stringify({scope: 'resident-preparation',
        phase, milliseconds: Math.round(performance.now() - started), succeeded}));
    } catch { /* Timing output cannot replace the original return or failure. */ }
  }
}
