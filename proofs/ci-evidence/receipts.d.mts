import type {Action} from './actions.mjs';
import type {actionInputs} from './inputs.mjs';
export {mutationIds} from './mutation-inventory.mjs';

type ReceiptOrigin = {repository: string; repositoryId: number; workflowId: number; workflowPath: string;
  testedRevision: string; runHeadRevision: string; runId: number; runAttempt: number;
  jobId: number; event: string; branch: string};
export function sealReceipt({origin, action, inputs, output, status, milliseconds}: {
  origin: ReceiptOrigin; action: Action; inputs: ReturnType<typeof actionInputs>; output: string;
  status: number; milliseconds: number}): {origin: ReceiptOrigin; action: Action;
    inputs: ReturnType<typeof actionInputs>; execution: {units: number; milliseconds: number}};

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
export function observationUnits(action: Pick<Action, 'id' | 'command' | 'minimumUnits'>,
  output: string, status: number | null): number;
