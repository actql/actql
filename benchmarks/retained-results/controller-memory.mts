// Diagnostic sampling only: observed peaks are lower bounds, not memory limits.
// Store a constant-size aggregate, never a timeline that grows with the workload.
const fields = ['rss', 'heapTotal', 'heapUsed', 'external', 'arrayBuffers'] as const;
type Field = typeof fields[number];
type Snapshot = Record<Field, number>;

export function sampleControllerMemory({intervalMs = 20, read = () => process.memoryUsage()}: {
  intervalMs?: number;
  read?: () => unknown;
} = {}) {
  if (!Number.isSafeInteger(intervalMs) || intervalMs < 1 || intervalMs > 1000 || typeof read !== 'function') {
    throw new TypeError('InvalidMemorySamplingConfiguration');
  }
  const snapshot = (): Readonly<Snapshot> => {
    const value = read() as Partial<Record<Field, unknown>> | undefined;
    return Object.freeze(Object.fromEntries(fields.map(field => {
      const bytes = value?.[field];
      if (typeof bytes !== 'number' || !Number.isSafeInteger(bytes) || bytes < 0) throw new TypeError('InvalidMemorySample');
      return [field, bytes];
    })) as Snapshot);
  };
  const started = performance.now();
  const baseline = snapshot();
  let last = baseline, samples = 1, failed = false;
  const peak = {...baseline};
  const sample = () => {
    if (failed) return;
    try {
      last = snapshot();
      samples++;
      for (const field of fields) peak[field] = Math.max(peak[field], last[field]);
    } catch { failed = true; }
  };
  const observation = () => Object.freeze({scope: 'sampled-controller-process-memory',
    status: failed ? 'incomplete' : 'observed', intervalMs, samples,
    elapsedMs: performance.now() - started, baseline, last,
    observedPeak: Object.freeze({...peak}),
    peakAboveBaseline: Object.freeze(Object.fromEntries(fields.map(field => [field, peak[field] - baseline[field]]))),
    ...(failed ? {error: 'MemorySamplingFailed'} : {}),
  });
  let report: ReturnType<typeof observation> | undefined;
  const timer = setInterval(sample, intervalMs);
  timer.unref();
  return Object.freeze({
    stop() {
      if (report) return report;
      clearInterval(timer);
      sample();
      report = observation();
      return report;
    },
  });
}
