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
