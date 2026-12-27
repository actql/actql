import test from 'node:test';
import assert from 'node:assert/strict';
import {ledgerUsageHasPendingResources} from '../host-common/ledger-usage.fixture.mjs';
import {ledgerUsageFields, ledgerUsageSpentFields} from '../host-common/ledger-contract.generated.mjs';

// The test transport serializes exact Int64 values as canonical decimal text.
// Core owns the complete layout and the distinction between spent and pending.
const usageCounts = (usage: unknown) => {
  assert.ok(Array.isArray(usage));
  return usage.map(value => {
    assert.equal(typeof value,'string');
    assert.match(value,/^(?:0|[1-9][0-9]*)$/u);
    return BigInt(value);
  });
};
const noPendingUsage = (usage: unknown) => {
  assert.equal(ledgerUsageHasPendingResources(usageCounts(usage)),false);
};

test('Worker cleanup observations preserve spent counters and reject every live counter or malformed layout', () => {
  const empty: (number|string)[] = ledgerUsageFields.map(() => '0');
  noPendingUsage(empty);
  for (const [index,{name}] of ledgerUsageFields.entries()) {
    const usage = empty.with(index,'1');
    if ((ledgerUsageSpentFields as readonly string[]).includes(name)) noPendingUsage(usage);
    else assert.throws(() => noPendingUsage(usage));
  }
  for (const usage of [empty.slice(0,-1),[...empty,'0'],empty.with(0,''),
    empty.with(0,'00'),empty.with(0,'-1'),empty.with(0,0),
    empty.with(0,'2147483648'),empty.with(6,'9223372036854775808')]) {
    assert.throws(() => noPendingUsage(usage));
  }
});
