// Only an explicitly selected DuckDB installation crosses this boundary.
// Configuration, capacity and captured-handle inspection remain dependency-free.
async function requireDuckDBDependency() {
  try {
    // TypeScript emit also runs on hosts that have not installed this optional SDK.
    await import('@duckdb/node-api' as string);
  } catch (cause) {
    if ((cause as {code?: unknown} | null | undefined)?.code !== 'ERR_MODULE_NOT_FOUND' ||
        !(cause as {message: string}).message.startsWith("Cannot find package '@duckdb/node-api'")) {
      throw cause;
    }
    throw Object.assign(new Error(
      'DuckDBDependencyUnavailable: install @duckdb/node-api@2.0.1-r.1 ' +
      'to use the selected DuckDB installation', {cause}),
    {code: 'DuckDBDependencyUnavailable'});
  }
}

export async function loadDuckDBSession() {
  await requireDuckDBDependency();
  return import('./session.mjs');
}

export async function loadDuckDBNativeRuntime(): Promise<{host: typeof import('./host.mjs'); session: typeof import('./session.mjs')}> {
  await requireDuckDBDependency();
  const [host, session] = await Promise.all([
    import('./host.mjs'),
    import('./session.mjs'),
  ]);
  return {host, session};
}

export async function loadDuckDBCooperativeSource() {
  await requireDuckDBDependency();
  return import('./cooperative-source.mjs');
}

export async function loadDuckDBCooperativeRuntime() {
  await requireDuckDBDependency();
  const [{bindCooperativeDuckDBRead}, {bindCooperativeDuckDBCompute}] = await Promise.all([
    import('./cooperative-source.mjs'),
    import('./cooperative-compute.mjs'),
  ]);
  return {bindCooperativeDuckDBRead, bindCooperativeDuckDBCompute};
}
