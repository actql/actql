import {ledgerUsageFields, ledgerUsageSpentFields} from './ledger-contract.generated.mjs';
import {ledgerUsageSnapshot} from './ledger-usage.mjs';

type UsageName = keyof ReturnType<typeof ledgerUsageSnapshot>;
const empty = ledgerUsageSnapshot(ledgerUsageFields.map(() => 0n));
const usageKeys = Object.keys(empty) as UsageName[];
const spent = new Set<string>(ledgerUsageSpentFields);
const pendingKeys = usageKeys.filter((_, index) => !spent.has(ledgerUsageFields[index].name));

// The generated exemptions come from Core's pending predicate. The assertions
// observe counters without inferring physical stop or custody.
export function ledgerUsageHasPendingResources(counts: unknown) {
  const usage = ledgerUsageSnapshot(counts);
  return pendingKeys.some(name => usage[name] !== 0n);
}

export function ledgerUsageSnapshotHasPendingResources(usage: unknown) {
  if (usage === null || typeof usage !== 'object' || Array.isArray(usage)) {
    throw new TypeError('InvalidStrategyLedgerUsage');
  }
  const fields = Object.getOwnPropertyDescriptors(usage);
  if (Reflect.ownKeys(fields).length !== usageKeys.length ||
      usageKeys.some(name => !Object.hasOwn(fields[name] ?? {}, 'value'))) {
    throw new TypeError('InvalidStrategyLedgerUsage');
  }
  return ledgerUsageHasPendingResources(usageKeys.map(name => fields[name].value));
}
