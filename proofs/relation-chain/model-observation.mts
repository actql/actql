export type ModelExecution = Readonly<{
  target: string;
  count: number;
  command: readonly string[];
  summary: string;
}>;

// The actual checker inventories 14 Session, 22 chain and 18 stop/pause laws.
export const modelExecution: ModelExecution = Object.freeze({target: 'model', count: 14 + 22 + 18,
  command: Object.freeze([process.execPath, 'proofs/relation-chain/check.mjs']),
  summary: 'Checked 54 theorems, expected claim types and axiom dependencies'});
// Parse the complete observed checker result, never a caller-supplied count.
// Capacity and pipeline supply their independently reviewed checker descriptor.
export function modelObservationUnits(output: string, exit: number | null,
  expected: ModelExecution = modelExecution): number {
  const summaries = output.split(/\r?\n/u).filter(line => line.startsWith('Checked '));
  if (exit !== 0 || summaries.length !== 1 || summaries[0] !== expected.summary || output.includes('sorryAx')) {
    throw new Error('Missing or incomplete typed model observation');
  }
  return expected.count;
}

export const premises: readonly string[] = Object.freeze([
  'child delta reports are nonnegative representable and bounded by quantum',
  'cancel then next advance confirms stop without invoking Compute or adding work',
  'child cleanup true means completed reclamation; false or error retains responsibility',
  'intermediate producer reads bind the exact checked owner step and input port',
]);
