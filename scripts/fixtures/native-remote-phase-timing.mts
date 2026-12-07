// Closed phase DATA survives buffered CI output; reporting never changes the
// original result, failure, Native profile or child/fixture cleanup.
export function timedRemotePhase<Value>(phase: string, prepare: () => Value) {
  const started = performance.now(); let succeeded = false;
  try { const original = prepare(); succeeded = true; return original; }
  finally {
    try {
      console.error('ACTQL_NATIVE_CI_PHASE ' + JSON.stringify({scope: 'remote-runtime',
        phase, milliseconds: Math.round(performance.now() - started), succeeded}));
    } catch { /* Timing output cannot replace the original return or failure. */ }
  }
}

export async function timedRemoteAsyncPhase<Value>(phase: string, prepare: () => Value | Promise<Value>) {
  const started = performance.now(); let succeeded = false;
  try { const original = await prepare(); succeeded = true; return original; }
  finally {
    try {
      console.error('ACTQL_NATIVE_CI_PHASE ' + JSON.stringify({scope: 'remote-runtime',
        phase, milliseconds: Math.round(performance.now() - started), succeeded}));
    } catch { /* Timing output cannot replace the original return or failure. */ }
  }
}
