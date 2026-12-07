import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';

type ResidentFailureLine = {kind: string; operation?: string; sent?: string; reason?: string; boundary?: string};
type FailureObservation = {kind: string; operation?: string; sent?: boolean | 'unselected'; reason?: string; boundary?: string};

// Retain an earlier consumer refusal even when repeated relay offers fill the
// tail. Closed labels only: no request identities, frame bodies or messages.
export function residentConsumerFailureSummary(lines: readonly (ResidentFailureLine | null | undefined)[]) {
  const kinds = new Set(['holder-started', 'holder-exited', 'holder-input-invalid',
    'holder-input-frame', 'effect-computation-custody-retained', 'consumer-relayed',
    'consumer-refused', 'consumer-unavailable', 'consumer-accept-pending',
    'consumer-executed', 'consumer-failed', 'consumer-already-started']);
  const reasons = new Set(['materials', 'retained-input', 'holder-custody', 'envelope',
    'bundle-holding', 'owned-execution', 'journal', 'protocol', 'envelope-missing',
    'values', 'start-claim-lost', 'start-cancelled', 'executor-entry-unrecorded',
    ...['foreign-coordinator', 'foreign-site', 'stale-generation', 'foreign-runtime',
      'foreign-connector', 'foreign-grant', 'foreign-issuer', 'unsupported-budget',
      'materials-missing', 'materials-rejected', 'task-materials-rejected',
      'foreign-source', 'unsupported-task', 'not-current', 'queue-full']
      .flatMap(reason => [reason, 'refused-' + reason])]);
  const selected = new Map<string, FailureObservation & {count: number}>();
  const boundaries = new Set(['execution-family', 'producer-route',
    'consumer-preparation', 'successor-custody']);
  for (const line of lines) {
    if (!kinds.has(line?.kind!)) continue;
    if (line!.kind === 'holder-input-frame' && line!.operation !== 'consumer') continue;
    const value: FailureObservation = {kind: line!.kind};
    if (line!.kind === 'holder-input-frame') value.operation = 'consumer';
    if (line!.kind === 'consumer-relayed') value.sent = line!.sent === 'true' ? true
      : line!.sent === 'false' ? false : 'unselected';
    if (line!.reason !== undefined) value.reason = reasons.has(line!.reason) ? line!.reason : 'unselected';
    if (line!.boundary !== undefined) value.boundary = boundaries.has(line!.boundary) ? line!.boundary : 'unselected';
    const key = JSON.stringify(value), previous = selected.get(key);
    if (previous) previous.count++;
    else selected.set(key, {...value, count: 1});
  }
  return [...selected.values()];
}

// First exact scalar line from the existing scoped Read failure emitter only.
// Decimal strings preserve uint64 values; this is no allocation or cleanup ACK.
export function residentAllocationFailureSummary(stderr: string) {
  const names = ['requested', 'known', 'depth', 'active', 'current', 'occupied',
    'peak', 'control', 'pages', 'page_bytes', 'status', 'extent_domain',
    'managed_prepared', 'managed_preparing', 'managed_remaining', 'managed_maximum'];
  const pattern = new RegExp('^actql-scoped-allocation-failed' + names.map(name =>
    ' ' + name + '=' + (name === 'status' ? '(-?(?:0|[1-9][0-9]{0,9}))'
      : '((?:0|[1-9][0-9]{0,19}))')).join('') + '\\r?$', 'gm');
  for (const match of stderr.matchAll(pattern)) {
    const values = match.slice(1);
    if (values.some((value, index) => index === 10
      ? BigInt(value) < -2147483648n || BigInt(value) > 2147483647n
      : BigInt(value) > 18446744073709551615n)) continue;
    return Object.fromEntries(names.map((name, index) => [name, values[index]]));
  }
  return null;
}

// Publish only the same closed observer DATA already printed by this original
// failure. Raw scratch and errors remain private; publication cannot replace it.
export async function retainResidentConsumerFailureSummary(directory: string, lines: readonly ResidentFailureLine[], stderr = '') {
  const observations = residentConsumerFailureSummary(lines);
  console.error('ACTQL_NATIVE_RESIDENT_CONSUMER_FAILURE ' + JSON.stringify(observations));
  try {
    await writeFile(join(directory, 'resident-consumer-summary.json'),
      JSON.stringify({version: 1, diagnosticOnly: true, observations,
        allocationFailure: residentAllocationFailureSummary(stderr)}) + '\n',
      {flag: 'wx', mode: 0o600});
  } catch {
    console.error('NativeResidentFailureSummaryUnavailable');
  }
}
