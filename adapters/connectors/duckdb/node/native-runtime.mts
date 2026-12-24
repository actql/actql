// Only an explicitly selected DuckDB installation crosses this boundary.
// Configuration, capacity and captured-handle inspection remain dependency-free.
async function requireDuckDBDependency() {
  try {
    // TypeScript emit also runs on dependency-isolated test hosts.
    await import('@duckdb/node-api' as string);
  } catch (cause) {
    if ((cause as {code?: unknown} | null | undefined)?.code !== 'ERR_MODULE_NOT_FOUND' ||
        !(cause as {message: string}).message.startsWith("Cannot find package '@duckdb/node-api'")) {
      throw cause;
    }
    throw Object.assign(new Error(
      'DuckDBDependencyUnavailable: reinstall the standard Node package ' +
      'to restore its DuckDB runtime', {cause}),
    {code: 'DuckDBDependencyUnavailable'});
  }
}

export async function loadDuckDBSession() {
  await requireDuckDBDependency();
  return import('./session.mjs');
}

export async function loadDuckDBCooperativeRuntime() {
  await requireDuckDBDependency();
  const [{bindCooperativeDuckDBRead}, {bindCooperativeDuckDBCompute}] = await Promise.all([
    import('./cooperative-source.mjs'),
    import('./cooperative-compute.mjs'),
  ]);
  return {bindCooperativeDuckDBRead, bindCooperativeDuckDBCompute};
}

export async function loadInstalledEngine(signal?: AbortSignal) {
  const {bindCooperativeDuckDBRead, bindCooperativeDuckDBCompute} = await loadDuckDBCooperativeRuntime();
  return {
    read: (limits: string) => bindCooperativeDuckDBRead(JSON.parse(limits), signal),
    compute: (limits: string) => bindCooperativeDuckDBCompute(JSON.parse(limits), signal),
  };
}
