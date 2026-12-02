// Test Connector transport for the independent numeric implementation. The
// asynchronous port represents pending work/stop acknowledgement, not a proof
// of numeric correctness. Owned completion is checked by the real MoonBit code.
import type {withScopedStrategy} from '../host-common/scoped-strategy.mjs';

type Registration = Parameters<typeof withScopedStrategy>[2][number]['registration'];
type ProbePort = Readonly<{wait(phase: 'reserved' | 'computed'): Promise<void>; stop(): Promise<void>}>;
export type ProbeOperations = Readonly<{
  beginAsyncProbe(setup: unknown, task: unknown): unknown;
  executeAsyncProbe(work: unknown): unknown;
  settleAsyncProbe(work: unknown): unknown;
  completeAsyncProbe(work: unknown): unknown;
  closeAsyncProbe(work: unknown): unknown;
}>;
type PendingCleanup = Readonly<{status(): {pending: boolean}; retry(): Promise<void>}>;
export function numericProbeContribution(moon: {strategyModule_reference_compute_Registration(setup: unknown): Registration},
  operations: ProbeOperations, setup: unknown, checked: (result: unknown) => unknown, port: ProbePort) {
  return Object.freeze({
    registration: moon.strategyModule_reference_compute_Registration(setup),
    async run(task: unknown, signal?: AbortSignal) {
      signal?.throwIfAborted();
      const work = checked(operations.beginAsyncProbe(setup,task));
      let settled = false;
      const stop = async () => {
        await port.stop();
        checked(operations.settleAsyncProbe(work));
        settled = true;
      };
      try {
        await port.wait('reserved');
        signal?.throwIfAborted();
        checked(operations.executeAsyncProbe(work));
        await port.wait('computed');
        signal?.throwIfAborted();
        await stop();
        checked(operations.completeAsyncProbe(work));
        return {
          diagnostic:{realization:'asynchronous-numeric-probe'},
          close() { operations.closeAsyncProbe(work); },
        };
      } catch (cause) {
        operations.closeAsyncProbe(work);
        // Cancelling the owner is not evidence that asynchronous work stopped.
        const error: Error & {cleanupHandle?: PendingCleanup} = new Error('Numeric probe stopped without completion', {cause});
        if (!settled) error.cleanupHandle = Object.freeze({
          status: () => ({pending:!settled}),
          retry: async () => { if (!settled) await stop(); },
        });
        throw error;
      }
    },
  });
}
