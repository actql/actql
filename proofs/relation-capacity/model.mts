// Independent finite allocation oracle. IDs represent allocations; values and
// reference counts do not create or collapse identities. No production byte
// measurements are inferred from this model.
export const maximum: bigint = (1n << 63n) - 1n;
type Extents = Readonly<{retained: bigint; execution: bigint}>;
type AllocationId = string | number;
type Allocation<Id extends AllocationId> = Readonly<{id: Id; bytes: bigint}>;

export function checkedAdd(a: bigint, b: bigint): bigint | null {
  if (a < 0n || b < 0n || a > maximum || b > maximum || a > maximum - b) return null;
  return a + b;
}
export function reserve(base: Extents, children: readonly Extents[]): {retained: bigint; execution: bigint} | null {
  if (base.retained < 0n || base.execution < base.retained || children.length < 2) throw new Error('Invalid serial capacity domain');
  let sum = 0n;
  for (const child of children) {
    if (child.retained < 0n || child.execution < child.retained) return null;
    const pair = checkedAdd(child.retained, child.execution);
    if (pair === null) return null;
    const next = checkedAdd(sum, pair);
    if (next === null) return null;
    sum = next;
  }
  const withHandles = checkedAdd(sum, BigInt(children.length) * 256n);
  if (withHandles === null || base.retained > maximum || base.execution > maximum) return null;
  return { retained: base.retained, execution: base.execution > withHandles ? base.execution : withHandles };
}
export function liveBytes<Id extends AllocationId>(allocations: readonly Allocation<Id>[],
  references: readonly Id[]): bigint {
  const byId = new Map<Id, bigint>();
  for (const a of allocations) {
    if (byId.has(a.id) || a.bytes < 0n) throw new Error('Invalid allocation registry');
    byId.set(a.id, a.bytes);
  }
  let total = 0n;
  for (const id of new Set(references)) {
    const bytes = byId.get(id);
    if (bytes === undefined) throw new Error('Uninventoried allocation');
    total += bytes;
  }
  return total;
}
