import type {CapacityPart} from './parts.mjs';
import type {ExecutionTarget} from '../fixture.mjs';

export function validateCapacityPart(report: CapacityPart, current: CapacityPart['source'],
  targets: readonly ExecutionTarget[], read: (path: string) => Buffer): {
  part: string; scope: 'fragment'; cases: number; targets: readonly ExecutionTarget[]; unconditionalAllocationBytes: false;
};
