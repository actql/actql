// Generated from connector-owned physical engine declarations.
const loaders = new Map([
  ["duckdb", signal => import("../connectors/duckdb/node/native-runtime.mjs").then(module => module.loadInstalledEngine(signal))],
]);

export function loadPhysicalEngine(registration, signal) {
  const load = loaders.get(registration);
  if (load === undefined) throw new Error('InstalledEngineUnavailable');
  return load(signal);
}
