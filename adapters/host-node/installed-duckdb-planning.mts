// The compiler admits the owned installation data and selects a typed
// acquisition. The Node adapter carries its diagnostic and execution handle.
import {checked} from '../host-common/runtime-result.mjs';

export type DuckDBPlanningRuntime = Readonly<{
  clientProgramCheckInstalledDuckDBPlanning(value: unknown): unknown;
  clientProgramSelectInstalledDuckDBAcquisition(requirement: unknown,
    database: string, schema: string, table: string, sourceRef: string,
    query: string, evidence: string, receipt: string, policy: unknown): unknown;
  clientProgramInstalledDuckDBSelectionDocument(result: unknown): string;
  clientProgramInstalledDuckDBDispatch(result: unknown): Readonly<
    {code: string} | {acquisition: unknown; broad: boolean}>;
}>;

export type DuckDBSelectionDocument = Readonly<{
  status: 'deferred' | 'no_candidates' | 'selected' | 'invalid';
  candidates: readonly Readonly<{candidate: string}>[];
  missing: readonly string[];
}>;

export function freezeAcquisitionDiagnostic<Value>(value: Value): Value {
  if (value !== null && typeof value === 'object') {
    for (const child of Object.values(value)) freezeAcquisitionDiagnostic(child);
    Object.freeze(value);
  }
  return value;
}

const admitted = new WeakMap<object, {runtime: unknown; policy: unknown}>();
export function checkDuckDBAcquisitionPlanning(value: unknown, runtime: unknown) {
  const previous = admitted.get(value as object);
  if (previous !== undefined && previous.runtime === runtime) {
    return {data: value, policy: previous.policy};
  }
  const policy = (runtime as DuckDBPlanningRuntime).clientProgramCheckInstalledDuckDBPlanning(value);
  if (policy === undefined) throw new TypeError('InvalidInstalledAcquisitionPlanning');
  const data = freezeAcquisitionDiagnostic(structuredClone(value));
  admitted.set(data as object, {runtime, policy});
  return {data, policy};
}

export function selectInstalledDuckDBAcquisition({moon, requirement, source, contracts, policy}: {
  moon: DuckDBPlanningRuntime;
  requirement: unknown;
  source: Readonly<{database: string; schema: string; table: string; sourceRef: string}>;
  contracts: readonly [string, string, string];
  policy?: unknown;
}) {
  const result = checked(moon.clientProgramSelectInstalledDuckDBAcquisition(requirement,
    source.database, source.schema, source.table, source.sourceRef, ...contracts, policy));
  const selection = freezeAcquisitionDiagnostic(JSON.parse(
    moon.clientProgramInstalledDuckDBSelectionDocument(result)) as DuckDBSelectionDocument);
  const dispatch = moon.clientProgramInstalledDuckDBDispatch(result);
  if ('code' in dispatch) {
    throw Object.assign(new Error(dispatch.code), {code: dispatch.code, selection});
  }
  return {...dispatch, selection};
}
