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
