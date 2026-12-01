import type {Action} from './actions.mjs';

// The original JS parser validates the complete receipt. These consumers lend
// only its action, origin, input and execution fields to cost correspondence.
export interface CostReceipt {
  readonly action: Action;
  readonly origin: {readonly testedRevision: string; readonly runId: number; readonly runAttempt: number};
  readonly inputs: {readonly key: string};
  readonly execution: {readonly units: number; readonly milliseconds: number};
}
export function canonicalReceipt(receipt: unknown): Buffer;
export function parseReceipt(bytes: Buffer): CostReceipt;
