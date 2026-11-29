// Conformance spy, not execution authority. Actual permission and reservation
// are still enforced by the product Core and the Connector's owned attempt.
type Phase = 'idle' | 'checking' | 'lowering' | 'checking-lowering-installation' |
  'planning' | 'execution' | 'cleanup';
type Operation = 'acquire' | 'store' | 'transfer' | 'provision' | 'execute' | 'cleanup';
type Call = {phase: Phase; kind: Operation};
type Violation = Call & {admitted: boolean};

export function phaseAudit() {
  let phase: Phase = 'idle';
  const calls: Call[] = [], violations: Violation[] = [];
  return Object.freeze({
    calls, violations,
    during<Result>(next: Phase, operation: () => Result): Result {
      const previous = phase;
      phase = next;
      try {
        const value = operation();
        const pending = value as Result & {then?: unknown; finally(cleanup: () => void): Result};
        if (pending && typeof pending.then === 'function') {
          return pending.finally(() => { phase = previous; });
        }
        phase = previous;
        return value;
      } catch (error) { phase = previous; throw error; }
    },
    perform<Result>(kind: Operation, admitted: boolean, operation: () => Result): Result {
      const permitted = kind === 'cleanup' ? phase === 'cleanup' : phase === 'execution';
      if (!permitted || !admitted) {
        violations.push({phase,kind,admitted});
        throw new Error('UnpermittedPhaseIO');
      }
      calls.push({phase,kind});
      return operation();
    },
  });
}
