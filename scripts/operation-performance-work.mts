import {digest, integer, nonempty, outcome, requireValue} from './operation-performance-sample-summary.mjs';
import {operationTargets} from './operation-performance-latency.mjs';

export const historySizes: readonly number[] = Object.freeze([1, 10, 100, 1000]);

type CheckKind = typeof fullCheckKinds[number];
type AccountTuple = Partial<Record<'subject' | 'connection' | 'operation' | 'resource' |
  'run' | 'target' | 'authorityScope', string | null>>;
type Revision = string | number;
type FullCheck = {
  kind: CheckKind;
  fact?: string | undefined;
  revision?: Revision;
  required?: boolean;
  tuple?: AccountTuple;
  accountConfigurationCid?: string;
  policyRevision?: Revision;
  fullCalls?: unknown;
};
type AccountInputs = readonly (string | null | undefined)[];
type Fact = {
  kind: CheckKind;
  required: boolean;
  complete: boolean;
  fullCalls: number;
  evaluatorInputs?: AccountInputs;
  revision?: Revision;
  traceContexts?: {
    run?: string | null | undefined; target?: string | null | undefined; observedRevision?: Revision | undefined; fullCalls?: unknown;
  }[];
};
type Activity = Partial<Record<typeof activityCounters[number], unknown>>;
type OperationCounters = {
  id: string;
  operation: string;
  complete?: boolean;
  overflow?: boolean;
  authorityScope?: string;
  unrelatedRunRows?: unknown;
  unrelatedEffectRows?: unknown;
  activity?: Activity;
  fullChecks?: readonly FullCheck[];
  fullTotals?: Partial<Record<CheckKind, unknown>>;
  unchangedStatus?: boolean;
  statusWrites?: unknown;
  revisionBefore?: unknown;
  revisionAfter?: unknown;
};
type HistoryRow = {
  size: number; operation?: string; fixtureSha256?: string; supported?: boolean; reason?: string;
} & Readonly<Record<string, unknown>>;
type ChunkRow = {
  bytes: number; chunks?: unknown; rows?: unknown; boundaries?: unknown; hostCalls?: unknown;
  scalarByteCalls?: unknown; chunkBytes?: unknown; complete?: boolean; overflow?: boolean;
};
export type FunctionalRow = {operation: string; completed?: boolean; expectedSha256?: string; actualSha256?: string};

const fullCheckKinds = Object.freeze(['physical-validation', 'current-validation', 'account-evaluation',
  'row-admission', 'decode', 'parse', 'mac', 'hash', 'scope-digest', 'configuration-inventory'] as const);
const activityCounters = Object.freeze(['materialGetterCalls', 'materialCacheHits', 'decodeCalls',
  'databaseReads', 'sqlPrepares'] as const);
export function assessStructure(report: {operations?: readonly OperationCounters[]; frames?: unknown},
  allowPythonColdNewRun = false) {
  const failures = [], missing = [];
  if (!Array.isArray(report.operations) || !report.operations.length) {
    return outcome<{operationCount?: never; operations?: never}>([], ['actual public-operation counters']);
  }
  if (Object.hasOwn(report, 'frames')) missing.push('legacy frames do not establish public-operation coverage');
  const ids = new Set();
  const measured = [];
  for (const operation of report.operations as readonly OperationCounters[]) {
    requireValue(nonempty(operation.id) && !ids.has(operation.id), 'Duplicate or missing public-operation identity');
    requireValue(Object.hasOwn(operationTargets, operation.operation) ||
      allowPythonColdNewRun && operation.operation === 'cold-new-run', 'Unknown measured public operation');
    ids.add(operation.id);
    const label = operation.id;
    if (operation.complete !== true || operation.overflow !== false) missing.push(`${label}: complete non-overflow counters`);
    for (const key of ['unrelatedRunRows', 'unrelatedEffectRows'] as const) {
      if (!integer(operation[key])) missing.push(`${label}: ${key}`);
      else if (operation[key] !== 0) failures.push(`${label}: ${key} is not zero`);
    }
    const activity = operation.activity ?? {};
    for (const key of activityCounters) if (!integer(activity[key])) missing.push(`${label}: ${key}`);
    if (integer(activity.materialGetterCalls) && integer(activity.materialCacheHits) &&
        activity.materialCacheHits > activity.materialGetterCalls) failures.push(`${label}: cache hits exceed material getter calls`);
    const facts = new Map<string, Fact>(), incompleteAttribution = new Set<CheckKind>(),
      accountRevisionAttribution = new Map<string, Set<string>>();
    if (!Array.isArray(operation.fullChecks)) missing.push(`${label}: explicit full-validation attribution`);
    else for (const check of operation.fullChecks as readonly FullCheck[]) {
      requireValue(fullCheckKinds.includes(check.kind) && (check.kind === 'account-evaluation' ||
        nonempty(check.fact) && (nonempty(check.revision) || integer(check.revision))),
      'Full checks require actual fact kind, identity and relevant revision');
      requireValue(typeof check.required === 'boolean', 'Declare required versus pure fact work');
      let tuple: AccountInputs | null = null, revision = check.revision;
      if (check.kind === 'account-evaluation') {
        const value = check.tuple ?? {};
        // subject is the actual AccessTuple.principal. A configured connection
        // and authority scope are permission identities, not getter aliases.
        requireValue((['subject', 'connection', 'operation', 'resource'] as const).every(key => nonempty(value[key])) &&
          (['run', 'target'] as const).every(key => Object.hasOwn(value, key) && (value[key] === null || nonempty(value[key]))),
        'Account checks require the exact subject/connection/operation/resource/Run/target tuple');
        const scope = Object.hasOwn(value, 'authorityScope') ? value.authorityScope : operation.authorityScope;
        requireValue(nonempty(scope), 'Account checks require actual authority scope');
        if (Object.hasOwn(operation, 'authorityScope')) {
          requireValue(nonempty(operation.authorityScope) && scope === operation.authorityScope,
            'Account authority scope differs from the fixed public operation');
        }
        if (!check.accountConfigurationCid) {
          missing.push(`${label}: actual admitted Account configuration attribution`);
          incompleteAttribution.add(check.kind);
          continue;
        }
        requireValue(/^sha256:[a-f0-9]{64}$/u.test(check.accountConfigurationCid),
          'Account checks require the original admitted Account configuration CID');
        if (Object.hasOwn(check, 'policyRevision')) requireValue(nonempty(check.policyRevision) || integer(check.policyRevision),
          'Account policy revision must be an actual observed revision');
        // evaluate_account receives the admitted Account and AccessTuple's four
        // fields. Discovered Run/target and a Run-row revision are trace context,
        // not new evaluator inputs. Target-bound grants remain separate facts.
        tuple = [check.accountConfigurationCid, scope,
          ...(['subject', 'connection', 'operation', 'resource'] as const).map(key => value[key])];
        const inputKey = JSON.stringify(tuple);
        const attribution = accountRevisionAttribution.get(inputKey) ?? new Set();
        attribution.add(Object.hasOwn(check, 'policyRevision') ? 'observed-policy' : 'configuration-only');
        accountRevisionAttribution.set(inputKey, attribution);
        // The immutable configuration CID already versions the policy bytes.
        // Use an actual policy revision if supplied, never a made-up zero or
        // the surrounding Run/adoption row revision.
        revision = check.policyRevision ?? check.accountConfigurationCid;
      }
      // Internal frames, helpers, awaits, FFI phases and cache eviction are not
      // validation identities. Sum every entry for the same actual fact and
      // relevant revision across this entire public call. A cache hit reports
      // zero full calls; changing an Account getter's name cannot split a tuple.
      const key = JSON.stringify([check.kind, tuple === null ? check.fact : tuple, String(revision)]);
      const fact: Fact = facts.get(key) ?? {kind: check.kind, required: check.required, fullCalls: 0, complete: true,
        ...(tuple ? {evaluatorInputs: tuple, revision, traceContexts: []} : {})};
      if (tuple) fact.traceContexts!.push({run: check.tuple!.run, target: check.tuple!.target,
        observedRevision: check.revision, fullCalls: check.fullCalls});
      requireValue(fact.required === check.required, 'Conflicting required/pure classification for the same fact');
      if (!integer(check.fullCalls)) {
        fact.complete = false;
        missing.push(`${label}: ${check.kind} full calls, separate from entries/cache hits`);
      } else {
        fact.fullCalls += check.fullCalls;
        requireValue(integer(fact.fullCalls), 'Full-validation count overflow');
      }
      facts.set(key, fact);
    }
    const fullCallsByKind: Partial<Record<CheckKind, number>> = {};
    for (const [key, attribution] of accountRevisionAttribution) if (attribution.size > 1) {
      missing.push(`${label}: consistent actual Account policy revision attribution`);
      incompleteAttribution.add('account-evaluation');
      for (const fact of facts.values()) if (fact.evaluatorInputs && JSON.stringify(fact.evaluatorInputs) === key) {
        fact.complete = false;
      }
    }
    for (const fact of facts.values()) {
      if (!fact.complete) continue;
      if (fact.fullCalls !== (fact.required ? 1 : 0)) failures.push(`${label}: ${fact.kind} must run ${fact.required ? 'once' : 'zero times'} per unchanged fact`);
      fullCallsByKind[fact.kind] = (fullCallsByKind[fact.kind] ?? 0) + fact.fullCalls;
    }
    // Every physical full-work counter must be supplied, including real zeros.
    // Attribution alone cannot hide unmeasured or omitted validation kinds.
    for (const kind of fullCheckKinds) {
      const total = operation.fullTotals?.[kind];
      if (!integer(total)) missing.push(`${label}: ${kind} full total`);
      else if (!incompleteAttribution.has(kind) && ![...facts.values()].some(fact => fact.kind === kind && !fact.complete)) {
        if (total > 0 && !Object.hasOwn(fullCallsByKind, kind)) missing.push(`${label}: ${kind} fact attribution`);
        else if (total !== (fullCallsByKind[kind] ?? 0)) failures.push(`${label}: ${kind} full total differs from fact attribution`);
      }
    }
    if (integer(activity.decodeCalls)) {
      if (integer(operation.fullTotals?.decode) && activity.decodeCalls !== operation.fullTotals.decode) {
        failures.push(`${label}: decode calls differ from attributed full decodes`);
      }
    }
    if (operation.operation === 'warm-status' && typeof operation.unchangedStatus !== 'boolean') missing.push(`${label}: status change observation`);
    if (operation.unchangedStatus === true) {
      if (!integer(operation.statusWrites) || !integer(operation.revisionBefore) || !integer(operation.revisionAfter)) missing.push(`${label}: status observation`);
      else if (operation.statusWrites !== 0 || operation.revisionBefore !== operation.revisionAfter) failures.push(`${label}: unchanged status mutated`);
    }
    measured.push({id: operation.id, operation: operation.operation, factCount: facts.size, fullCallsByKind,
      incompleteAttribution: [...incompleteAttribution],
      accountEvaluations: [...facts.values()].filter(fact => fact.kind === 'account-evaluation'),
      // Keep physical DB/prepare work and getters observable without presenting
      // function entries or cache hits as full validation counts.
      activity});
  }
  return outcome(failures, missing, {operationCount: ids.size, operations: measured});
}

export function assessHistory(rows: readonly HistoryRow[]) {
  return assessHistoryOperations(rows, Object.keys(operationTargets).filter(name => name.startsWith('warm-')));
}

export function assessHistoryOperations(rows: readonly HistoryRow[], requiredOperations: readonly string[]) {
  const failures: string[] = [], missing: string[] = [], operations = new Map<string, {sizes: Set<number>; control?: HistoryRow}>();
  for (const row of rows) {
    requireValue(historySizes.includes(row.size), 'Unsupported history selection');
    if (row.operation === undefined) {
      missing.push(`history ${row.size}: public-operation attribution`);
      continue;
    }
    requireValue(Object.hasOwn(operationTargets, row.operation), 'Unknown history public operation');
    let group = operations.get(row.operation);
    if (!group) {group = {sizes: new Set()}; operations.set(row.operation, group);}
    const {sizes} = group, label = `history ${row.operation} ${row.size}`;
    requireValue(!sizes.has(row.size), 'Duplicate history public-operation selection');
    sizes.add(row.size);
    if (row.supported !== true) { missing.push(`${label}: ${row.reason || 'not supported'}`); continue; }
    requireValue(digest(row.fixtureSha256), 'History fixture identity required');
    group.control ??= row;
    const {control} = group;
    if (row.fixtureSha256 !== control.fixtureSha256) failures.push(`${label}: target fixture changed`);
    for (const key of ['targetRowsRead', 'databaseReads', 'sqlPrepares', 'materialGetterCalls', 'materialCacheHits',
      'fullPhysicalValidations', 'fullCurrentValidations', 'fullRowAdmissions', 'decodeCalls', 'fullParses',
      'fullMacValidations', 'fullHashValidations', 'fullScopeDigests', 'fullConfigurationInventories', 'fullAccountEvaluations']) {
      if (!integer(row[key])) missing.push(`${label}: ${key}`);
      else if (row[key] !== control[key]) failures.push(`${label}: target ${key} changed with unrelated history`);
    }
    for (const key of ['unrelatedRunRows', 'unrelatedEffectRows']) {
      if (!integer(row[key])) missing.push(`${label}: ${key}`);
      else if (row[key] !== 0) failures.push(`${label}: ${key} is not zero`);
    }
  }
  // Derive coverage from the existing warm public operations. A saved-read
  // series cannot stand in for new query binding or another execution path.
  for (const operation of requiredOperations) {
    for (const size of historySizes) if (!operations.get(operation)?.sizes.has(size)) {
      missing.push(`history ${operation} ${size}`);
    }
  }
  return outcome(failures, missing);
}

export function assessChunks(rows: readonly ChunkRow[]) {
  const failures = [], missing = [], sizes = new Set();
  let boundaryCount: number | undefined;
  for (const row of rows) {
    requireValue([1024, 16384, 262144].includes(row.bytes) && !sizes.has(row.bytes), 'Duplicate or unknown chunk fixture');
    sizes.add(row.bytes);
    for (const key of ['chunks', 'rows', 'boundaries', 'hostCalls', 'scalarByteCalls'] as const) {
      if (!integer(row[key])) missing.push(`${row.bytes}: ${key}`);
    }
    if (!integer(row.chunkBytes) || row.chunkBytes < 16384 || row.chunkBytes > 65536) missing.push(`${row.bytes}: bounded chunk size`);
    else if (row.chunks !== Math.ceil(row.bytes / row.chunkBytes)) failures.push(`${row.bytes}: chunk count does not match payload`);
    if (integer(row.boundaries)) {
      boundaryCount ??= row.boundaries;
      if (row.boundaries !== boundaryCount) failures.push('control boundaries changed with payload size');
    }
    if (integer(row.rows) && row.rows !== 1) failures.push(`${row.bytes}: expected one controlled fixture row`);
    // One bulk call per declared transfer unit. The owner counts actual row and
    // control boundaries separately; a bytes field cannot inflate the budget.
    if (integer(row.hostCalls) && integer(row.chunks) && integer(row.rows) && integer(row.boundaries) &&
        row.hostCalls > row.chunks + row.rows + row.boundaries) failures.push(`${row.bytes}: host calls exceed transfer units`);
    if (integer(row.scalarByteCalls) && row.scalarByteCalls !== 0) failures.push(`${row.bytes}: scalar byte calls remain`);
    if (row.complete !== true || row.overflow !== false) missing.push(`${row.bytes}: complete chunk observation`);
  }
  for (const size of [1024, 16384, 262144]) if (!sizes.has(size)) missing.push(`journal fixture ${size}`);
  return outcome(failures, missing);
}

export function assessFunctions(rows: readonly FunctionalRow[]) {
  return assessFunctionOperations(rows, Object.keys(operationTargets));
}

export function assessFunctionOperations(rows: readonly FunctionalRow[], requiredOperations: readonly string[]) {
  const failures = [], missing = [], seen = new Set();
  for (const row of rows) {
    requireValue(Object.hasOwn(operationTargets, row.operation) && !seen.has(row.operation), 'Duplicate or unknown functional case');
    seen.add(row.operation);
    if (row.completed !== true) failures.push(`${row.operation}: public operation did not complete`);
    if (!digest(row.expectedSha256) || !digest(row.actualSha256)) missing.push(`${row.operation}: independent result oracle`);
    else if (row.expectedSha256 !== row.actualSha256) failures.push(`${row.operation}: result oracle mismatch`);
  }
  for (const operation of requiredOperations) if (!seen.has(operation)) missing.push(operation);
  return outcome(failures, missing);
}
