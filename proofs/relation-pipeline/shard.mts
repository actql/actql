import assert from 'node:assert/strict';

// `shard` is "index/count" (1-based). It selects every count-th member so that
// a simple job matrix can split one long mutation campaign. null selects all.
export function selectShard<Member>(all: readonly Member[], shard: string | null): readonly Member[] {
  if (shard === null) return all;
  const match = /^([1-9]\d*)\/([1-9]\d*)$/u.exec(shard);
  assert(match, 'Use shard index/count');
  const index = Number(match[1]), count = Number(match[2]);
  assert(index <= count && count <= all.length, 'Shard outside the registered mutations');
  return all.filter((_member, position) => position % count === index - 1);
}
